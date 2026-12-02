import Foundation

/// How long to wait before starting the speech engine again after it exited (see SpeechmaticsEngine.watchForExit).
enum EngineRestartPolicy {
    /// An engine that lived less than this was not running: it failed at start.
    static let quickExitSeconds: TimeInterval = 5
    static let maxWait: TimeInterval = 30

    /// The wait before the next start. A quick exit doubles it (1, 2, 4 ... 30 s); an engine that lived longer starts again at once.
    static func waitAfterExit(livedSeconds: TimeInterval, quickExits: inout Int) -> TimeInterval {
        guard livedSeconds < quickExitSeconds else { quickExits = 0; return 0 }
        quickExits += 1
        return min(maxWait, pow(2, Double(quickExits - 1)))
    }
}
