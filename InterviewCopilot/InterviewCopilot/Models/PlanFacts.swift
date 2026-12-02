import Foundation

// ══════════════════════════════════════════════════════════════════════════
// The plan sizes as this app states them. Decided with the owner on 2026-09-29.
//
//   Free   25 credits     5 answers, ONCE (never refilled)
//   Pro    2,500 credits  500 answers a month (never shown as a number: MAC_HANDOFF_2026-10-27)
//   Max    7,500 credits  1,500 answers a month (same)
//   An answer or a screen read costs 5 credits.
//
// Ported from Windows PlanFacts.cs so the two apps say the same thing. These must equal
// PLAN_MONTHLY_CREDITS in the website's data/productFacts.ts and the server's
// FirestoreCreditsService; the server is what enforces them, this only decides what the
// app SAYS. The website's scripts/check-sync.mjs compares all of them, so changing one
// alone fails a release check instead of reaching a customer.
//
// CUSTOMERS NEVER SEE THE WORD "CREDITS". They see answers. Credits exist only inside
// this file and the server.
// ══════════════════════════════════════════════════════════════════════════
enum PlanFacts {
    /// What one answer or screen read costs. Must equal INTERVIEW_QUESTION_COST on the server.
    static let answerCost = 5
    static let freeCredits = 25
    static let proCredits = 2_500
    static let maxCredits = 7_500
    /// Retired plan, kept so an old account still reads correctly.
    static let teamsCredits = 10_000
    /// One real interview is about 30 answers with Auto on.
    static let answersPerInterview = 30
    /// Amber warning at two answers left or fewer.
    static let lowCreditsThreshold = 10

    /// Where someone who has run out adds answers without a subscription.
    static let addAnswersURL = URL(string: "https://replysis.com/account#add-answers")!
    static let pricingURL = URL(string: "https://replysis.com/pricing")!

    static func monthlyCredits(_ plan: String?) -> Int {
        switch (plan ?? "").trimmingCharacters(in: .whitespaces).lowercased() {
        case "pro":             return proCredits
        case "max", "lifetime": return maxCredits
        case "teams":           return teamsCredits
        default:                return freeCredits
        }
    }

    /// The plans people pay for. Practice ($14.99, Maya plus live answers) is paid although it is smaller than Pro
    /// (MAC_HANDOFF_2026-10-27).
    static func isPaid(_ plan: String?) -> Bool {
        let p = (plan ?? "").lowercased()
        return ["pro", "max", "lifetime", "team", "enterprise", "unlimited", "practice"].contains { p.contains($0) }
    }

    /// On free answers rather than a paid plan: a guest, the free plan, or the 3 day free trial. The trial is stored as
    /// plan "pro" with planSource "trial", and the server's credits reply says `"trial": true` for it. Owner: "that's not
    /// Pro, it's just the free tier" (MAC_HANDOFF_2026-10-27).
    static func isFreeTrial(plan: String?, signedIn: Bool, trial: Bool = false) -> Bool {
        !signedIn || trial || !isPaid(plan)
    }

    /// What a balance can actually buy: rounded DOWN, never overstated (12 credits is 2 answers).
    static func answers(_ credits: Int) -> Int { max(0, credits) / answerCost }

    /// "12", or "1.5k" on the badge.
    static func answersShort(_ credits: Int) -> String {
        let a = answers(credits)
        // Owner decision 2026-12-01 (Windows c5b852a): rounded DOWN to a tenth, so 1,950 answers is "1.9k", never "2.0k".
        if a >= 1000 { return String(format: "%.1fk", (Double(a / 100) / 10.0)) }
        return NumberFormatter.localizedString(from: NSNumber(value: a), number: .decimal)
    }

    /// "1 answer" or "12 answers".
    static func answersLabel(_ credits: Int) -> String {
        let a = answers(credits)
        let n = NumberFormatter.localizedString(from: NSNumber(value: a), number: .decimal)
        return "\(n) \(a == 1 ? "answer" : "answers")"
    }

    /// The badge at the top of the app: "12 answers", "1.5k answers".
    static func badgeText(_ credits: Int) -> String {
        "\(answersShort(credits)) \(answers(credits) == 1 ? "answer" : "answers")"
    }

    /// The allowance line. Paid plans never show a number or "unlimited": people read a number as a small limit
    /// (MAC_HANDOFF_2026-10-27). The free plan keeps its small number; the trial is "3 day free trial".
    static func allowanceText(plan: String?, signedIn: Bool, trial: Bool = false) -> String {
        if trial && signedIn { return "3 day free trial" }
        if isFreeTrial(plan: plan, signedIn: signedIn) { return "\(answers(freeCredits)) answers, one time" }
        let p = (plan ?? "").lowercased()
        if p.contains("practice") { return "Practice interviews with Maya every month" }
        if p.contains("max") || p.contains("lifetime") { return "Our largest monthly allowance, for interview heavy weeks" }
        if p.contains("pro") { return "Answers for an active job search, refreshed every month" }
        return "Live answers every month"
    }

    /// When the allowance comes back. Free answers never do, and must not be promised.
    static func refreshText(plan: String?, signedIn: Bool, trial: Bool = false) -> String {
        isFreeTrial(plan: plan, signedIn: signedIn, trial: trial) ? "Not refreshed" : "Renews each month"
    }

    /// The hover text on the badge. Never "this month" for the free answers: they do not refill.
    static func tooltip(credits: Int, freeTrial: Bool, listeningLimitReached: Bool = false) -> String {
        let count = answers(credits)
        let n = NumberFormatter.localizedString(from: NSNumber(value: count), number: .decimal)
        // "About 1 free answers left" read wrong, and "About 0" is not an estimate, it is a fact.
        let line: String
        if count == 0 {
            line = freeTrial
                ? "No free answers left. Free answers do not refresh."
                : "No answers left this month."
        } else if count == 1 {
            line = freeTrial
                ? "About 1 free answer left. Free answers do not refresh."
                : "About 1 answer left this month."
        } else {
            line = freeTrial
                ? "About \(n) free answers left. Free answers do not refresh."
                : "About \(n) answers left this month."
        }
        let cost = "Each answer or screen read uses one answer."
        // The free plan's ceiling does not renew: reached, it is the end of the trial, as the banner says (Windows round 34).
        if listeningLimitReached && freeTrial {
            return "\(line)\n\(cost)\nYour free trial is over, so nothing more can be heard. Click for plans."
        }
        return listeningLimitReached
            ? "\(line)\n\(cost)\nYou have reached this month's limit, so nothing more can be heard until it renews. Click for plans."
            : "\(line)\n\(cost)\nClick for plans."
    }

    /// Two answers left or fewer: time to say so, in amber.
    static func isLow(_ credits: Int) -> Bool { credits <= lowCreditsThreshold }

    /// Less than one answer: nothing can be asked until more are added.
    static func isEmpty(_ credits: Int) -> Bool { credits < answerCost }

    /// Whether to let a question go to the server. NOT knowing the balance is not the same as
    /// having none: the balance request timed out at launch on a poor connection, the count
    /// stayed at its starting zero, and a paying customer was told "Your free answers are used"
    /// and refused until the next refresh (found by testing, 2026-10-01). Only a balance that is
    /// KNOWN to be empty stops a question here. Otherwise the server decides, and it is the one
    /// that has the real number.
    /// Bought minutes count too: while minutesBalance is above 0 the server charges minutes, not answers. A customer who
    /// bought 45 minutes was told "You have 0 answers left" on Windows (2026-10-21).
    static func mayAsk(balanceKnown: Bool, credits: Int, isUnlimited: Bool, minutes: Int = 0) -> Bool {
        isUnlimited || !balanceKnown || !isEmpty(credits) || minutes > 0
    }

    /// What the server writes into the answer stream when the charge finds no answers left (InterviewController
    /// noAnswersLeftEvent). The /ask charge runs inside the stream, so this is the usual way running out arrives,
    /// not a 402. It is out of answers, never an answer fault (Windows bug round 4, 2026-11-07).
    nonisolated static let serverNoAnswersLeft = "You have no answers left."

    nonisolated static func isServerNoAnswersLeft(_ said: String?) -> Bool {
        (said ?? "").trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare(serverNoAnswersLeft) == .orderedSame
    }

    /// The kind an answer failure is reported under. Running out of answers is a customer's own state, so it carries
    /// "nocredits", which the server's alert rule (DiagnosticsController.isRealError) never counts. Same name as Windows.
    static func answerProblemKind(noAnswersLeft: Bool, slug: String) -> String {
        noAnswersLeft ? "answer-nocredits" : "answer." + slug
    }

    /// The longest an answer waits for an empty balance to be asked again before it is refused (Windows 2026-11-04).
    static let balanceWaitCap: TimeInterval = 3

    /// What someone reads when an answer is refused for having none left. A free trial is
    /// the end of a trial, not a limit that renews, so it says what Pro gives. No numbers:
    /// those belong to the server and the website.
    static func outOfAnswers(freeTrial: Bool) -> (title: String, body: String) {
        freeTrial
            ? ("Your free answers are used",
               "That is what Replysis does in a real interview. Pro gives you a whole month of answers, enough for many interviews, and you can cancel any time. Or add a few answers with no subscription.")
            : ("No answers left this month",
               "Every answer and screen read uses one of your answers. You have used them all, so Replysis cannot answer until they renew, you add more, or you upgrade.")
    }

    /// The low warning shown above an answer when two or fewer are left.
    static func lowWarning(credits: Int, freeTrial: Bool) -> String {
        let label = answersLabel(credits)
        return freeTrial
            ? "Only \(label) left. Free answers do not refresh."
            : "Only \(label) left this month."
    }
}
