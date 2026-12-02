import Foundation

@MainActor
class DebugLog {
    static let shared = DebugLog()
    private init() {}

    private(set) var entries: [String] = []
    private let maxEntries = 500

    /// Hard ceiling on the file, enforced WHILE the app runs.
    ///
    /// The cap used to be checked only when the handle was first opened, so a single long
    /// interview could grow the file without limit — the one session most worth capping.
    ///
    /// Ten megabytes, and when it is reached the file is set aside as the "previous" log and a fresh one
    /// starts, so the lines from just before are never the ones lost (Windows 1.0.30, item 6: no size cap
    /// there once let one session reach 1.6 GB). At most twice this on disk.
    private static let maxFileBytes = 10_000_000
    private var bytesWritten = 0

    nonisolated static let previousLogFileURL: URL = logFileURL.deletingLastPathComponent()
        .appendingPathComponent("InterviewCopilot-debug.previous.log")

    /// Sets the full log aside as the previous one. Called on the I/O queue, or before it exists.
    nonisolated private static func setAsidePreviousLog() {
        let fm = FileManager.default
        try? fm.removeItem(at: previousLogFileURL)
        try? fm.moveItem(at: logFileURL, to: previousLogFileURL)
    }

    /// In release, quoted spans are replaced by their length.
    ///
    /// Everything the app logs about speech puts the words inside single quotes, so this
    /// removes verbatim interview content at every call site at once while keeping the
    /// decision around it — which is the part that is actually useful when supporting a
    /// user. A support log should say a turn was rejected as unfinished, not what was said.
    #if DEBUG
    private static let redactContent = false
    #else
    private static let redactContent = true
    #endif

    static func redact(_ message: String) -> String {
        guard redactContent, message.contains("'") else { return message }
        var out = "", inQuote = false, count = 0
        for ch in message {
            if ch == "'" {
                if inQuote { out += "⟨\(count) chars⟩'"; inQuote = false; count = 0 }
                else { out += "'"; inQuote = true }
            } else if inQuote { count += 1 } else { out.append(ch) }
        }
        if inQuote { out += "⟨\(count) chars⟩" }   // unterminated quote
        return out
    }

    // Serial queue for disk I/O — keeps file writes off the main actor so token
    // streaming (which calls dlog() on every chunk) never blocks the UI.
    private let ioQueue = DispatchQueue(label: "com.interviewcopilot.debuglog.io", qos: .utility)

    // Created ONCE — DateFormatter is very expensive to allocate, and log() is hot.
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    // Persistent log file at ~/Library/Logs/InterviewCopilot-debug.log so problems
    // (hotkey registration, mic/engine, permissions) can be diagnosed after the fact
    // without Xcode — the single most useful thing for supporting real users.
    nonisolated static let logFileURL: URL = {
        #if DEBUG
        // Developer builds only: a test run can keep its own log, so several test apps running at once
        // (one per worktree) do not interleave their lines in one file.
        if let path = ProcessInfo.processInfo.environment["REPLYSIS_LOG_FILE"], !path.isEmpty {
            return URL(fileURLWithPath: path)
        }
        #endif
        let logs = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first!
            .appendingPathComponent("Logs")
        try? FileManager.default.createDirectory(at: logs, withIntermediateDirectories: true)
        return logs.appendingPathComponent("InterviewCopilot-debug.log")
    }()

    private lazy var fileHandle: FileHandle? = {
        let url = Self.logFileURL
        // BUG FIX: this used to truncate the file to empty on EVERY launch. That's fine
        // for the normal single-instance case, but when two processes are alive at once
        // (exactly the scenario this log is most needed to diagnose — e.g. a relaunch
        // whose old instance failed to quit), the SECOND process's launch wiped out the
        // FIRST process's already-written lines the instant it opened the file, making
        // the bug that caused two processes invisible in the very log meant to catch it.
        // Now: append with a clear per-launch marker, only truncating if the file has
        // grown large (stale logs from many past sessions), not on every single launch.
        let existingSize = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? nil
        if let size = existingSize, size > Self.maxFileBytes {
            Self.setAsidePreviousLog()   // only when it's gotten big, and the lines before it are kept
            FileManager.default.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600])
        } else if !FileManager.default.fileExists(atPath: url.path) {
            // 0600 AT CREATION. The default umask left this world-readable, and the file
            // carries what was said in an interview — the session transcripts beside it are
            // already 0600, so this was the one place the same content was not protected.
            FileManager.default.createFile(atPath: url.path, contents: nil,
                                           attributes: [.posixPermissions: 0o600])
        }
        // Tighten any file left behind by an older build, which created it world-readable.
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        bytesWritten = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int).flatMap { $0 } ?? 0
        let handle = try? FileHandle(forWritingTo: url)
        handle?.seekToEndOfFile()
        let marker = "\n──── NEW LAUNCH pid=\(ProcessInfo.processInfo.processIdentifier) ────\n"
        handle?.write(marker.data(using: .utf8) ?? Data())
        return handle
    }()

    func log(_ message: String, tag: String = "INFO") {
        let ts = Self.formatter.string(from: Date())
        let line = "[\(ts)] [\(tag)] \(Self.redact(message))"
        entries.append(line)
        if entries.count > maxEntries { entries.removeFirst(entries.count - maxEntries) }
        // print() also copies every line into unified logging, where it is readable by
        // other tooling and captured in a sysdiagnose. The file is the supported channel.
        #if DEBUG
        print(line)
        #endif
        // Write to disk off the main actor — file I/O during token streaming was
        // blocking the UI thread and causing janky answer rendering.
        guard let data = (line + "\n").data(using: .utf8), let handle = fileHandle else { return }
        bytesWritten += data.count
        let mustRotate = bytesWritten > Self.maxFileBytes
        if mustRotate { bytesWritten = data.count }
        ioQueue.async {
            if mustRotate {
                // Keep what was there as the previous log, then carry on in the same open handle from the top.
                let fm = FileManager.default
                try? fm.removeItem(at: Self.previousLogFileURL)
                try? fm.copyItem(at: Self.logFileURL, to: Self.previousLogFileURL)
                try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Self.previousLogFileURL.path)
                try? handle.truncate(atOffset: 0)
                try? handle.seek(toOffset: 0)
            }
            handle.write(data)
        }
    }

    func clear() { entries.removeAll() }

    /// Wipe the log entirely. Signing out should not leave the previous account's interview
    /// content on the machine for the next person who signs in.
    func purge() {
        entries.removeAll()
        bytesWritten = 0
        let handle = fileHandle
        ioQueue.async {
            try? handle?.truncate(atOffset: 0)
            try? handle?.seek(toOffset: 0)
        }
        try? FileManager.default.setAttributes([.posixPermissions: 0o600],
                                               ofItemAtPath: Self.logFileURL.path)
        // The previous log is the same interview content, so signing out takes it too.
        try? FileManager.default.removeItem(at: Self.previousLogFileURL)
    }

    var text: String { entries.joined(separator: "\n") }
}

// Convenience global — skips Task allocation when already on the main actor
// (the common case for UI-level callers). Falls back to Task for background callers.
func dlog(_ msg: String, tag: String = "INFO") {
    if Thread.isMainThread {
        MainActor.assumeIsolated { DebugLog.shared.log(msg, tag: tag) }
    } else {
        Task { @MainActor in DebugLog.shared.log(msg, tag: tag) }
    }
}


#if DEBUG
/// Developer builds only: says when the main thread stayed busy for more than 30 ms in one turn of
/// its run loop, and how many such turns there were, so "the window stalls" becomes a number.
enum StallMonitor {
    nonisolated(unsafe) private static var turnStart = CFAbsoluteTimeGetCurrent()
    nonisolated(unsafe) static var turns = 0
    nonisolated(unsafe) static var busyMs = 0.0
    nonisolated(unsafe) static var worstMs = 0.0
    nonisolated(unsafe) static var events: [(at: Double, ms: Double)] = []
    nonisolated(unsafe) static var epoch = CFAbsoluteTimeGetCurrent()
    nonisolated(unsafe) private static var observer: CFRunLoopObserver?

    static func start() {
        guard observer == nil else { return }
        observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.afterWaiting.rawValue | CFRunLoopActivity.beforeWaiting.rawValue, true, 0) { _, activity in
            let now = CFAbsoluteTimeGetCurrent()
            if activity == .afterWaiting { turnStart = now; return }
            let ms = (now - turnStart) * 1000
            if ms >= 30 { turns += 1; busyMs += ms; worstMs = max(worstMs, ms); events.append((now - epoch, ms)) }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }
    static func reset() { turns = 0; busyMs = 0; worstMs = 0; events = []; epoch = CFAbsoluteTimeGetCurrent() }
    static var timeline: String { events.map { String(format: "%.1fs:%.0fms", $0.at, $0.ms) }.joined(separator: " ") }
    static var summary: String { "main thread stalls over 30 ms: \(turns) turns, \(Int(busyMs)) ms busy in them, worst \(Int(worstMs)) ms" }
}
#endif
