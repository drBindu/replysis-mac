import Foundation

// The Windows PromptBuilder and AutoTurnRules names over the Mac ones, so tests ported from Windows CleanerTests read
// line for line like the C# they came from. Only names; every rule lives in the app's own code.

func J(_ parts: [String]) -> String { parts.joined(separator: "\n") }

func RxIsMatch(_ text: String, _ pattern: String, _ options: NSRegularExpression.Options = []) -> Bool { text.rxHas(pattern, options) }

enum PB {
    static var pb: PromptBuilder { PromptBuilder.shared }

    static func DetectType(_ q: String) -> QuestionType { pb.detectType(q) }
    static func HinglishForType(_ q: String) -> String { PromptBuilder.hinglishForType(q) }
    static func ClearHistory() { pb.clearHistory() }
    static func AddToHistory(_ q: String, _ a: String) { pb.addToHistory(question: q, answer: a) }
    /// The whole request as text, as the Windows tests read it with string.Join.
    static func BuildMessages(_ facts: String, _ q: String, _ lowLatency: Bool = true) -> [String] {
        pb.buildMessages(resumeFacts: facts, currentQuestion: q).compactMap { $0["content"] }
    }
    static var DetailedAnswers: Bool { get { pb.detailedAnswers } set { pb.detailedAnswers = newValue } }
    static var PayExpectation: String { get { pb.payExpectation } set { pb.payExpectation = newValue } }
    static var OffersInHand: String { get { pb.offersInHand } set { pb.offersInHand = newValue } }
    static var WorkType: String { get { pb.workType } set { pb.workType = newValue } }
    static var NoticePeriod: String { get { pb.noticePeriod } set { pb.noticePeriod = newValue } }
    static var Availability: String { get { pb.availability } set { pb.availability = newValue } }
    static var WorkLocation: String { get { pb.workLocation } set { pb.workLocation = newValue } }
    static func SetContext(_ hints: String, _ company: String, _ job: String) {
        pb.liveHints = hints; pb.companyName = company; pb.jobDesc = job
    }

    static func AvailabilityReminder(_ notice: String, _ start: String) -> String { PromptBuilder.availabilityReminder(noticePeriod: notice, canStart: start) }
    static func WorkAuthorizationReminder(_ auth: String, _ facts: String) -> String { PromptBuilder.workAuthorizationReminder(auth, resumeFacts: facts) }
    static func RelocationReminder(_ where_: String) -> String { PromptBuilder.relocationReminder(where_) }
    static func OffersReminder(_ offers: String) -> String { PromptBuilder.offersReminder(offers) }
    static func WeaknessReminder(_ facts: String) -> String { PromptBuilder.weaknessReminder(resumeFacts: facts) }
    static var WeaknessKinds: [String] { PromptBuilder.weaknessKinds }
    static func StableIndex(_ text: String, _ count: Int) -> Int { PromptBuilder.stableIndex(text, count) }
    static func IsOffersQuestion(_ q: String) -> Bool { PromptBuilder.isOffersQuestion(q) }
    static func IsWorkAuthorizationQuestion(_ q: String) -> Bool { PromptBuilder.isWorkAuthorizationQuestion(q) }
    static func IsOwnWorkQuestion(_ q: String) -> Bool { PromptBuilder.isOwnWorkQuestion(q) }
    static func IsInterviewEndStatement(_ q: String) -> Bool { PromptBuilder.isInterviewEndStatement(q) }
    static func IsCodingRequest(_ q: String) -> Bool { PromptBuilder.isCodingRequest(q) }
    static func IsShortFollowUp(_ q: String) -> Bool { PromptBuilder.isShortFollowUp(q) }
    static func FactsSayFresher(_ f: String) -> Bool { PromptBuilder.factsSayFresher(f) }
    static func FactsSayNoCurrentJob(_ f: String) -> Bool { PromptBuilder.factsSayNoCurrentJob(f) }
    static func FactsGiveEarlierRole(_ f: String) -> Bool { PromptBuilder.factsGiveEarlierRole(f) }
    static func AskedSkill(_ q: String) -> String { PromptBuilder.askedSkill(q) }
    static func FactsNameSkill(_ skill: String, _ facts: String) -> Bool { PromptBuilder.factsNameSkill(skill, facts) }
    static func SpokenLanguageGap(_ english: String, _ facts: String) -> String { PromptBuilder.spokenLanguageGap(english, facts: facts) }
    static func DurationSkill(_ q: String) -> String { PromptBuilder.durationSkill(q) }
    static func DefinitionTerm(_ q: String) -> String { PromptBuilder.definitionTerm(q) }
    static func DefinitionArticle(_ q: String, _ term: String) -> String { PromptBuilder.definitionArticle(q, term) }
    static func DefinitionReminder(_ term: String, _ facts: String, _ article: String = "") -> String {
        PromptBuilder.definitionReminder(term: term, resumeFacts: facts, article: article)
    }
    static func NamedSetRule(_ q: String) -> String { PromptBuilder.namedSetRule(q) }
    static func RefersToScreen(_ q: String) -> Bool { PromptBuilder.refersToScreen(q) }
    static func StoryQuery(_ q: String) -> String { PromptBuilder.storyQuery(q) }
    static func IsGreeting(_ q: String) -> Bool { pb.isGreeting(q) }
    static func GetGreetingResponse(_ q: String) -> String { pb.getGreetingResponse(q) }
    static func GetSmallTalkResponse(_ q: String) -> String { pb.getSmallTalkResponse(q) }
    static func WidenForDetailedAnswers(_ rule: String, _ t: QuestionType, _ q: String, _ drill: Bool) -> String {
        pb.widenForDetailedAnswers(rule: rule, qType: t, question: q, isDrillDown: drill)
    }
    /// Windows TryGetClosingResponse: the local reply, or nil when the turn goes to the model.
    static func Closing(_ q: String) -> String? { pb.closingResponse(to: q) }
    /// The Mac's question cleanup (MainViewModel.questionText): doubled hearing, greeting, stalls, then the spoken lead-in.
    static func NormalizeInterviewerQuestion(_ s: String) -> String {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return "" }
        return PromptBuilder.dropSpokenLeadIn(AutoTurnDetector.withoutCandidateTail(AutoTurnDetector.stripTrailingStalls(
            AutoTurnDetector.stripLeadingPleasantries(AutoTurnDetector.collapseRepeats(t)))))
    }
}

enum ATR {
    static func IsLikelyCompleteQuestion(_ q: String) -> Bool { AutoTurnDetector.isLikelyCompleteQuestion(q) }
}
