#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/InterviewCopilot/InterviewCopilot/Models"
BUILD="$(mktemp -d /private/tmp/replysis-regression.XXXXXX)"
trap 'rm -rf "$BUILD"' EXIT
xcrun swiftc -module-cache-path "$BUILD/cache" \
  "$SRC/AccountScope.swift" "$SRC/ActivityLog.swift" "$SRC/AnswerClosers.swift" "$SRC/AnswerLayout.swift" "$SRC/AppIdentity.swift" "$SRC/AppNotifications.swift" "$SRC/AudioInputRoute.swift" "$SRC/AutoTurnDetector.swift" "$SRC/CaptureTarget.swift" "$SRC/DeviceIdentity.swift" "$SRC/ClientErrorReporter.swift" "$SRC/Clipboard.swift" "$SRC/ClosingMarker.swift" "$SRC/DeveloperOverrides.swift" "$SRC/FreezeRules.swift" "$SRC/EngineRestartPolicy.swift" "$SRC/GlobalHotkey.swift" "$SRC/Gzip.swift" "$SRC/InstantReplies.swift" "$SRC/LanguageRules.swift" "$SRC/ListeningMode.swift" "$SRC/ListeningProblems.swift" "$SRC/MinutesBalance.swift" "$SRC/OAuthLoopback.swift" "$SRC/OcrLayout.swift" "$SRC/PlanFacts.swift" "$SRC/PresencePing.swift" "$SRC/PromptBuilder.swift" "$SRC/RecoveryPolicy.swift" "$SRC/ResumeParser.swift" "$SRC/ScreenOcr.swift" "$SRC/ScreeningOptions.swift" "$SRC/SessionInsights.swift" "$SRC/SignInMessages.swift" "$SRC/StealthSelfTestRules.swift" "$SRC/StoryBank.swift" "$SRC/StoryEmbedder.swift" "$SRC/TextRx.swift" "$SRC/TranscriptTyping.swift" "$SRC/UpdateNoticeRules.swift" "$SRC/UplinkGovernor.swift" "$SRC/VocabTerms.swift" \
  "$ROOT/tools/regression/main.swift" "$ROOT/tools/regression/windows_answer_extras.swift" "$ROOT/tools/regression/windows_interview_turns.swift" "$ROOT/tools/regression/windows_routing_sweep.swift" "$ROOT/tools/regression/windows_shims.swift" -o "$BUILD/regressions"
"$BUILD/regressions" "$ROOT/InterviewCopilot/InterviewCopilot/ViewModels/MainViewModel.swift"

# Customer-visible text follows the owner's copy rules: no dashes and no middle dots in anything a
# person reads (Views, and the messages the view model puts on screen). Comments and log lines are
# not customer text and are not checked.
VIEWS="$ROOT/InterviewCopilot/InterviewCopilot/Views"
VM="$ROOT/InterviewCopilot/InterviewCopilot/ViewModels/MainViewModel.swift"
BAD=$( { grep -rnE '"[^"]*(—|–|·)[^"]*"' "$VIEWS" --include='*.swift' | grep -vE '^\S+:[0-9]+:\s*//|///|dlog\(|tag:' ;
         grep -nE '(aiAnswer|aiAnswerHint|thinkingText|listeningNotice|showListeningNotice|showAlert|errorMsg)[^"]*"[^"]*(—|–|·)[^"]*"' "$VM" | grep -v 'dlog(' ; } || true)
if [ -n "$BAD" ]; then echo "COPY CHECK FAILED: dashes or middle dots in customer-visible text:"; echo "$BAD" | cut -c1-200; exit 1; fi
echo "COPY CHECK: no dashes or middle dots in customer-visible text"

# Banners are reported to admin by their KIND, never by their title (Windows MAC_CATCHUP 2026-11-07, rounds 17 and 22), and the
# information banners are not reported at all.
if grep -nE 'reportProblem\("alert\." *\+ *ClientErrorReporter\.slug\(title\)' "$VM" >/dev/null; then echo "REPORT CHECK FAILED: a banner is reported by its title"; exit 1; fi
for info in "Nothing heard yet" "Your minutes are almost over" "Invite link copied" "Sign in to invite friends"; do
  if grep -A3 "showAlert(title: \"$info\"" "$VM" | grep -q "reportAs:"; then echo "REPORT CHECK FAILED: the information banner '$info' is reported as a problem"; exit 1; fi
done
grep -q 'reportAs: ListeningProblems.reportKind(kind)' "$VM" || { echo "REPORT CHECK FAILED: speech problems are not reported by kind"; exit 1; }
grep -q 'reportProblem("no-microphone-minor"' "$VM" || { echo "REPORT CHECK FAILED: no microphone is not reported as minor"; exit 1; }
echo "REPORT CHECK: banners are reported by kind, information banners not at all"

# The sign-in page (Windows bug rounds 1 and 32): fields and icon buttons carry names for VoiceOver, a closed window reports
# nothing, and no sign-in words blame the connection.
LOGIN="$ROOT/InterviewCopilot/InterviewCopilot/Views/LoginView.swift"
for label in '"Email address"' '"Password"' '"Full name"' 'showPassword ? "Hide password" : "Show password"' '"Close"'; do
  grep -q "accessibilityLabel($label)" "$LOGIN" || { echo "SIGN IN CHECK FAILED: no accessibility label $label"; exit 1; }
done
grep -q 'onDisappear { life.closed = true }' "$LOGIN" && grep -q 'guard !life.closed else { return }' "$LOGIN" || { echo "SIGN IN CHECK FAILED: a closed sign-in window still reports"; exit 1; }
if grep -niE '"[^"]*(connection|internet|network)[^"]*"' "$LOGIN" "$ROOT/InterviewCopilot/InterviewCopilot/Models/GoogleSignIn.swift" | grep -v 'dlog(' ; then echo "SIGN IN CHECK FAILED: sign-in words blame the connection"; exit 1; fi
echo "SIGN IN CHECK: labels for VoiceOver, a closed window reports nothing, no connection words"

# One free trial per computer (Windows 2026-12-07): every signed-in call to our server names the computer (X-Device-Id within
# five lines of its Authorization header), and the computer's id never goes to Google (PresenceTracker talks to Firestore).
MODELS="$ROOT/InterviewCopilot/InterviewCopilot/Models"
MISSING=$(for f in "$MODELS"/*.swift; do
  [ "$(basename "$f")" = "PresenceTracker.swift" ] && continue
  awk -v F="$(basename "$f")" '/forHTTPHeaderField: "Authorization"/ { pend=NR } pend && /X-Device-Id/ { pend=0 } pend && NR-pend>=5 { print F":"pend; pend=0 } END { if (pend) print F":"pend }' "$f"
done)
if [ -n "$MISSING" ]; then echo "DEVICE CHECK FAILED: a signed-in call without X-Device-Id: $MISSING"; exit 1; fi
if grep -q "X-Device-Id\|DeviceIdentity" "$MODELS/PresenceTracker.swift"; then echo "DEVICE CHECK FAILED: the device id goes to Firestore"; exit 1; fi
echo "DEVICE CHECK: every signed-in call to our server sends X-Device-Id, none to Firestore"

# Settings Save starts from the stored settings, never a blank object (Windows bug round 6).
grep -q 'obj.merge(current) { _, new in new }' "$VM" || { echo "SETTINGS CHECK FAILED: Save does not start from the stored settings"; exit 1; }
echo "SETTINGS CHECK: Save keeps what it does not write"

# Local security (Windows bug round 18): the FIFO carrying the computer's sound to the engine is the user's only, and so is the
# folder holding it and the transcript.
grep -q 'mkfifo(path, 0o600)' "$SRC/SystemAudioTapper.swift" || { echo "SECURITY CHECK FAILED: the audio FIFO is not 0600"; exit 1; }
grep -q 'posixPermissions: 0o700], ofItemAtPath: dir.path' "$SRC/SpeechmaticsEngine.swift" || { echo "SECURITY CHECK FAILED: the engine folder is not the user's only"; exit 1; }
if grep -nE '"/tmp/|NSTemporaryDirectory\(\)' "$SRC/SpeechmaticsEngine.swift" "$SRC/SystemAudioTapper.swift"; then echo "SECURITY CHECK FAILED: engine audio or words pass through /tmp"; exit 1; fi
echo "SECURITY CHECK: audio FIFO 0600 in a folder that is the user's only"
# A refresh or a speech key answered after a sign-out or another sign-in is dropped, not written back (security audit 2026-12-01).
[ "$(grep -c 'RecoveryPolicy.answerStillApplies(askedAs: rt, now: self.refreshToken)' "$SRC/UserSession.swift")" -ge 2 ] \
  && grep -q 'RecoveryPolicy.answerStillApplies(askedAs: askedAs, now: keyAskedAs)' "$SRC/UserSession.swift" \
  || { echo "SECURITY CHECK FAILED: a sign-in refresh or speech key answered after sign-out is still taken in"; exit 1; }
echo "SECURITY CHECK: a late refresh or speech key never brings back a signed-out sign-in"

# A crash on the last run is said to admin once on the next launch (Windows bug round 39).
grep -q 'SentrySDK.lastRunStatus == .didCrash' "$SRC/CrashReporter.swift" && grep -q '"previous-run-crashed"' "$SRC/CrashReporter.swift" || { echo "CRASH CHECK FAILED: the next launch does not report a crash"; exit 1; }
echo "CRASH CHECK: previous-run-crashed is reported on the next launch"

# A custom date format that is written or sent uses en_US_POSIX (Windows round 16: a Thai Windows sent the year 2569).
# Display-only formats (Sessions list, debug log time) follow the person's own settings and are not checked.
for f in "$VM" "$SRC/NetworkClient.swift"; do
  if grep -n 'dateFormat = "' "$f" | while IFS=: read -r n _; do sed -n "$((n-4)),$((n))p" "$f" | grep -q 'en_US_POSIX' || echo "$f:$n"; done | grep .; then
    echo "DATE CHECK FAILED: a custom date format without en_US_POSIX"; exit 1; fi
done
echo "DATE CHECK: custom date formats use en_US_POSIX"

# One listening mode exactly as Windows (CHANNEL 2026-11-13): mic and computer sound always together, no switch, no Interview or
# Practice anywhere, the menu is Auto, Manual, Full window, Compact (no Pin on top), and the tap follows the default output.
VIEWS="$ROOT/InterviewCopilot/InterviewCopilot/Views"
if grep -rnE '"Pin on top"|togglePin|setMicCaptureEnabled|get: { vm.micCaptureEnabled }' "$VIEWS" "$VM"; then echo "ONE MODE CHECK FAILED: Pin on top or the microphone switch is still there"; exit 1; fi
if grep -n 'savedSettings\["micCaptureEnabled"\]' "$SRC/SpeechmaticsEngine.swift"; then echo "ONE MODE CHECK FAILED: the engine still reads a microphone switch"; exit 1; fi
if grep -rniE '"[^"]*(interview mode|practice mode|audio source|system audio only|my voice|use my microphone|switched off in settings|which audio)[^"]*"' "$VIEWS" "$VM" "$SRC/ListeningProblems.swift" | grep -v 'dlog('; then echo "ONE MODE CHECK FAILED: a mode name is still shown"; exit 1; fi
for t in '"Auto", subtitle: "Answers by itself"' '"Manual", subtitle: "Press Space to answer"' '"Full window", subtitle:' '"Compact", subtitle:'; do
  grep -qF "$t" "$VIEWS/ModePill.swift" || { echo "ONE MODE CHECK FAILED: menu row missing: $t"; exit 1; }
done
grep -q 'kAudioHardwarePropertyDefaultOutputDevice' "$SRC/SystemAudioTapper.swift" && grep -q 'AudioObjectAddPropertyListenerBlock' "$SRC/SystemAudioTapper.swift" || { echo "ONE MODE CHECK FAILED: the tap does not follow the default output"; exit 1; }
grep -q 'fatalNoMicrophone: false' "$VM" || { echo "ONE MODE CHECK FAILED: no microphone can still block listening"; exit 1; }
echo "ONE MODE CHECK: mic and computer sound always, Windows menu, no Pin on top, follows headphones and AirPods"

# The app is named Replysis AI everywhere macOS shows a name (owner, 2026-11-13): Xcode overwrites CFBundleName, so the release
# build sets it before signing.
grep -q 'Set :CFBundleName Replysis AI' "$ROOT/.github/workflows/build-mac-dmg.yml" || { echo "NAME CHECK FAILED: the release build does not name the app Replysis AI"; exit 1; }
echo "NAME CHECK: the release build names the app Replysis AI before signing"

# The tap never gives up on a new output device while it runs, and a start finds a lost device and rebuilds it (Mac bug round 3).
grep -q 'n < 5 ? 1.0 : 5.0' "$SRC/SystemAudioTapper.swift" && grep -q 'had no device; rebuilt on start' "$SRC/SystemAudioTapper.swift" && ! grep -q 'after 5 tries", tag' "$SRC/SystemAudioTapper.swift" \
  || { echo "TAP CHECK FAILED: the tap can stop following the output device for good"; exit 1; }
echo "TAP CHECK: keeps trying a new output device, and a start rebuilds a lost one"

# The early "candidate has started talking" answer never answers the candidate while an interviewer is present (Mac bug round 11).
grep -q '!(interviewerPresent && secondsSinceComputerSound > 3),' "$VM" || { echo "EARLY ANSWER CHECK FAILED: the early answer can answer the candidate"; exit 1; }
echo "EARLY ANSWER CHECK: never answers the candidate while an interviewer is present"

# Speed (owner 2026-11-14 "make it more faster"): a FINAL with words is treated like the early signal, and a plainly finished
# question skips the 150 ms drain before it is sent.
grep -q 'engine.onFinalWords = { \[weak self\] in self?.handleSpeechFinal() }' "$VM" && grep -q 'self?.onFinalWords?()' "$SRC/SpeechmaticsEngine.swift" \
  && grep -q '!AutoTurnDetector.isPlainlyFinished(me.remainingSpeech(me.engine.readLatestTxt()))' "$VM" \
  || { echo "SPEED CHECK FAILED: a finished question waits for the late signal or the drain"; exit 1; }
echo "SPEED CHECK: a finished question is answered on its FINAL, with no drain"

# The activity diary (CHANNEL 2026-11-14) carries no text: every ActivityLog.record( call site is scanned, with its string literals
# taken out, for the variables that hold what was said, answered, read or typed. Sending stays off for real users.
APPSRC="$ROOT/InterviewCopilot/InterviewCopilot"
CALLS=$(grep -rn 'ActivityLog\.record(' "$APPSRC" --include='*.swift' | grep -v '^\S*ActivityLog\(Send\)\?\.swift:')
[ "$(echo "$CALLS" | grep -c .)" -ge 25 ] || { echo "DIARY CHECK FAILED: fewer than 25 diary call sites ($(echo "$CALLS" | grep -c .))"; exit 1; }
BADCALLS=$(echo "$CALLS" | sed -E 's/"([^"\\]|\\.)*"//g' | grep -E '\b(transcript|transcriptForDisplay|aiAnswer|aiAnswerHint|answer|resumeText|resumeFacts|jobContext|jobDescription|liveHints|question|lastQuestionShown|q|accumulated|final|screenWords|screenText|email|name|title|body|message|err|error|text|label|header|cleanEmail|password|fullName)\b' || true)
if [ -n "$BADCALLS" ]; then echo "DIARY CHECK FAILED: a diary event may carry text:"; echo "$BADCALLS" | cut -c1-220; exit 1; fi
grep -q 'nonisolated(unsafe) static var sendingEnabled = true' "$SRC/ActivityLog.swift" || { echo "DIARY CHECK FAILED: sending is not on"; exit 1; }
grep -q 'posixPermissions: 0o600' "$SRC/ActivityLogSend.swift" || { echo "DIARY CHECK FAILED: the diary file is not 0600"; exit 1; }
echo "DIARY CHECK: $(echo "$CALLS" | grep -c .) call sites, none carries text; sending on (owner approved); the queue file is 0600"

# Speech model as Windows (owner 2026-11-14): Flux, and English stays on Deepgram.
grep -q 'env\["REPLYSIS_DEEPGRAM_MODEL"\] = "flux"' "$SRC/SpeechmaticsEngine.swift" && grep -q 'env\["REPLYSIS_DEEPGRAM_ONLY"\] = "1"' "$SRC/SpeechmaticsEngine.swift" || { echo "FLUX CHECK FAILED: the Mac does not ask for Flux like Windows"; exit 1; }
echo "FLUX CHECK: Deepgram Flux, as Windows"

# The compact bar window is handed the view model (ModePill reads it from the environment; without it Compact crashed the app).
grep -q 'AnswerOverlayView(vm: vm).environment(vm)' "$ROOT/InterviewCopilot/InterviewCopilot/Views/CameraOverlayView.swift" || { echo "COMPACT CHECK FAILED: the compact bar window has no view model in its environment"; exit 1; }
echo "COMPACT CHECK: the compact bar gets the view model"

# No test may ever use the owner's real data folder (2026-12-02: a test signed in as a fake account in the real folder and the
# app cleared the owner's resume and interviews). Scripts must not name it, and the app sends every test run elsewhere.
if grep -lE 'Application\\? Support|Application%20Support' "$ROOT"/tests/scenarios/* "$ROOT"/tools/*.sh "$ROOT"/tools/*.py 2>/dev/null | grep -v run-regressions.sh | grep -q .; then
  echo "DATA CHECK FAILED: a test script names the real Application Support folder:"; grep -lE 'Application\\? Support|Application%20Support' "$ROOT"/tests/scenarios/* "$ROOT"/tools/*.sh "$ROOT"/tools/*.py | grep -v run-regressions.sh; exit 1; fi
echo "DATA CHECK: no test script names the real data folder; every Debug test run gets its own"
# Labels in normal case, not capitals (owner, 2026-12-01; Windows 2d5fe7b). The status beside the mic (READY, LISTENING ...) is in the
# locked top bar and stays; MORE TO SAY stays as Windows keeps it.
CAPS=$(grep -rnE 'Text\("[A-Z][A-Z ,]{3,}"\)|settingsSection\("[A-Z][A-Z ]{3,}"\)|heading\("[A-Z][A-Z ]{3,}"\)|setupFieldLabel\("[A-Z][A-Z ]{3,}"\)|setupChoiceGroup\("[A-Z][A-Z ]{3,}"\)|\.uppercased\(\)\)' "$VIEWS" \
  | grep -vE '"MORE TO SAY"|"YOUR INTERVIEW, IN FOCUS"|"STAR"|codeTitles.contains' || true)
if [ -n "$CAPS" ]; then echo "LABEL CHECK FAILED: a label in capitals:"; echo "$CAPS" | cut -c1-200; exit 1; fi
echo "LABEL CHECK: labels in normal case"

# Call checks are never answered in Auto, and holds, acknowledgements and call checks get an instant reply with no request
# (Windows 2026-11-29 and round 24); the engine's dropped unclear speech reaches the diary (2026-11-29).
[ "$(grep -c 'InstantReplies.isWholeCallCheck' "$VM")" -ge 3 ] && grep -q '"turn_ignored", \["why": "callcheck"\]' "$VM" || { echo "CALL CHECK FAILED: Auto can answer a call check"; exit 1; }
grep -q 'if let reply = InstantReplies.holdResponse(q) { finishAI(question: q, answer: reply, remember: false); return }' "$VM" || { echo "CALL CHECK FAILED: a hold is sent to the model"; exit 1; }
grep -q 'InstantReplies.greetingResponse(said: q), remember: false' "$VM" && grep -q 'InstantReplies.smallTalkResponse(said: q), remember: false' "$VM" || { echo "CALL CHECK FAILED: one canned line answers every pleasantry"; exit 1; }
grep -q '">>> TURN DROPPED"' "$SRC/SpeechmaticsEngine.swift" && grep -q '"turn_ignored", \["why": "unclear"\]' "$SRC/SpeechmaticsEngine.swift" || { echo "CALL CHECK FAILED: dropped unclear speech is not in the diary"; exit 1; }
grep -q 'ClientErrorReporter.resetHeardCounts()' "$SRC/SpeechmaticsEngine.swift" && grep -q 'detailTail(engineTail, heard)' "$SRC/ClientErrorReporterSend.swift" || { echo "REPORT CHECK FAILED: problem reports do not say what was heard"; exit 1; }
grep -q 'AnswerLayout.listBullets(prose)' "$VM" || { echo "BULLET CHECK FAILED: spoken list lines can show dashes"; exit 1; }
echo "CALL CHECK: call checks never answered, holds and pleasantries answered at once, unclear speech and heard counts reported"
grep -q "let namesTheScreen = PromptBuilder.refersToScreen(q) \&\& !answeredHere" "$VM" || { echo "CALL CHECK FAILED: a call check or hold can read the screen"; exit 1; }
# Hold-and-go (Windows MAC_CATCHUP 2026-11-29): asked early only after the warm-up ping says the server holds, never for guests,
# the early request carries X-Answer-Hold, the answer says go at /ask/go, and the diary says whether the early request was used.
NC="$SRC/NetworkClient.swift"
grep -q 'value(forHTTPHeaderField: "X-Answer-Hold") != nil' "$NC" && grep -q 'forHTTPHeaderField: "X-Answer-Hold")' "$NC" && grep -q '/api/v1/interview/ask/go' "$NC" \
  && grep -q 'guard net.serverHoldsAnswers, session.isLoggedIn, !session.isGuestSession' "$VM" \
  && grep -q '"early": usedEarly' "$VM" && grep -q 'options: \[.sortedKeys\]' "$NC" \
  || { echo "HOLD CHECK FAILED: early asks are not gated on the server's X-Answer-Hold, or go or the diary prop is missing"; exit 1; }
echo "HOLD CHECK: asks early only for a server that holds, signed in only; go at /ask/go; answer_shown early=true/false"

# The interviewer is heard whichever output the meeting plays on (Windows overnight round 4, 2026-11-29, where loopback heard only the
# default output). The Mac's tap is a global process tap: every app's sound, whatever device it plays to; the default output is only the
# aggregate's clock. It must never be narrowed to one device (tapDesc.deviceUID) or to some processes.
grep -q 'CATapDescription(monoGlobalTapButExcludeProcesses: \[\])' "$SRC/SystemAudioTapper.swift" && ! grep -qE 'deviceUID *=|MixdownOfProcesses|andDeviceUID' "$SRC/SystemAudioTapper.swift" \
  || { echo "MEETING AUDIO CHECK FAILED: the tap no longer hears every app on every output"; exit 1; }
echo "MEETING AUDIO CHECK: a global tap hears every app on every output device"

# Looking at an older answer never drops an answer coming in, spoken or screen (92ec3e5 and spoken_history.sh): every answer
# stream checks answerStreamEpoch, which browsing does not move.
VM="$ROOT/InterviewCopilot/InterviewCopilot/ViewModels/MainViewModel.swift"
if grep -nE 'self\.answerEpoch == epoch' "$VM" >/dev/null; then echo "HISTORY CHECK FAILED: an answer stream still checks answerEpoch, so browsing drops it"; exit 1; fi
echo "HISTORY CHECK: browsing older answers never drops one coming in"

# A dead engine is restarted WITH the computer's sound; only a tap that will not start falls back to the microphone for the
# session (review 2026-12-02: any exit latched sysAudioCrashed and the interviewer went unheard). And the tap's read handle is closed.
SE="$ROOT/InterviewCopilot/InterviewCopilot/Models/SpeechmaticsEngine.swift"
[ "$(grep -cE 'sysAudioCrashed = true' "$SE")" = "1" ] && grep -B4 -E '^ *sysAudioCrashed = true' "$SE" | grep -q 'else {' \
  || { echo "TAP LATCH CHECK FAILED: something other than a failed tap start turns the computer's sound off"; exit 1; }
grep -q 'close(probe)   //' "$ROOT/InterviewCopilot/InterviewCopilot/Models/SystemAudioTapper.swift" || { echo "TAP LATCH CHECK FAILED: the probe handle leaks"; exit 1; }
echo "TAP LATCH CHECK: a dead engine keeps the computer's sound; the probe handle is closed"

# The candidate's own words are never merged into the question as a continuation while an interviewer is present (review 2026-12-02).
grep -B1 -A3 'startedWithinWindow || speechBeganWhileLoading || saidBeforeAnswer,' "$VM" | grep -q '!AutoTurnDetector.ignoreCandidateTurn' \
  || { echo "CONTINUATION CHECK FAILED: the candidate's words can be merged into the question"; exit 1; }
echo "CONTINUATION CHECK: the candidate's words are never merged into the question"

# Signing out forgets the speech key refusal, so it never blocks the next account (review 2026-12-02).
grep -A12 'func clear() {' "$SRC/UserSession.swift" | grep -q 'forgetRefusal()' || { echo "SIGN OUT CHECK FAILED: one account's speech refusal blocks the next"; exit 1; }
echo "SIGN OUT CHECK: a refusal never outlives the account it was for"
grep -B4 'engine.stop(); session.clear(); setLoggedOutUI()' "$VM" | grep -q 'flushListeningMeterOnExit(synchronously: true)' || { echo "SIGN OUT CHECK FAILED: listening minutes are dropped at sign out"; exit 1; }
echo "SIGN OUT CHECK: listening minutes are reported before the sign-in is cleared"
grep -A3 'if self.permissionRelaunchPending, self.appStep != .interview' "$VM" | grep -q 'MainViewModel.relaunchApp()' || { echo "RELAUNCH CHECK FAILED: a permission grant can relaunch the app mid-interview"; exit 1; }
echo "RELAUNCH CHECK: a permission grant relaunches only outside an interview"
grep -q 'if via != "phone" {' "$VM" && grep -q 'setListeningMode(.auto, via: "phone")' "$VM" || { echo "PHONE CHECK FAILED: hiding for phone only cancels the answer being written"; exit 1; }
echo "PHONE CHECK: hiding for phone only keeps the answer being written"
grep -q 'min(now.timeIntervalSince(start), maxInterval)' "$VM" && grep -A3 'func reconnectAfterWake() {' "$VM" | grep -q 'listeningSince = Date()' \
  || { echo "METER CHECK FAILED: a sleeping Mac can be billed as listening"; exit 1; }
echo "METER CHECK: sleep is never billed as listening"
grep -A8 'let micWasGranted = self.permMicrophone' "$VM" | grep -q 'restartEngineForSettingChange()' || { echo "PERM CHECK FAILED: a microphone allowed later is never used"; exit 1; }
grep -A8 'Signed out in the middle of an interview' "$VM" | grep -q 'appStep = .setup' || { echo "SIGN OUT CHECK FAILED: the next person can land inside a running interview"; exit 1; }
grep -A3 'finished and opened in Past sessions' "$VM" | grep -q 'setPhoneOnlyHidden(false' || { echo "PHONE CHECK FAILED: phone only leaves the windows hidden after Finish"; exit 1; }
echo "FLOW CHECK: a late microphone is used, sign out returns to Setup, Finish shows the windows again"
