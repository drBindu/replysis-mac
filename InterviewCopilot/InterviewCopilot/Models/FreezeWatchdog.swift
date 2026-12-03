import Foundation

// ══════════════════════════════════════════════════════════════════════════
// FreezeWatchdog: tells admin when the window stopped answering (Windows MAC_CATCHUP 2026-11-07 rounds 40 and 41, and round 55).
//
// A background thread sends the main queue an empty block every 2 s. If one is not run for 10 s the app is frozen: that is written to
// the log once and freeze.flag is written to the data folder. When the main thread answers again the freeze is reported by how long
// it lasted (ui-freeze-10s-minor, ui-freeze-30s, ui-freeze-60s) and the flag removed. A flag still there at the next launch means
// the app never came back (force quit, killed): that launch reports previous-run-froze once.
//
// A Mac that sleeps with Replysis open stops this thread too. A long gap between its own ticks is sleep, not a freeze: the wait in
// progress starts again from the wake, and a freeze already noticed is dropped with its flag (on Windows a sleeping laptop was
// reported as a 60 s freeze on waking). Quitting stops the watchdog and removes the flag first, so a slow quit is never reported.
// ══════════════════════════════════════════════════════════════════════════

final class FreezeWatchdog: @unchecked Sendable {
    static let shared = FreezeWatchdog()

    private let lock = NSLock()
    private var running = false
    private var flagURL: URL?
    private var sentAt: Date?        // the ping waiting for the main thread, nil when none is out
    private var pingId = 0
    private var noticed = false      // this ping has been waiting more than 10 s

    /// At launch: report a freeze the previous run never came back from, then start watching.
    func start(dataFolder: URL) {
        let url = dataFolder.appendingPathComponent(FreezeRules.flagName)
        if FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.removeItem(at: url)
            dlog("FREEZE: the previous run froze and never came back; reported once", tag: "FREEZE")
            ClientErrorReporter.reportProblem(kind: "previous-run-froze", message: "The previous run of the app stopped answering and was closed")
        }
        lock.withLock {
            guard !running else { return }
            running = true; flagURL = url
            let thread = Thread { [weak self] in self?.loop() }
            thread.name = "com.replysis.freeze-watchdog"
            thread.qualityOfService = .utility
            thread.start()
        }
    }

    /// At quit, before anything slow: no more watching, and no flag left for the next launch.
    func stop() {
        let url: URL? = lock.withLock { running = false; noticed = false; sentAt = nil; return flagURL }
        if let url { try? FileManager.default.removeItem(at: url) }
    }

    private func loop() {
        var lastTick = Date()
        while lock.withLock({ running }) {
            Thread.sleep(forTimeInterval: FreezeRules.pingEvery)
            let now = Date()
            let slept = FreezeRules.sleptBetweenTicks(previous: lastTick, now: now)
            lastTick = now
            tick(now: now, slept: slept)
        }
    }

    private func tick(now: Date, slept: Bool) {
        enum Step { case none, ping(Int), frozen(URL?), sleptOff(URL?) }
        let step: Step = lock.withLock {
            guard running else { return .none }
            if slept, sentAt != nil {
                // The wait in progress includes the sleep: it counts from the wake. A freeze noticed before the sleep is dropped.
                sentAt = now
                if noticed { noticed = false; return .sleptOff(flagURL) }
                return .none
            }
            if let sent = sentAt {
                if !noticed, now.timeIntervalSince(sent) >= FreezeRules.frozenAfter { noticed = true; return .frozen(flagURL) }
                return .none
            }
            sentAt = now; pingId += 1
            return .ping(pingId)
        }
        switch step {
        case .none: break
        case .sleptOff(let url):
            if let url { try? FileManager.default.removeItem(at: url) }
            dlog("FREEZE: the Mac slept; the wait before it is not a freeze", tag: "FREEZE")
        case .frozen(let url):
            if let url { FileManager.default.createFile(atPath: url.path, contents: Data("\(Int(now.timeIntervalSince1970))".utf8), attributes: [.posixPermissions: 0o600]) }
            dlog("FREEZE: the window has not answered for 10 s", tag: "FREEZE")
        case .ping(let id):
            DispatchQueue.main.async { [weak self] in self?.answered(id) }
        }
    }

    private func answered(_ id: Int) {
        let now = Date()
        let result: (TimeInterval, URL?)? = lock.withLock {
            guard id == pingId, let sent = sentAt else { return nil }
            sentAt = nil
            defer { noticed = false }
            return noticed ? (now.timeIntervalSince(sent), flagURL) : nil
        }
        guard let (seconds, url) = result else { return }
        if let url { try? FileManager.default.removeItem(at: url) }
        guard let kind = FreezeRules.reportKind(frozenFor: seconds) else { return }
        dlog("FREEZE: the window answered again after \(Int(seconds)) s; reported as \(kind)", tag: "FREEZE")
        ClientErrorReporter.reportProblem(kind: kind, message: "The window stopped answering for \(Int(seconds)) seconds")
    }
}
