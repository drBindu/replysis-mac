import Foundation
import AVFoundation      // AVCaptureDevice — log the app's mic authorization for diagnostics
import AppKit            // NSAlert / NSWorkspace for the permission guidance dialog
import Darwin            // posix_spawn, pipe, kill, waitpid, dlsym

@MainActor
class SpeechmaticsEngine {
    static let shared = SpeechmaticsEngine()

    var isRunning = false
    /// When the current engine process was launched, for "connection stalled".
    private(set) var startedAt: Date?
    var statusText = "READY"

    /// True once the Python engine has finished its (slow, ~10s) cold start and is actually
    /// connected and capturing — i.e. speaking now will really be transcribed. isRunning
    /// goes true the instant we spawn the process; isReady waits for it to be usable, so the
    /// UI can show "Starting…" instead of a green mic that silently drops the first words.
    var isReady = false

    /// Fired when the recogniser reports, from the AUDIO, that the speaker has stopped.
    /// This is the real end-of-turn signal; everything text-based is a guess at it.
    var onUtteranceEnd: (() -> Void)?
    /// The recogniser's own call that the speaker stopped (the engine prints SPEECH FINAL, about a
    /// second before UTTERANCE END). Only a newer engine prints it; with an older one this never
    /// fires and everything works from UTTERANCE END as before.
    var onSpeechFinal: (() -> Void)?
    /// A FINAL with words in it. The service does not always send its early "speech final" for a finished question
    /// (2026-11-14: "...process and a thread?" came as a FINAL with no early signal, and Auto waited 0.9 s for the
    /// later utterance end). The app treats a FINAL like the early signal; the same plainly-finished rule applies.
    var onFinalWords: (() -> Void)?
    /// The engine could not get the voice out for a few seconds ("audio upload stalled"): whatever else uses the line
    /// (screenshots sent ahead) must give way (Windows, 2026-10-22).
    var onUploadStalled: (() -> Void)?
    /// ">>> SOURCE interviewer|candidate|unknown": who is speaking, while they speak and at each turn's end (Windows 1.0.45).
    var onTurnSource: ((String) -> Void)?
    /// When the recogniser last said a sentence was over, in any mode. Manual reads it to know the
    /// tail of a question has arrived.
    private(set) var lastUtteranceEndAt = Date.distantPast

    // ── Is the engine DEAF? ───────────────────────────────────────────────────
    //
    // Three serious bugs have lived in the FIFO reader, and every one of them presented
    // identically from the app's side: engine running, connected, every status line
    // healthy, and not one word transcribed. Nothing in the app noticed, so it was found
    // by whoever happened to be watching.
    //
    // Two signals the engine already prints, neither useful alone. Audio arriving says
    // nothing — silence is normal. Words not arriving says nothing — a lull is normal. The
    // PAIR is decisive: audio going in and nothing coming out is the engine being deaf.
    /// What the engine says it was built from — commit, source hash and build time.
    ///
    /// The Mac shipped a 1,074-line fork of the shared engine for months while every build
    /// succeeded. The commit alone would not have caught it: a commit id says which
    /// revision was checked out, and the SOURCE HASH says whether what was compiled is
    /// actually that revision. The fork lived in exactly that gap. Recorded here so a
    /// support log can answer "which engine is this user running?" instead of guessing.
    private(set) var engineBuildId = "unknown"

    private(set) var lastAudioActivityAt = Date.distantPast
    /// When the engine last printed that the speech provider refused it or failed (HTTP 402, 403, 429, 5xx).
    private(set) var lastProviderFaultAt = Date.distantPast
    /// The provider refused or failed within the last 45 s: the window says the service is unavailable, not a network problem.
    var providerAtFault: Bool { Date().timeIntervalSince(lastProviderFaultAt) < ListeningProblems.providerFaultWindow }
    private(set) var lastWordsAt = Date.distantPast

    /// Audio in the last 3s, and no words for 12s.
    ///
    /// Twelve because Speechmatics runs about 0.7s behind live speech, so anything under a
    /// few seconds is ordinary and warning on it would train the user to ignore the warning.
    /// Audio in the last 3s and no words for this long. The THRESHOLD is the contract with
    /// the Windows client; the caller's poll interval decides the observed latency, which is
    /// therefore a range: between this and this plus one poll. See listeningMeterInterval.
    static let deafWordSilence: TimeInterval = 12
    static let deafAudioRecency: TimeInterval = 3

    var looksDeaf: Bool {
        let now = Date()
        return now.timeIntervalSince(lastAudioActivityAt) < Self.deafAudioRecency
            && now.timeIntervalSince(lastWordsAt) > Self.deafWordSilence
    }

    /// The number out of ">>> FINAL received (N chars)" — or nil if this is not that line.
    ///
    /// Reads the value rather than the sentence around it. Only "received (" and the digits
    /// are load-bearing; the words either side may change without breaking this.
    nonisolated static func charCount(in line: String) -> Int? {
        guard let r = line.range(of: "received (") else { return nil }
        let digits = line[r.upperBound...].prefix { $0.isNumber }
        return digits.isEmpty ? nil : Int(digits)
    }

    /// Called when a listening turn begins, so a fresh session never starts already accused.
    func resetDeafDetection() {
        lastWordsAt = Date()
        lastAudioActivityAt = .distantPast
    }

    /// The MODE's veto on the microphone, separate from the user's saved Settings choice.
    ///
    /// Interview Auto does not merely PREFER meeting audio — it promises the candidate's mic
    /// stays shut. That promise is a runtime rule, so it lives here rather than being written
    /// into the user's preferences: a mode must never rewrite a setting the user chose.
    var micCaptureAllowed = true

    /// Fired when NO audio source is permitted — the system tap could not start and the
    /// microphone is forbidden. The app must say so; it must never quietly capture instead.
    var onCaptureUnavailable: (() -> Void)?
    /// The engine found no microphone: waiting for one (Practice) or carrying on with the computer's sound only. See MainViewModel.handleNoMicrophone.
    var onNoMicrophone: ((_ waiting: Bool) -> Void)?
    var onMicrophoneConnected: (() -> Void)?

    /// Fired when Speechmatics rejects the key (not_authorised / invalid key). Lets the
    /// UI show an honest "speech unavailable" message instead of silently doing nothing.
    var onKeyError: (() -> Void)?

    // The engine is launched with posix_spawn (NOT Process/NSTask) so we can DISCLAIM its
    // TCC responsibility — see spawnEngineDisclaimed(). We therefore track a raw pid and
    // the two pipe read-handles ourselves instead of a Process object.
    private var enginePid: pid_t = 0
    private var outHandle: FileHandle?
    private var errHandle: FileHandle?
    private var exitSource: DispatchSourceProcess?

    private var monitorTimer: Timer?
    private var retryTimer: Timer?
    private var engineCancelled = false
    private var authErrorHandled = false
    /// What the server sends as the Speechmatics key while Speechmatics is down and Deepgram works.
    static let backupUnavailableKey = "speech-backup-unavailable"
    /// Quiet returns to Deepgram after the switched-off backup refused; reset once the engine is online.
    private var backupOffRestarts = 0
    /// How many times in a row the credentials were rejected without a session getting online,
    /// and when the fast retries last minted a token (see RecoveryPolicy.credentialRenewalWait).
    private var credentialRecoveryAttempt = 0
    private var recoveryMintTimes: [Date] = []
    private var selectedDeviceId = -1
    private var capturesMicrophone = false
    private var inputRoute = AudioInputRouteTracker()
    private var isStarting = false   // prevents concurrent start() calls from checkEngine
    // When SystemAudioCapture crashes (typically permission denied on first run), fall back
    // to mic-only for the rest of the session so we don't loop permission dialogs every 3s.
    private var sysAudioCrashed = false
    // True only when stop() was called deliberately (sign-out, mode switch, quit). The
    // retry timer checks THIS — not engineCancelled — to decide whether to keep retrying.
    // engineCancelled is also set by handleAuthError(), and using it in the retry guard
    // made the 60s auth-recovery loop cancel itself on its very first tick, so the
    // promised "resumes automatically when the service is restored" never happened.
    private var stoppedByUser = false
    // Consecutive times checkEngine() tried to restart and the process didn't even spawn
    // (missing/corrupt binary, spawn failure). Bounded so a permanently broken install
    // shows an honest error instead of retrying every 3 seconds forever.
    private var consecutiveSpawnFailures = 0
    // An engine that exits within seconds of starting (microphone busy or still switching, a refused device) was relaunched at
    // once, forever: a process launch and a "Connecting" that never ended, several times a second (review 2026-12-02). Each such
    // quick exit doubles the wait before the next start, up to 30 s; an engine that lived longer resets it.
    private var engineLaunchedAt = Date.distantPast
    private var quickExits = 0
    private var restartNotBefore = Date.distantPast

    let appDataFolder: URL = {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = DeveloperOverrides.dataFolder.map { URL(fileURLWithPath: $0) } ?? support.appendingPathComponent("InterviewCopilot")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // The system sound FIFO (sysaudio.pcm, made 0600), the transcript the engine writes (latest.txt) and the flags all
        // live here. The folder is the current user's only, so nothing passing audio or words to the engine can be read by
        // another account even if a file in it is created with the default mode (Windows bug round 18). Nothing is deleted.
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
        return dir
    }()

    /// True when system audio can be captured by the in-app Core Audio tap (macOS 14.2+).
    /// The engine then runs system-audio-only and the microphone is never used, so the UI
    /// must NOT gate the app on, or prompt for, the mic. The tap prompts for its own
    /// "record system audio" permission when the engine starts.
    var systemAudioAvailable: Bool {
        if #available(macOS 14.2, *) { return true }
        return false
    }

    var latestTxtPath: URL { appDataFolder.appendingPathComponent("latest.txt") }
    var pauseFlagPath: URL { appDataFolder.appendingPathComponent("pause.flag") }
    var resetFlagPath: URL { appDataFolder.appendingPathComponent("reset.flag") }
    var shutdownFlagPath: URL { appDataFolder.appendingPathComponent("shutdown.flag") }

    private init() {}

    func setDevice(_ id: Int) { selectedDeviceId = id }

    // MARK: - Start Engine

    /// Set when Speechmatics refuses on concurrency. Until it passes, starting is refused.
    private var concurrencyBlockedUntil: Date?

    /// Called just before the engine is launched, so vocab.txt is written fresh. See VocabTerms.
    var prepareVocabulary: (() -> Void)?

    func start(smKey: String) {
        startedAt = Date()
        ClientErrorReporter.resetHeardCounts()   // a problem report counts what THIS engine heard (Windows overnight round 8)
        // The gate lives HERE because six places in MainViewModel call start() directly and
        // none of them consult engineCancelled. After a concurrency refusal each of those
        // paths spawned another engine, and every engine opened another session against an
        // account that was already full — so the app did not merely fail to connect, it kept
        // the account from ever draining. Guarding the callers would mean six correct call
        // sites forever; guarding the entry means none of them can get it wrong.
        if let until = concurrencyBlockedUntil, Date() < until {
            dlog("SM start refused: account is at its concurrent-session limit for another "
                 + "\(Int(until.timeIntervalSinceNow))s. Starting now would take another slot.",
                 tag: "SM")
            return
        }
        guard !smKey.isEmpty else {
            statusText = "NO MIC"
            dlog("SM start: smKey is empty — cannot start", tag: "SM")
            return
        }
        guard !isStarting else {
            dlog("SM start: already starting, skipping duplicate call", tag: "SM")
            return
        }
        isStarting = true
        prepareVocabulary?()
        // BUG-7 FIX: cancel any pending retry timer — a manual/auto start supersedes it.
        retryTimer?.invalidate(); retryTimer = nil

        engineCancelled = false
        stoppedByUser = false      // a fresh start supersedes any earlier deliberate stop
        authErrorHandled = false   // fresh start → allow a new auth error to be reported
        // Same for a concurrency refusal. This flag was never cleared, so only the FIRST refusal
        // in a whole app run was handled; every later one returned at the guard, nothing
        // blocked the restarts and nothing told the person why.
        concurrencyHandled = false
        isReady = false            // becomes true when the engine reports it's online
        nukePreviousProcesses()
        killAndDispose()

        // The launch itself waits behind any engine still closing its speech session, but never on the
        // main thread: waiting for the old engine here froze the whole window for up to 1.5 s on every
        // restart. The queue is serial, so the new engine still starts only after the old one has
        // ended, and a stop() or a newer start() that arrives in the meantime cancels this launch.
        startGeneration &+= 1
        let generation = startGeneration
        endQueue.async { [weak self] in
            DispatchQueue.main.async {
                guard let self else { return }
                guard self.startGeneration == generation, !self.engineCancelled else {
                    self.isStarting = false
                    dlog("SM start cancelled before launch (stopped or superseded)", tag: "SM")
                    return
                }
                self.launchEngine(smKey: smKey)
            }
        }
    }

    /// Bumped by every start() and stop(). A launch queued behind an ending engine only goes ahead if
    /// this is still the number it was queued with, so a close during a start stops the engine it was
    /// starting and two requests can never launch two engines.
    private var startGeneration = 0

    /// Engines are ended one at a time, in order, off the main thread.
    private let endQueue = DispatchQueue(label: "replysis.engine.end", qos: .userInitiated)

    // ── The first start on a computer is warmed up while the person is still signing in (Windows 1.0.30) ──
    //
    // The shared engine has a `--warmup` flag: it loads everything it uses and exits (0.76 s the first time, 0.2 s after) and
    // touches no audio and no network. Run once at launch in the background, it makes the system open, scan and cache the
    // seventy odd engine files then, not while somebody waits for "connecting" on a computer that has never run the engine.
    // An older engine rejects the flag and exits, harmlessly.
    nonisolated(unsafe) private static var warmedUp = false

    func warmUpFiles() {
        guard !Self.warmedUp else { return }
        Self.warmedUp = true
        let resources = Bundle.main.bundleURL.appendingPathComponent("Contents").appendingPathComponent("Resources")
        let execDir = URL(fileURLWithPath: Bundle.main.executablePath ?? "").deletingLastPathComponent()
        let candidates = [resources.appendingPathComponent("speechmatics_engine").appendingPathComponent("speechmatics_engine"),
                          resources.appendingPathComponent("speechmatics_engine"),
                          execDir.appendingPathComponent("speechmatics_engine")]
        let isFile: (URL) -> Bool = { url in
            var directory: ObjCBool = false
            return FileManager.default.fileExists(atPath: url.path, isDirectory: &directory) && !directory.boolValue
                && FileManager.default.isExecutableFile(atPath: url.path)
        }
        guard let binary = candidates.first(where: isFile) else { return }
        DispatchQueue.global(qos: .utility).async {
            let task = Process()
            task.executableURL = binary
            task.arguments = ["--warmup"]
            task.standardOutput = FileHandle.nullDevice
            task.standardError = FileHandle.nullDevice
            let started = Date()
            do { try task.run() } catch {
                dlog("SM: engine warm-up could not start: \(error.localizedDescription)", tag: "SM")
                return
            }
            // It takes under a second; if something is wrong it must not linger.
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 20) { if task.isRunning { task.terminate() } }
            task.waitUntilExit()
            dlog("SM: engine warm-up finished in \(Int(Date().timeIntervalSince(started) * 1000)) ms (exit \(task.terminationStatus)); the engine files are opened and cached", tag: "SM")
        }
    }

    private func launchEngine(smKey: String) {
        let baseDir = Bundle.main.bundleURL
            .appendingPathComponent("Contents")
            .appendingPathComponent("Resources")

        // PyInstaller ONEDIR build (current): a FOLDER named speechmatics_engine containing
        // the executable of the same name plus its dependencies, extracted once at BUILD
        // time. This replaces the old onefile build, which re-extracted its entire bundled
        // Python + numpy + pyaudio + speechmatics payload into a fresh /var/folders temp dir
        // on EVERY launch — that self-extraction was the multi-second delay between process
        // spawn and the engine's first printed line (confirmed in the debug log: the
        // "Script folder" was a fresh _MEIxxxxx dir every time). Onedir removes that entirely.
        let onedirPath = baseDir.appendingPathComponent("speechmatics_engine").appendingPathComponent("speechmatics_engine")
        let hasOnedir = FileManager.default.fileExists(atPath: onedirPath.path)

        // Legacy flat-file (onefile) layout — kept as a fallback only, so an older build
        // artifact still runs during a transition instead of hard-failing with NO ENGINE.
        let flatPath = baseDir.appendingPathComponent("speechmatics_engine")
        let hasFlat = !hasOnedir && FileManager.default.fileExists(atPath: flatPath.path)
        let hasBinary = hasOnedir || hasFlat
        let binaryPath = hasOnedir ? onedirPath : flatPath

        let execDir = URL(fileURLWithPath: Bundle.main.executablePath ?? "")
            .deletingLastPathComponent()
        let devBinary = execDir.appendingPathComponent("speechmatics_engine")
        let hasDevBinary = FileManager.default.fileExists(atPath: devBinary.path)

        let syscaptureDir = hasBinary ? baseDir : execDir
        let syscapturePath = syscaptureDir.appendingPathComponent("SystemAudioCapture")
        let hasSysCapture = FileManager.default.fileExists(atPath: syscapturePath.path)

        dlog("SM binary search:", tag: "SM")
        dlog("  Resources path: \(binaryPath.path) → exists=\(hasBinary) (onedir=\(hasOnedir))", tag: "SM")
        dlog("  Exec dir path:  \(devBinary.path) → exists=\(hasDevBinary)", tag: "SM")
        dlog("  SystemCapture:  \(syscapturePath.path) → exists=\(hasSysCapture)", tag: "SM")
        dlog("  AppDataFolder:  \(appDataFolder.path)", tag: "SM")

        guard let engineURL = hasBinary ? binaryPath : (hasDevBinary ? devBinary : nil) else {
            // Must clear isStarting on this early exit — leaving it true made every later
            // start() call (the NO MIC retry button, a Space-press restart, the monitor
            // loop) silently no-op as a "duplicate" for the rest of the session.
            isStarting = false
            statusText = "NO ENGINE"
            dlog("SM FATAL: speechmatics_engine binary NOT FOUND in any location", tag: "SM")
            noteLaunchFailure()
            return
        }

        dlog("SM using binary: \(engineURL.path)", tag: "SM")

        // Args match .NET order: device (optional), mode, syscapture (optional), delay.
        var args: [String] = []
        if selectedDeviceId >= 0 { args += ["-device", "\(selectedDeviceId)"] }
        // BOTH the interviewer (system audio via the in-app Core Audio tap) AND the user's
        // own voice (microphone) are transcribed. The tap alone never triggers the macOS
        // orange mic indicator; the mic does — but the mic is opened idle (start=False) and
        // only records WHILE LISTENING (see SmartAudioStream / set_mic_active in the Python
        // engine), so the dot appears only during the seconds the user is actually speaking.
        // In a real video interview the meeting app (Zoom/Meet/Teams) is already using the
        // mic the whole call, so that dot is present regardless and reveals nothing new.
        //
        // The tap runs IN THE APP PROCESS (SystemAudioTapper), not a helper — a helper
        // process is fed silence by macOS because it doesn't inherit the app's audio
        // permission (confirmed: peak=0.000 from the old helper). In-app, the permission
        // the user granted applies, so it captures real audio. The app streams that PCM
        // to a FIFO the engine reads via -sysfifo.
        //
        // Mic permission is requested lazily on the first Space press. Until it's granted
        // the engine runs system-only; once granted it restarts in BOTH mode.
        // One listening mode (Windows 1.0.45, CHANNEL 2026-11-13): the computer's sound and the microphone are ALWAYS
        // opened together. There is no "System audio only" setting any more; who spoke is decided per turn by the
        // engine (">>> SOURCE"), and the engine turns the microphone down while the call is talking (duck_mic_for_call).
        let settingsPath = appDataFolder.appendingPathComponent("settings.json")
        let savedSettings: [String: Any] = {
            guard let data = try? Data(contentsOf: settingsPath),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
            return obj
        }()
        // The engine hears ONLY this language, so it has to match the interview. Speech in
        // another language comes back as garbled words in this one.
        // A Sarvam language with no key is started in English: without the key the engine exits at once (round 53).
        let language = LanguageRules.engineLanguage(saved: savedSettings["transcriptLanguage"] as? String,
                                                    sarvamKey: savedSettings["sarvamApiKey"] as? String)
        // No microphone permission yet, or no microphone at all: listening runs on the computer's sound alone.
        let micAllowed = micCaptureAllowed
        let micGranted = micAllowed && AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        capturesMicrophone = micGranted
        if !language.isEmpty, language != "en" {
            args += ["-language", language]
            dlog("  Interview language: \(language)", tag: "SM")
        }
        inputRoute.reset(to: micGranted ? AudioInputRoute.current() : nil)
        if micGranted {
            let defaultName = AudioInputRoute.current().flatMap { MicChoice.deviceName($0.deviceID) }
            if let real = MicChoice.replacementForDefault(defaultName: defaultName, inputs: MicChoice.inputDeviceNames()) {
                args += ["--device-name", real]
                dlog("  MIC: the default input '\(defaultName ?? "")' carries the computer's sound, not a voice; using '\(real)'", tag: "SM")
            } else if let defaultName, MicChoice.isNotAMic(defaultName) {
                dlog("  MIC: the default input '\(defaultName)' is not a microphone and no real one was found", tag: "SM")
            }
        }
        var startedSysTap = false
        if !sysAudioCrashed, #available(macOS 14.2, *) {
            let fifo = appDataFolder.appendingPathComponent("sysaudio.pcm").path
            if SystemAudioTapper.shared.start(fifoPath: fifo) {
                // In "both" the engine's mixing loop asks the FIFO reader get_read_available() before every read. The shared engine's
                // _FifoStream lacked it until Windows 7f747da (2026-11-13), and the computer's sound then never reached the recogniser.
                args += ["-mode", micGranted ? "both" : "system", "-sysfifo", fifo]
                dlog("  Audio mode: \(micGranted ? "BOTH (mic + system tap; mic records only while listening)" : "SYSTEM only (mic not granted yet)")", tag: "SM")
                startedSysTap = true
            } else {
                // Only a tap that will not start says the computer's sound is unavailable for this session (a denied permission
                // must not loop a dialog on every restart). A dead engine is not that: see checkEngine.
                sysAudioCrashed = true
                dlog("  in-app tap failed to start → mic-only fallback", tag: "SM")
            }
        }
        if !startedSysTap {
            // NEVER fall back to the microphone when the mic is forbidden.
            //
            // This is the worst failure the app can have. The tap fails on a denied audio
            // permission, on macOS < 14.2, and again after a mid-session crash (sysAudioCrashed).
            // Falling back to "-mode mic" then opened the CANDIDATE'S microphone in Interview
            // Auto: the orange macOS indicator lights up mid-interview, and their own spoken
            // answer is transcribed and answered back as though the interviewer had asked it —
            // the exact thing the mode exists to prevent, happening silently at the worst
            // possible moment. Refuse, and say why.
            guard micAllowed else {
                isStarting = false
                statusText = "NO AUDIO"
                monitorTimer?.invalidate(); monitorTimer = nil
                dlog("SM: system-audio tap unavailable and the microphone is not permitted in this mode — refusing to capture rather than opening the mic", tag: "SM")
                onCaptureUnavailable?()
                return
            }
            args += ["-mode", "mic"]
            dlog("  Audio mode: mic only (system-audio tap unavailable)", tag: "SM")
        }
        // LOWERED 0.8->0.7 (2026-07-16) — this is Speechmatics' documented HARD FLOOR, the
        // fastest this parameter is allowed to go. "fixed" mode (see below) means every word
        // waits this full duration before being committed as FINAL, so this is now the
        // fastest finalization Speechmatics permits. There is no further safe room on this
        // specific lever — 0.7 is the enforced minimum, not just a suggestion.
        // Latency budget, measured rather than assumed. Before this the app waited 0.70s
        // (max_delay) + 0.80s (the engine's default silence trigger, which Mac never
        // overrode) = ~1.5s after someone stopped talking before the request even left,
        // and the product is sold on answering instantly.
        //
        // max_delay is how long Speechmatics holds a word back to improve it with what
        // comes after; utterance-silence is how long a pause must last to count as the end
        // of a turn. Both trade accuracy for speed and neither is free: too low a silence
        // trigger cuts people off mid-thought, which costs a whole extra round trip and is
        // far worse than the 200ms it saved.
        //
        // 0.55 / 0.60 removes ~0.35s of the ~1.5s. The remaining budget is the model's, and
        // the PERF lines now say which half is which.
        // NOT -utterance-silence. The flag exists in the shared SOURCE but not in the engine
        // BINARY this app ships (build 9be432f, frozen 2026-08-25, before Windows added it).
        // Passing it makes argparse reject the whole command line and the engine exits at
        // once, so the app sits on "Connecting" forever with no error — which is exactly what
        // it did for twenty minutes after I added it.
        //
        // The lesson is the one this codebase keeps relearning: the source and the shipped
        // artifact are different things. `speechmatics_engine --help` lists what the BINARY
        // accepts — --device --sysdevice --max-delay --mode --sysfifo — and that list, not
        // the .py, is the contract. Restore the 0.80s saving by rebuilding the engine from
        // current shared source, then adding the flag back and checking --help again.
        args += ["-max-delay", "0.55"]

        // Key ONLY via env var (matches the working .NET app); APP_DATA_DIR points the
        // engine at the same folder the UI polls.
        var env = ProcessInfo.processInfo.environment
        env["SPEECHMATICS_API_KEY"] = smKey
        env["APP_DATA_DIR"] = appDataFolder.path
        // Deepgram first, Speechmatics as fallback, decided inside the engine: with DG_TOKEN
        // set and the default language (en) it runs Deepgram, and hands over to Speechmatics
        // in the same process on a 401/402/403/429 handshake or two failed connections. No
        // token means exactly the old behaviour, so this is safe on any backend.
        let dg = UserSession.shared.deepgramToken
        if !dg.isEmpty {
            env["DG_TOKEN"] = dg
            // As Windows (MainWindow 7549, 7553): Flux, Deepgram's conversation model, sends the words every 0.24 s instead
            // of once a second and decides itself when the speaker finished, and English stays on Deepgram (the owner does
            // not want the slower Speechmatics handover). Environment variables, so an engine that does not know them carries
            // on as before. The engine falls back to nova-3 by itself if Flux keeps failing. Owner 2026-11-14: "in windows
            // its 0.3 sec fast".
            env["REPLYSIS_DEEPGRAM_MODEL"] = "flux"
            env["REPLYSIS_DEEPGRAM_ONLY"] = "1"
            dlog("SM: Deepgram token passed to the engine — Deepgram Flux, as Windows", tag: "SM")
        } else {
            env.removeValue(forKey: "DG_TOKEN")   // never inherit one from the launching shell
        }
        // Sarvam key for Telugu and the other languages Speechmatics cannot do. Passed by
        // environment, never on the command line, exactly like the Speechmatics key.
        if let sarvam = savedSettings["sarvamApiKey"] as? String,
           !sarvam.trimmingCharacters(in: .whitespaces).isEmpty {
            env["SARVAM_API_KEY"] = sarvam.trimmingCharacters(in: .whitespaces)
        } else {
            env.removeValue(forKey: "SARVAM_API_KEY")
        }
        // Point OpenSSL at the CA bundle we SHIP, instead of whatever path happened to be
        // compiled into the Python that froze the engine.
        //
        // This shipped broken in 1.0.245. The engine never mentions certifi or SSL_CERT_FILE,
        // so it relied entirely on OpenSSL's built-in default cert path. Built locally with
        // Apple's Python 3.9 that path is /private/etc/ssl/cert.pem, which exists on every
        // Mac, so it worked by luck for years. CI builds with python 3.12 from
        // actions/setup-python, whose default path exists on the RUNNER and nowhere else —
        // so every connection failed with CERTIFICATE_VERIFY_FAILED and transcription was
        // dead on arrival. Nothing in the build changed; only which machine ran it.
        // certifi is already inside the bundle, it simply was never pointed at.
        if let cacert = Bundle.main.url(forResource: "speechmatics_engine", withExtension: nil)?
            .appendingPathComponent("_internal/certifi/cacert.pem"),
           FileManager.default.fileExists(atPath: cacert.path) {
            env["SSL_CERT_FILE"] = cacert.path
            env["REQUESTS_CA_BUNDLE"] = cacert.path
            dlog("SSL: engine will verify against bundled CA store", tag: "SM")
        } else {
            // Never fail silently here: without this the app connects to nothing at all,
            // and the symptom ("Connecting…" forever) looks like a network problem.
            dlog("SSL: bundled CA store MISSING — connections will fail cert verification",
                 tag: "SM")
        }

        dlog("SM launching with args: \(args.joined(separator: " "))", tag: "SM")
        dlog("SM API key length: \(smKey.count) chars", tag: "SM")
        dlog("SM app mic authorizationStatus=\(AVCaptureDevice.authorizationStatus(for: .audio).rawValue) (0=undetermined,2=denied,3=authorized)", tag: "SM")

        // Launch DISCLAIMED so the engine (and the worker it forks) inherit OUR mic/screen
        // TCC grant instead of needing their own. Root fix for "engine opens the mic but
        // gets only silence" (macOS feeds zeros to a helper without its own permission).
        guard let pid = spawnEngineDisclaimed(path: engineURL.path, args: args, env: env) else {
            isStarting = false
            statusText = "ENGINE ERR"
            dlog("SM launch FAILED (posix_spawn returned error)", tag: "SM")
            noteLaunchFailure()
            return
        }
        consecutiveSpawnFailures = 0
        engineLaunchedAt = Date()
        enginePid = pid
        isRunning = true
        statusText = "READY"
        dlog("SM engine started successfully (pid=\(pid)) [TCC-disclaimed → inherits app mic]", tag: "SM")
        monitorPipes()
        watchForExit(pid: pid)
        startMonitorTimer()
        // BUG-13 FIX: clear isStarting after all setup is complete, not before startMonitorTimer
        isStarting = false
    }

    // MARK: - posix_spawn with TCC responsibility disclaim

    /// Spawn the engine so it DISCLAIMS its own TCC responsibility → the main app becomes
    /// the responsible process and the engine uses the app's Microphone / Screen Recording
    /// grant. This is why there's no second "InterviewCopilot" permission row and why the
    /// engine finally receives real audio. Returns the child pid, or nil on spawn failure.
    private func spawnEngineDisclaimed(path: String, args: [String], env: [String: String]) -> pid_t? {
        var outP: [Int32] = [0, 0]
        var errP: [Int32] = [0, 0]
        guard pipe(&outP) == 0 else { return nil }
        guard pipe(&errP) == 0 else { close(outP[0]); close(outP[1]); return nil }

        var fa: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&fa)
        posix_spawn_file_actions_adddup2(&fa, outP[1], 1)   // child stdout → outP write end
        posix_spawn_file_actions_adddup2(&fa, errP[1], 2)   // child stderr → errP write end
        posix_spawn_file_actions_addclose(&fa, outP[0])
        posix_spawn_file_actions_addclose(&fa, errP[0])

        var attr: posix_spawnattr_t?
        posix_spawnattr_init(&attr)
        // disclaim removed: engine is now signed --identifier "com.bindualekhya.InterviewCopilot"
        // so it shares the main app's TCC identity. No disclaim = engine inherits parent's mic
        // grant directly, and only ONE "InterviewCopilot" entry appears in System Settings.

        let argv: [UnsafeMutablePointer<CChar>?] = ([path] + args).map { strdup($0) } + [nil]
        let envp: [UnsafeMutablePointer<CChar>?] = env.map { strdup("\($0.key)=\($0.value)") } + [nil]

        var pid: pid_t = 0
        let rc = posix_spawn(&pid, path, &fa, &attr, argv, envp)

        // Parent no longer needs the write ends; close so EOF propagates when the child exits.
        close(outP[1]); close(errP[1])
        posix_spawn_file_actions_destroy(&fa)
        posix_spawnattr_destroy(&attr)
        for p in argv where p != nil { free(p) }
        for p in envp where p != nil { free(p) }

        guard rc == 0 else {
            close(outP[0]); close(errP[0])
            return nil
        }
        outHandle = FileHandle(fileDescriptor: outP[0], closeOnDealloc: true)
        errHandle = FileHandle(fileDescriptor: errP[0], closeOnDealloc: true)
        return pid
    }

    /// Look up the private `responsibility_spawnattrs_setdisclaim` at runtime (via dlsym so
    /// a missing symbol can never crash us) and set disclaim=1 on the spawn attributes.
    private func setSpawnDisclaim(_ attr: UnsafeMutablePointer<posix_spawnattr_t?>) {
        typealias DisclaimFn = @convention(c) (UnsafeMutablePointer<posix_spawnattr_t?>?, Int32) -> Int32
        // RTLD_DEFAULT
        guard let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_spawnattrs_setdisclaim") else {
            dlog("SM: responsibility_spawnattrs_setdisclaim not found — engine may need its own mic grant", tag: "SM")
            return
        }
        let fn = unsafeBitCast(sym, to: DisclaimFn.self)
        _ = fn(attr, 1)
    }

    private func watchForExit(pid: pid_t) {
        let src = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .global())
        src.setEventHandler { [weak self] in
            var st: Int32 = 0
            waitpid(pid, &st, WNOHANG)   // reap zombie so kill(pid,0) returns ESRCH
            src.cancel()
            // BUG-6 FIX: call checkEngine() immediately rather than waiting up to 3s
            // for the monitor timer — eliminates the dead-transcription window after a crash.
            Task { @MainActor [weak self] in
                if let self {
                    let wait = EngineRestartPolicy.waitAfterExit(livedSeconds: Date().timeIntervalSince(self.engineLaunchedAt), quickExits: &self.quickExits)
                    self.restartNotBefore = Date().addingTimeInterval(wait)
                    // Quick exits never turn the computer's sound off: a refused key or a busy microphone exit just as fast,
                    // and dropping the sound for them left the interviewer unheard (tried 2026-12-02, engine_death_keeps_tap).
                    if wait > 0 { dlog("SM: the engine exited \(self.quickExits) times right after starting; next start in \(Int(wait)) s", tag: "SM") }
                }
                self?.isRunning = false
                // The process is gone, so nothing is transcribing regardless of what the
                // last STATUS line said. Without this the flag stayed true through every
                // branch of the restart handler, including the ones that give up entirely.
                self?.isReady = false
                self?.checkEngine()
            }
        }
        src.resume()
        exitSource = src
    }

    // MARK: - Pipe monitoring (auth-error detection on BOTH streams)

    private func monitorPipes() {
        // The Speechmatics auth rejection ("not_authorised") arrives on STDOUT, not stderr,
        // so we watch both. Either stream can surface the failure.
        // [weak self] prevents the pipe handler from keeping the engine alive after disposal.
        let onData: @Sendable (FileHandle, String) -> Void = { [weak self] fh, source in
            let data = fh.availableData
            guard !data.isEmpty, let line = String(data: data, encoding: .utf8) else { return }
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                Task { @MainActor in dlog("SM \(source): \(trimmed)", tag: "SM") }
                for part in trimmed.split(separator: "\n") { ClientErrorReporter.noteEngineLine(String(part).trimmingCharacters(in: .whitespaces)) }
            }
            if ListeningProblems.isConnectionTrouble(line) {
                Task { @MainActor [weak self] in self?.noteConnectionTrouble() }
            }
            if ListeningProblems.isProviderFaultLine(line) {
                Task { @MainActor [weak self] in self?.lastProviderFaultAt = Date() }
            }
            if Self.isNoSpeechKeyExit(line) {
                Task { @MainActor [weak self] in self?.handleNoSpeechKeyExit() }
            } else if Self.isConcurrencyLimit(line) {
                Task { @MainActor [weak self] in self?.handleConcurrencyLimit() }
            } else if Self.isAuthFailure(line) {
                let exhausted = Self.isBalanceExhausted(line)
                Task { @MainActor [weak self] in self?.handleAuthError(balanceExhausted: exhausted) }
            }
            // The engine prints "STATUS: ONLINE" once the websocket is connected and it's
            // pulling audio — the moment speaking will really be transcribed.
            if let r = line.range(of: "ENGINE BUILD: ") {
                let id = line[r.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
                Task { @MainActor [weak self] in
                    self?.engineBuildId = id
                    dlog("Engine build: \(id)", tag: "SM")
                }
            }
            // CONTRACT:RUNTIME — see ENGINE_CONTRACT.md and verify_engine_contract.py
            if line.contains("NO_MICROPHONE_WAITING") {
                Task { @MainActor [weak self] in self?.onNoMicrophone?(true) }
            } else if line.contains("NO_MICROPHONE:") {
                Task { @MainActor [weak self] in self?.onNoMicrophone?(false) }
            }
            // CONTRACT:RUNTIME — see ENGINE_CONTRACT.md and verify_engine_contract.py
            if line.contains("MICROPHONE CONNECTED") {
                Task { @MainActor [weak self] in self?.onMicrophoneConnected?() }
            }
            // Audio is reaching the engine (any non-zero amplitude).
            // CONTRACT:RUNTIME — see ENGINE_CONTRACT.md and verify_engine_contract.py
            if line.contains("AUDIO live") {
                Task { @MainActor [weak self] in self?.lastAudioActivityAt = Date() }
            }
            // Words are coming back out. An EMPTY result does not count — that is precisely
            // what a deaf engine emits.
            //
            // The count is PARSED, not matched as the literal "(0 chars)". That string
            // appears nowhere in the engine: it is produced by
            // print(f">>> FINAL received ({len(display)} chars)"), so matching it coupled
            // this detector to the phrasing of a sentence. Reword the log line and the
            // detector silently stops telling an empty result from a real one — which
            // disables half of it without changing a single line here.
            // CONTRACT:RUNTIME("received (") — declared inline because the dependency lives
            // in charCount(), which reads the NUMBER out of the line rather than matching
            // the sentence, so there is no literal at this call site to extract.
            if let n = Self.charCount(in: line), n > 0 {
                Task { @MainActor [weak self] in self?.lastWordsAt = Date() }
                if line.contains("FINAL received") {
                    Task { @MainActor [weak self] in self?.onFinalWords?() }
                }
            }
            // The microphone read stopped returning. See handleMicHang — this line is printed
            // ONCE per process, so it is a signal, never something to count.
            if line.contains("READ TIMEOUT"), line.contains("MIC") {
                Task { @MainActor [weak self] in self?.handleMicHang() }
            }
            // CONTRACT:RUNTIME — see ENGINE_CONTRACT.md and verify_engine_contract.py
            if line.contains("STATUS: ONLINE") || line.contains("ENGINE: READY") {
                Task { @MainActor [weak self] in
                    if let self, !self.isReady {
                        if let since = self.offlineSince { ActivityLog.record("speech_reconnected", ["ms": Int(Date().timeIntervalSince(since) * 1000)]) }
                        else { ActivityLog.record("speech_connected", ["ms": Int(Date().timeIntervalSince(self.startedAt ?? Date()) * 1000)]) }
                    }
                    self?.isReady = true
                    self?.offlineSince = nil      // live again; the offline clock stops
                    self?.offlineRestarts = 0
                    self?.credentialRecoveryAttempt = 0
                    self?.backupOffRestarts = 0
                }
            }
            // A dropped session is NOT the same event as a crashed process, and handling
            // only one leaves the app believing transcription still works. This is the
            // drop; watchForExit() below is the crash.
            // CONTRACT:RUNTIME — see ENGINE_CONTRACT.md and verify_engine_contract.py
            for part in line.split(separator: "\n") where part.hasPrefix(">>> SOURCE ") {
                let who = part.dropFirst(">>> SOURCE ".count).trimmingCharacters(in: .whitespaces)
                Task { @MainActor [weak self] in self?.onTurnSource?(who) }
            }
            // Unclear speech near the microphone the shared engine took off the screen (room voices, another language): for
            // the admin page, once a minute at most (Windows 2026-11-29 "admin page reports for the new features").
            if line.contains(">>> TURN DROPPED") {
                ActivityLog.record("turn_ignored", ["why": "unclear"])
            }
            if line.contains("audio upload stalled") {
                Task { @MainActor [weak self] in self?.onUploadStalled?() }
            }
            if line.contains(">>> SPEECH FINAL") {
                Task { @MainActor [weak self] in self?.onSpeechFinal?() }
            }
            if line.contains("UTTERANCE END") {
                Task { @MainActor [weak self] in
                    self?.lastUtteranceEndAt = Date()
                    self?.onUtteranceEnd?()
                }
            }
            // CONTRACT:ONFAIL — see ENGINE_CONTRACT.md and verify_engine_contract.py
            //
            // "EndOfTranscript" used to be matched here too and never once fired. The
            // engine registers an EndOfTranscript event handler, but what that handler
            // PRINTS is ">>> STATUS: OFFLINE" — the literal string was never on stdout, on
            // either engine. A second condition that can never be true reads as redundancy
            // and is really a dependency on something that does not exist; the contract
            // test found it by asking the engine for a line no engine ever emitted.
            if line.contains("STATUS: OFFLINE") {
                Task { @MainActor [weak self] in
                    if self?.isReady == true { ActivityLog.record("speech_dropped", ["why": "offline"]) }
                    self?.isReady = false
                    if self?.offlineSince == nil { self?.offlineSince = Date() }
                    dlog("SM: session dropped — transcription is no longer live", tag: "SM")
                }
            }
            // The engine's own recovery is a flat "Retrying in 60s". Measured after the Mac
            // slept: every endpoint failed DNS the moment the network came back, and the
            // engine then sat for a minute while the app looked armed and answered nothing.
            // A minute of that in an interview is the whole interview.
            if line.contains("All endpoints failed") {
                Task { @MainActor [weak self] in
                    if self?.isReady == true { ActivityLog.record("speech_dropped", ["why": "all_endpoints_failed"]) }
                    self?.isReady = false
                    if self?.offlineSince == nil { self?.offlineSince = Date() }
                }
            }
        }
        outHandle?.readabilityHandler = { onData($0, "stdout") }
        errHandle?.readabilityHandler = { onData($0, "stderr") }
    }

    /// A GENUINE auth/key failure. Phrases are specific so transient noise can't
    /// false-positive and wrongly kill transcription mid-interview.
    /// Specifically: the account is out of money, rather than the key being wrong. Same
    /// handling, different thing to tell the user — one is ours to fix, the other is theirs.
    nonisolated static func isBalanceExhausted(_ line: String) -> Bool {
        let low = line.lowercased()
        return low.contains("contract blocked") || low.contains("credit balance exhausted")
    }

    private var connectionTroubleTimes: [Date] = []
    private func noteConnectionTrouble() {
        let now = Date()
        connectionTroubleTimes = connectionTroubleTimes.filter { now.timeIntervalSince($0) < Self.troubleWindow } + [now]
    }
    /// Three or more of those in four minutes: not a hiccup, a weak connection. Two in 90 s told people with a working line
    /// that their connection keeps dropping (Windows false-alarm hunt, 2026-10-22).
    static let troubleWindow: TimeInterval = 240
    static let troubleCount = 3
    var connectionIsPoor: Bool {
        let now = Date()
        return connectionTroubleTimes.filter { now.timeIntervalSince($0) < Self.troubleWindow }.count >= Self.troubleCount
    }
    #if DEBUG
    func debugSimulateConnectionTrouble() { for _ in 0..<Self.troubleCount { noteConnectionTrouble() } }
    #endif

    /// Speechmatics refusing because the ACCOUNT already has its allowed number of live
    /// sessions. Distinct from an auth failure: the key is fine and it clears by itself once
    /// the other sessions end. It is kept apart from the ordinary transient errors because
    /// retrying fast makes it strictly worse — every attempt opens another session, so the
    /// loop sustains the exact condition it is retrying against, while the UI sits on
    /// "connecting" with nothing to explain why. Seen live: a session killed with SIGKILL
    /// never closes its socket, so the server holds the slot until it times out, and the
    /// next launch is refused by a ghost of the previous one.
    nonisolated static func isConcurrencyLimit(_ line: String) -> Bool {
        let low = line.lowercased()
        return low.contains("quota_exceeded") || low.contains("concurrent quota")
            || low.contains("limit of sessions")
    }

    nonisolated static func isAuthFailure(_ line: String) -> Bool {
        let low = line.lowercased()
        // A blocked contract is an AUTH failure, not a transient one. Speechmatics answers
        // {'type': 'not_allowed', 'reason': 'Contract blocked: Credit Balance Exhausted'}
        // when the balance runs out. On Windows that matched nothing here, so the engine
        // retried on a doubling backoff forever while the UI said "connecting" — a state it
        // could never leave, because no amount of retrying adds credit to the account.
        if low.contains("contract blocked") || low.contains("credit balance exhausted")
            || low.contains("not_allowed") || low.contains("not allowed") { return true }
        return low.contains("invalid api key")   || low.contains("invalid_api_key")
            || low.contains("authentication failed")
            || low.contains("unauthorized")       || low.contains("unauthorised")
            || low.contains("not_authorised")     || low.contains("not_authorized")
            || low.contains("not authorised")     || low.contains("not authorized")
            || low.contains("invalid token")      || low.contains("403 forbidden")
    }

    /// Speechmatics rejected the key. Stop the futile fast-retry loop, tell the UI, and
    /// switch to a slow 60s re-fetch so we auto-recover the moment the server key is fixed.
    private(set) var balanceExhausted = false

    /// True while the account is known to be full. The window reads this to explain itself.
    var accountBusy: Bool { concurrencyBlockedUntil.map { Date() < $0 } ?? false }

    var onConcurrencyLimit: (() -> Void)?

    #if DEBUG
    /// For the flow test only: the speech service cannot be made to refuse on demand, so this
    /// runs the same handler a real refusal runs.
    func debugSimulateConcurrencyRefusal() { handleConcurrencyLimit() }
    #endif
    private var concurrencyHandled = false

    /// Stop hammering, and say what is actually wrong.
    private func handleConcurrencyLimit() {
        guard !concurrencyHandled else { return }
        concurrencyHandled = true
        concurrencyBlockedUntil = Date().addingTimeInterval(60)
        // Throw away the cached token. A refusal is the one moment a cached token has proved
        // itself wrong, and this is the trap that cost the owner hours: the backend's account
        // key was swapped server-side and nothing changed, because both apps kept presenting a
        // token they had already saved, minted against the old exhausted account. Mac caches
        // in the Keychain rather than a file, and discards it when the USER changes but not
        // when the ACCOUNT BEHIND the user changes — which is the case that actually happened
        // and made a correct server-side fix look inert. Windows does the same on refusal.
        UserSession.shared.discardCachedSpeechKey()
        dlog("SM: account is at its concurrent-session limit — refusing starts for 60s", tag: "SM")
        statusText = "SESSION IN USE"
        engineCancelled = true
        monitorTimer?.invalidate(); monitorTimer = nil
        killAndDispose()
        onConcurrencyLimit?()
        // 60s, not the usual fast backoff. The slot is held by another session and clears on
        // its own; retrying sooner only opens more attempts against a full account.
        startRetryTimer(interval: 60)
    }

    /// The server had no speech key for us this time (it sent the placeholder, or the engine
    /// exited saying so). That is the server's state, never the customer's: fetch a new key and
    /// start again in 3, 10, 30 s, then every minute, with no KEY ERROR. From the second try the
    /// cached tokens are renewed in case they are what was refused.
    private func restartWithFreshSpeechKey(reason: String) {
        backupOffRestarts += 1
        let waits: [TimeInterval] = [3, 10, 30]
        let wait = backupOffRestarts <= waits.count ? waits[backupOffRestarts - 1] : 60
        let renew = backupOffRestarts >= 2
        dlog("SM: \(reason) in \(Int(wait))s", tag: "SM")
        engineCancelled = true
        monitorTimer?.invalidate(); monitorTimer = nil
        killAndDispose()
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            guard let self, !self.isRunning, !self.stoppedByUser else { return }
            if await UserSession.shared.fetchSpeechmaticsKeyAsync(forceRefresh: renew), !self.isRunning, !self.stoppedByUser {
                self.start(smKey: UserSession.shared.speechmaticsKey)
            }
        }
    }

    /// The shared engine (Windows, MAC_CATCHUP 2026-11-07) prints this and exits with code 2,
    /// no FATAL, when the key it was given is the server's placeholder.
    nonisolated static func isNoSpeechKeyExit(_ line: String) -> Bool {
        line.contains("No speech key from the server right now")
    }

    private func handleNoSpeechKeyExit() {
        guard !authErrorHandled else { return }
        authErrorHandled = true
        // The exit can be seen by checkEngine first, which takes a dead engine for a refused
        // system audio grant. This exit is about the key, so keep system audio on.
        sysAudioCrashed = false
        restartWithFreshSpeechKey(reason: "the server had no speech key; fetching a new one")
    }

    private func handleAuthError(balanceExhausted: Bool = false) {
        guard !authErrorHandled else { return }   // report once per engine start
        authErrorHandled = true
        // THE BACKUP IS SWITCHED OFF, NOT BROKEN. When Speechmatics is down the server still
        // answers /stt/key, with a Deepgram token and this placeholder in place of the
        // Speechmatics key (Windows, CHANNEL.md 2026-11-04). The engine only reaches the
        // backup after Deepgram dropped twice, so the refusal here says nothing about the
        // account: go back to Deepgram within seconds, quietly, instead of "KEY ERROR" and a
        // ten minute wait.
        if UserSession.shared.speechmaticsKey == Self.backupUnavailableKey,
           !UserSession.shared.deepgramToken.isEmpty {
            restartWithFreshSpeechKey(reason: "the backup service is off (placeholder key); back to Deepgram")
            return
        }
        self.balanceExhausted = balanceExhausted
        dlog("SM KEY ERROR — Speechmatics rejected the speech key. Pausing fast retries; will re-fetch every 60s.", tag: "SM")
        // The token on disk is the one that was just refused. Leaving it there means every
        // retry presents the same dead credential for its full hour, and the retry loop
        // looks broken for a reason nothing on screen can explain.
        UserSession.shared.discardCachedSpeechKey()
        statusText = "KEY ERROR"
        engineCancelled = true
        monitorTimer?.invalidate(); monitorTimer = nil
        killAndDispose()
        onKeyError?()
        // Slower than the ordinary 60s retry ON PURPOSE. Every attempt after an auth failure
        // mints a fresh token, and the allowance is twelve an hour — a one-minute loop would
        // exhaust it inside ten minutes and lock the account out of both apps while trying to
        // recover from a problem retrying cannot fix. Ten minutes still recovers on its own,
        // promptly enough, once billing is restored.
        startRetryTimer(interval: 600)
        // BUT FIRST, ONE IMMEDIATE TRY. The usual cause of a rejection mid-session is not a
        // broken account: it is the hour-long token simply running out, and a fresh one fixes
        // it at once. Waiting the full ten minutes left the candidate deaf for ten minutes of
        // an interview (Windows measured the same failure, MAC_CATCHUP 2026-09-17). One quick
        // attempt per ten minutes keeps the loop the comment above guards against impossible;
        // the ten-minute timer is still there if this one fails, and it stands down by itself
        // once the engine is running again.
        if !balanceExhausted {
            // 5, 15, 30 seconds, then every minute — never permanent (RecoveryPolicy).
            recoveryMintTimes.removeAll { Date().timeIntervalSince($0) > 3600 }
            let wait = RecoveryPolicy.credentialRenewalWait(attempt: credentialRecoveryAttempt,
                                                            mintsInLastHour: recoveryMintTimes.count)
            credentialRecoveryAttempt += 1
            lastQuickKeyRecoveryAt = Date()
            dlog("SM: key rejected — renewing it in \(Int(wait))s (attempt \(credentialRecoveryAttempt))", tag: "SM")
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
                guard let self, !self.isRunning, !self.stoppedByUser else { return }
                self.recoveryMintTimes.append(Date())
                if await UserSession.shared.fetchSpeechmaticsKeyAsync(), !self.isRunning, !self.stoppedByUser {
                    self.start(smKey: UserSession.shared.speechmaticsKey)
                }
            }
        }
    }

    // MARK: - A microphone that stops answering

    private var micHangRestarts = 0
    /// Last time a key rejection got an immediate re-fetch rather than the ten-minute wait.
    private var lastQuickKeyRecoveryAt = Date.distantPast
    private var lastMicRestartAt = Date.distantPast
    /// At most this many engine restarts for a hung microphone in one session, and never two
    /// inside a minute: a restart that does not help must not become a loop.
    private let maxMicHangRestarts = 5

    /// The engine's microphone read stopped returning — it prints "MIC READ TIMEOUT ... this is
    /// why no audio ever gets through" and hands back silence from then on.
    ///
    /// Nothing recovers from it. The engine's own input-switching only runs for a microphone
    /// that was NEVER heard ("not _mic_ever_heard"), which is the opposite case, and the
    /// warning is printed once per process, so the log goes quiet while the app sits deaf with
    /// everything looking healthy: the process alive, the websocket up, the transcript empty.
    /// Measured on this Mac, 2026-09-16: deaf from 00:46:57 until the session ended, four test
    /// scenarios in a row heard nothing, and the only visible consequence was the idle timer
    /// eventually stopping the microphone for "no speech".
    ///
    /// Only replacing the process fixes it. Confirmed first: if words arrive in the next couple
    /// of seconds the read recovered on its own and the restart is skipped.
    private func handleMicHang() {
        guard !engineCancelled, !stoppedByUser, isRunning else { return }
        let wordsBefore = lastWordsAt
        let expectedPID = enginePid
        dlog("SM: the engine says its microphone read is hanging — checking whether anything still arrives", tag: "SM")
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            guard let self, !self.engineCancelled, !self.stoppedByUser, self.isRunning,
                  self.enginePid == expectedPID else { return }
            guard self.lastWordsAt <= wordsBefore else {
                dlog("SM: words are still arriving — the microphone read recovered by itself", tag: "SM")
                return
            }
            guard self.micHangRestarts < self.maxMicHangRestarts,
                  Date().timeIntervalSince(self.lastMicRestartAt) > 60 else { return }
            let key = UserSession.shared.speechmaticsKey
            guard !key.isEmpty else { return }
            self.micHangRestarts += 1
            self.lastMicRestartAt = Date()
            dlog("SM: microphone still deaf — restarting the engine (\(self.micHangRestarts) of \(self.maxMicHangRestarts))", tag: "SM")
            self.isReady = false
            self.killAndDispose()
            self.start(smKey: key)
        }
    }

    private func startMonitorTimer() {
        monitorTimer?.invalidate()
        monitorTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.checkEngine() }
        }
    }

    /// When transcription went offline while the process stayed alive, or nil when live.
    private var offlineSince: Date?
    private var lastOfflineRestartAt = Date.distantPast
    private var offlineRestarts = 0
    /// How long to let the engine's own retry try before restarting it outright.
    private static let offlineGrace: TimeInterval = 6
    private static let offlineRestartCooldown: TimeInterval = 20
    private static let maxOfflineRestarts = 8

    private func checkEngine() {
        guard !engineCancelled else { return }
        // A launch is queued behind an engine that is still closing its session. That is progress, not a
        // dead engine, and asking for another start now would only be refused as a duplicate.
        guard !isStarting else { return }

        // TRANSCRIPTION OFFLINE WHILE THE PROCESS IS FINE. The monitor below only notices a
        // DEAD process, so a live engine with a dropped websocket was invisible to it: the
        // app kept listening, the header stayed armed, and nothing was answered until the
        // engine's own 60-second timer came round. Restart it ourselves instead, which
        // re-resolves DNS and reconnects in about a second. Bounded, so a genuinely offline
        // machine does not turn into a restart loop.
        if isRunning, !isReady, let since = offlineSince,
           Date().timeIntervalSince(since) >= Self.offlineGrace,
           Date().timeIntervalSince(lastOfflineRestartAt) >= Self.offlineRestartCooldown,
           offlineRestarts < Self.maxOfflineRestarts {
            let key = UserSession.shared.speechmaticsKey
            if !key.isEmpty {
                offlineRestarts += 1
                lastOfflineRestartAt = Date()
                offlineSince = nil
                // START THE NEW SESSION DEAF TO THE OLD ONE. Measured: after a restart the
                // reconnected engine emitted words built from audio buffered across the
                // outage — "One, two. So you . As a matter . He was a poor" — and the app
                // answered that as a question. Whatever was captured while nobody could
                // hear it is not a question anyone asked.
                clearLatestTxt()
                writeResetFlag()
                dlog("checkEngine: transcription offline for \(Int(Date().timeIntervalSince(since)))s — restarting the engine instead of waiting for its 60s retry (\(offlineRestarts)/\(Self.maxOfflineRestarts))", tag: "SM")
                statusText = "CONNECTING"
                killAndDispose()
                start(smKey: key)
                return
            }
        }
        // PortAudio snapshots device indexes at startup. Reopen after a stable OS route
        // change, including Bluetooth sample-rate changes when a meeting starts.
        if isRunning, capturesMicrophone, selectedDeviceId < 0,
           inputRoute.shouldReconnect(to: AudioInputRoute.current()) {
            let key = UserSession.shared.speechmaticsKey
            if !key.isEmpty {
                dlog("Default microphone changed — reconnecting audio automatically", tag: "SM")
                isReady = false
                statusText = "CONNECTING"
                MicPrimer.shared.stop()
                MicPrimer.shared.start()
                killAndDispose()
                start(smKey: key)
                return
            }
        }
        // kill(pid, 0) == 0 → process still alive; non-zero (ESRCH) → it died, restart it.
        if enginePid <= 0 || kill(enginePid, 0) != 0 {
            // Backing off after quick exits: the monitor (every 3 s) and the exit watcher both land here.
            guard Date() >= restartNotBefore else { return }
            // The engine died: restart it WITH the computer's sound. This used to latch sysAudioCrashed on any exit, so an
            // engine that exited once (AirPods connecting mid-interview, the new microphone not open yet) came back in mic
            // mode for the rest of the session: the interviewer was never heard, or heard as the candidate and ignored
            // (review 2026-12-02). A tap that really cannot start latches it where it fails (launch).
            let key = UserSession.shared.speechmaticsKey
            guard !key.isEmpty else {
                statusText = "NO MIC"
                monitorTimer?.invalidate()
                return
            }
            start(smKey: key)
            // The launch happens a moment later, off this call (see launchEngine); a launch that
            // cannot happen at all is counted there.
        }
    }

    /// A launch that could not happen at all (binary missing from the bundle, spawn failure) is a
    /// permanent condition that retrying every 3 s will never fix. Give it a few chances (transient
    /// failures do happen), then stop the loop and leave an honest status instead of spamming the log
    /// forever while the UI pretends everything is fine.
    private func noteLaunchFailure() {
        consecutiveSpawnFailures += 1
        if consecutiveSpawnFailures >= 5 {
            monitorTimer?.invalidate(); monitorTimer = nil
            statusText = "ENGINE ERR"
            dlog("checkEngine: engine failed to launch \(consecutiveSpawnFailures) times in a row — giving up. The app bundle is likely damaged; reinstalling should fix it.", tag: "SM")
        }
    }

    // MARK: - Stop

    // NOTE: the old "6 s of silence → modal permission alert" is GONE on purpose.
    // Silence from the tap usually just means nothing is playing (the output device
    // idles, so the IO proc doesn't fire) — the log proved permission was granted and
    // audio flowed the moment something played. That modal was the "popup keeps
    // appearing even though I granted everything" bug. A REAL permission failure makes
    // AudioHardwareCreateProcessTap fail, which falls back to mic-only above.

    func stop() {
        startGeneration &+= 1       // a launch still waiting behind an ending engine must not happen
        isStarting = false
        engineCancelled = true
        stoppedByUser = true      // deliberate stop — retry loops must not resurrect it
        isReady = false
        quickExits = 0; restartNotBefore = .distantPast   // a new session does not inherit the last one's backoff
        sysAudioCrashed = false   // reset for next session — will try sys audio again
        if #available(macOS 14.2, *) { SystemAudioTapper.shared.stop() }   // stop the in-app tap
        monitorTimer?.invalidate(); monitorTimer = nil
        retryTimer?.invalidate();   retryTimer = nil
        killAndDispose()
    }

    /// Stops the engine and does not return until it has ended its speech session. For the one moment that must
    /// not leave it to a background thread: the app is exiting, and a process that exits first leaves the engine
    /// holding a session slot on a shared account.
    func stopAndWait() {
        stop()
        endQueue.sync { }
    }

    /// Lets go of the running engine at once and ends it in the background. Nothing here waits: the graceful
    /// shutdown (up to 1.5 s) used to run on the main thread and froze the window on every restart.
    private func killAndDispose() {
        // Clear the pipe readers BEFORE terminating so a dangling handler can't keep firing.
        outHandle?.readabilityHandler = nil
        errHandle?.readabilityHandler = nil
        outHandle = nil
        errHandle = nil
        exitSource?.cancel(); exitSource = nil
        let pid = enginePid
        enginePid = 0
        isRunning = false
        guard pid > 0 else { return }
        let flag = shutdownFlagPath
        endQueue.async {
            // Ask it to close the Speechmatics socket FIRST. A killed engine never closes its
            // websocket, so the server keeps that session slot reserved until it times out and
            // with one shared account those ghosts are charged against every customer on both
            // platforms, not just this machine. Windows found the same thing and fixed it the same
            // way (RELAY.md, 2349f80).
            try? "1".write(to: flag, atomically: true, encoding: .utf8)
            let deadline = Date().addingTimeInterval(1.5)
            while Date() < deadline, kill(pid, 0) == 0 { usleep(50_000) }
            try? FileManager.default.removeItem(at: flag)
            kill(pid, SIGTERM)
            // Reap off this queue. WNOHANG loop with a SIGKILL fallback after 2s so a hung engine
            // never blocks a thread indefinitely.
            DispatchQueue.global(qos: .utility).async {
                var st: Int32 = 0
                for _ in 0..<20 {
                    if waitpid(pid, &st, WNOHANG) != 0 { return }
                    Thread.sleep(forTimeInterval: 0.1)
                }
                kill(pid, SIGKILL)
                waitpid(pid, &st, 0)
            }
        }
    }

    private func nukePreviousProcesses() {
        DispatchQueue.global(qos: .utility).async {
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/bin/ps")
            task.arguments = ["ax", "-o", "pid,ppid,command"]
            let pipe = Pipe()
            task.standardOutput = pipe
            try? task.run()
            task.waitUntilExit()
            let output = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            for line in output.components(separatedBy: "\n") {
                guard line.contains("speechmatics_engine") || line.contains("SystemAudioCapture") else { continue }
                let parts = line.trimmingCharacters(in: .whitespaces)
                    .split(separator: " ", omittingEmptySubsequences: true).map(String.init)
                guard parts.count >= 2, let pid = Int32(parts[0]), let ppid = Int32(parts[1]) else { continue }
                // Kill ONLY true orphans (ppid == 1, reparented to launchd after a crash) —
                // never our live engine tree.
                guard ppid == 1 else { continue }
                kill(pid, SIGTERM)
            }
        }
    }

    // MARK: - Flags

    /// Let the system-audio tap be tried again.
    ///
    /// A tap failure latches sysAudioCrashed for the rest of the session so a denied
    /// permission cannot loop a dialog every 3 seconds. But it also made the retry control
    /// useless: the user grants Screen Recording, clicks retry, and the tap is skipped
    /// anyway. An EXPLICIT retry is exactly the signal that the cause may be fixed.
    func allowSystemAudioRetry() { sysAudioCrashed = false }

    func writePauseFlag()  { try? "1".write(to: pauseFlagPath,  atomically: true, encoding: .utf8) }
    func deletePauseFlag() { try? FileManager.default.removeItem(at: pauseFlagPath) }
    func writeResetFlag()  { try? "1".write(to: resetFlagPath,  atomically: true, encoding: .utf8) }
    func clearLatestTxt()  { try? "".write(to:  latestTxtPath,  atomically: true, encoding: .utf8) }
    /// Remove it entirely, rather than blanking it. On quit there is nothing to keep.
    func deleteLatestTxt() { try? FileManager.default.removeItem(at: latestTxtPath) }

    func readLatestTxt() -> String {
        (try? String(contentsOf: latestTxtPath, encoding: .utf8)) ?? ""
    }

    // MARK: - Retry

    /// Looks every 2 seconds; the key request itself still waits out the server's back-off (UserSession.speechRetryAfter:
    /// 2, 4, 8, 15, then 30 s, or what a 429/402 asked for). It used to look once a minute, so a key that failed at launch
    /// left the app deaf for up to a minute after the server was back (owner, 2026-10-20: "it has to be ready anytime").
    func startRetryTimer(interval: TimeInterval = 2.0) {
        retryTimer?.invalidate()
        retryTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                // BUG-7/21 FIX: if the engine is already running (restarted by other path)
                // or the user explicitly stopped it, cancel the timer and do nothing.
                // Checks stoppedByUser — NOT engineCancelled — because handleAuthError()
                // sets engineCancelled too, and checking that here made this timer cancel
                // itself on its first tick after every auth error, killing auto-recovery.
                guard !self.isRunning, !self.stoppedByUser else {
                    self.retryTimer?.invalidate()
                    self.retryTimer = nil
                    return
                }
                guard Date() >= UserSession.shared.speechRetryAfter else { return }
                let ok = await UserSession.shared.fetchSpeechmaticsKeyAsync()
                if ok {
                    self.retryTimer?.invalidate()
                    self.retryTimer = nil
                    self.start(smKey: UserSession.shared.speechmaticsKey)
                }
            }
        }
    }
}
