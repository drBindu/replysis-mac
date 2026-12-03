import Foundation

// The pure half of FreezeWatchdog (see there), compiled alone by the regression suite.
/// The pure rules, compiled alone by the regression suite.
enum FreezeRules {
    static let pingEvery: TimeInterval = 2
    static let frozenAfter: TimeInterval = 10
    /// More than this between two of the watchdog's own ticks (2 s apart) means the computer slept.
    static let sleepGap: TimeInterval = 6
    static let flagName = "freeze.flag"

    /// The problem kind for a freeze that lasted `seconds`, or nil when it was not a freeze.
    static func reportKind(frozenFor seconds: TimeInterval) -> String? {
        switch seconds {
        case ..<frozenAfter: return nil
        case ..<30: return "ui-freeze-10s-minor"
        case ..<60: return "ui-freeze-30s"
        default: return "ui-freeze-60s"
        }
    }

    static func sleptBetweenTicks(previous: Date, now: Date) -> Bool { now.timeIntervalSince(previous) > sleepGap }
}
