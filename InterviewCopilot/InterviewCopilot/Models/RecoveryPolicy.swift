import Foundation

// How long to wait before asking again, in one place so it can be tested. Mirrors Windows
// RecoveryPolicy.cs (2026-09-29), where each of these failed silently on a real laptop.
enum RecoveryPolicy {
    /// After "no connection" (a laptop waking up, Wi-Fi switching): 2, 4, 8, 15, then 30 seconds.
    /// Nothing reached the server, so nothing counts against its limits and there is no reason
    /// to wait half a minute for a network that is back in two.
    static func keyRetryAfterNoConnection(_ consecutiveFailures: Int) -> TimeInterval {
        switch consecutiveFailures {
        case ...1: return 2
        case 2:    return 4
        case 3:    return 8
        case 4:    return 15
        default:   return 30
        }
    }

    /// Whether an answer to a sign-in request may still be taken in: it was asked as `askedAs` (the refresh token sent, or the
    /// account the speech key was asked for) and that is still who is signed in. A refresh or a key that came back after a
    /// sign-out wrote the signed-out person's sign-in back to the Keychain (signed in again at the next launch), and one that came
    /// back after another person signed in put the first person's token under the second person's name.
    static func answerStillApplies(askedAs: String, now current: String) -> Bool {
        !askedAs.isEmpty && askedAs == current
    }

    /// After a wake: is the speech key missing, of unknown age, or about to run out (under two minutes)?
    static func wakeNeedsFreshKey(key: String, expiry: Date?, now: Date) -> Bool {
        guard !key.isEmpty, let expiry else { return true }
        return expiry.timeIntervalSince(now) < 120
    }

    /// After the server answered the key request with a passing fault (a 5xx, or a 200 with no key): 2, 3, then every
    /// 5 seconds for about a minute, then every 15. The app must be listening within seconds of the server coming back
    /// (owner, 2026-10-20: "it has to be ready anytime"); one small request every 5 s for a minute costs the server nothing.
    static func keyRetryAfterServerFault(_ consecutiveFailures: Int) -> TimeInterval {
        switch consecutiveFailures {
        case ...1:  return 2
        case 2:     return 3
        case 3...13: return 5
        default:    return 15
        }
    }

    /// After the speech service REJECTED the credentials: 5, 15, 30 seconds, then every minute.
    ///
    /// Never permanent. Renewing once and then marking the engine failed for good left a
    /// laptop deaf for the rest of an interview, and the Mac's old wait (one quick try, then
    /// ten minutes) did much the same. The usual cause is not a broken account: it is the
    /// hour-long token running out, and a fresh one fixes it at once.
    ///
    /// Every attempt that gets a token counts against the server's twelve-an-hour allowance,
    /// so `mintsInLastHour` caps the fast retries: past ten, the wait goes back to ten minutes
    /// rather than locking the account out of both apps while trying to recover.
    static func credentialRenewalWait(attempt: Int, mintsInLastHour: Int = 0) -> TimeInterval {
        if mintsInLastHour >= 10 { return 600 }
        switch attempt {
        case ...0: return 5
        case 1:    return 15
        case 2:    return 30
        default:   return 60
        }
    }

    /// Whether the sign-in service REFUSED the saved sign-in (revoked, disabled), as opposed to not being
    /// reachable. Only a refusal may send someone to the sign-in screen. The id token lasts an hour, so opening the
    /// app later than that needs a refresh before the window can open, and a refresh that failed because the Wi-Fi
    /// was not up yet, or the hotspot was still joining, used to throw people to "Welcome back" every time they
    /// opened the laptop (Windows 1.0.30, `UserSession.ClassifyRefreshStatus`).
    /// 400, 401 and 403 refuse. No answer at all (status 0), a timeout, a 429 and any 5xx do not.
    static func sessionRefused(byStatus status: Int) -> Bool {
        [400, 401, 403].contains(status)
    }

    /// No first word of an answer in this long ends the request with "That did not go through. Please try again."
    /// (Windows FirstWordTimeout, 2026-11-02), reported as answer-first-word-timeout.
    nonisolated static let answerFirstWordLimit: TimeInterval = 20

    /// The answer path never waits on a slow sign-in refresh while the token still works. A refresh is started when one
    /// is due, and only a token in its last minute (59 of its 60 minutes gone) is waited for, at most 3 s
    /// (Windows UserSession.FreshEnoughForAnswerAsync, 2026-11-02).
    nonisolated static let answerRefreshWaitCap: TimeInterval = 3
    nonisolated static func answerWaitsForRefresh(tokenAge: TimeInterval) -> Bool { tokenAge >= 59 * 60 }

    /// Whether a sign-in refresh that did not work must sign the person out. Only a refusal does; a timeout, no
    /// connection or a 5xx from Google's token service never signs anyone out (Windows 2026-11-02).
    nonisolated static func refreshFailureSignsOut(refused: Bool) -> Bool { refused }

    /// How long to wait before asking once more when the refresh could not be done at launch.
    static let launchRefreshRetryDelay: TimeInterval = 3
}
