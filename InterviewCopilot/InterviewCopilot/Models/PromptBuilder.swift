import Foundation

// MARK: - Question Type
enum QuestionType {
    case yesNo, intro, technical, behavioral, situational
    case weakness, whyRole, salary, availability, followUp
    case preference, memoryRecall, contextStatement, logistics, general
    case coding, candidateQuestions, interviewClosing
}

// MARK: - PromptBuilder
class PromptBuilder {

    static let shared = PromptBuilder()

    // Per-session conversation history (max 80 turns)
    private(set) var history: [(q: String, a: String)] = []
    private var coveredTopics: Set<String> = []
    private var mentionedExamples: Set<String> = []
    private var lockedFacts: [String: String] = [:]
    // ── What the candidate set on the setup panel and in the job fields (Windows PromptBuilder.WorkType ...). Empty
    // whenever a field was left alone, so an unanswered field never turns into a confident answer.
    var workType = ""
    var workAuth = ""
    var availability = ""
    var workLocation = ""
    var payExpectation = ""
    var noticePeriod = ""     // India
    var offersInHand = ""     // India
    var companyName = ""
    var jobDesc = ""
    var liveHints = ""

    // MARK: - Fact Patterns (same as C# FactPatterns)
    private let factPatterns: [(key: String, qTriggers: [String], aKeywords: [String])] = [
        ("best_language",
         ["language", "lang", "favorite lang", "best lang", "strongest lang",
          "code in", "coding language", "programming language"],
         ["Python", "Java", "JavaScript", "TypeScript", "Go", "Golang", "Rust",
          "C#", "C++", "Kotlin", "Swift", "Ruby", "PHP", "Scala", "Dart"]),

        ("years_experience",
         ["years", "experience", "how long", "long have you", "how many year", "total experience"],
         ["1 year", "2 year", "3 year", "4 year", "5 year", "6 year",
          "1.5", "2.5", "3.5", "4.5", "half a year", "one year", "two year",
          "three year", "four year", "five year"]),

        ("current_employer",
         ["current company", "current employer", "where do you work",
          "currently work", "working now", "current job", "current role"],
         ["Renasant", "Wipro", "Google", "Microsoft", "Amazon", "Apple",
          "Meta", "Netflix", "Uber", "Airbnb", "Stripe"]),

        ("salary_expectation",
         ["salary", "compensation", "pay", "ctc", "how much", "expected salary",
          "rate expectation", "pay expectation"],
         ["$", "k ", "thousand", "lakh", "USD"]),

        ("best_strength",
         ["strength", "best at", "strongest", "excel at", "good at", "top skill", "superpower"],
         ["Java", "Python", "leadership", "problem solving", "architecture",
          "backend", "frontend", "DevOps", "cloud", "communication"]),

        ("education",
         ["education", "degree", "study", "university", "college",
          "school", "master", "bachelor", "graduate"],
         ["Bachelor", "Master", "MS", "BS", "PhD", "B.Tech", "M.Tech",
          "Computer Science", "Engineering", "Roosevelt"]),

        ("relocation",
         ["relocat", "move", "open to moving", "willing to move"],
         ["yes", "no", "absolutely", "open to", "not willing"]),

        ("visa_status",
         ["visa", "stem opt", "work authorization", "sponsorship",
          "authorized to work", "citizen", "green card", "h1b", "h-1b"],
         ["STEM OPT", "H-1B", "citizen", "green card", "EAD", "F-1"]),

        ("start_date",
         ["start date", "when can you start", "notice period",
          "available to join", "earliest start", "join us"],
         ["week", "month", "immediately", "right away", "2 weeks", "4 weeks", "30 days"]),
    ]

    private init() {}

    // MARK: - Public API

    /// Replace fenced code with a marker, keeping the prose around it.
    ///
    /// Every prompt replays the recent turns, so one coding answer rides along in every
    /// question after it — a behavioural question reaching the model with sixty lines of
    /// C++ attached, charged for on every request from then on, against a budget of eight
    /// thousand tokens a minute. Only the NEWEST turn keeps its code, because "can you
    /// optimise that?" needs the thing being optimised.
    ///
    /// The fence count is deliberately not required to be even: streaming produces
    /// unclosed fences constantly, and a half-arrived block is exactly the one most likely
    /// to still be in the newest turn when the next question is asked.
    /// The section titles whose contents are CODE.
    ///
    /// One list, used both to render a section as a code panel and to collapse it out of
    /// history. They were briefly separate and immediately drifted: the collapse knew only
    /// about SOLUTION, so a SQL answer under QUERY rendered as code on screen and still
    /// rode along in every later prompt as code. Two lists of the same thing is how that
    /// happens, so there is one.
    ///
    /// Screen answers are told NOT to use fences — rule 5 sends code straight under these
    /// headers — so collapsing fences alone misses the biggest blocks the app produces.
    /// Windows 2026-12-10 (PromptBuilder.OwnWorkCheck, text copied exactly): the last thing the model reads before the
    /// question. On the live model the rules higher up alone still let a resume line that says only what was done grow a
    /// cause, a reason and a result; with this line the memory leak fix and the mentoring answers stayed inside the facts,
    /// and knowledge questions were answered as fully as before, which is what the last sentence is for.
    static let ownWorkCheck =
        "CHECK BEFORE ANSWERING: when you talk about your own past work, every step, person, reason, cause, finding, " +
        "difficulty and result must be written in the facts above, so the answer is as long as those facts and no longer. " +
        "Where the facts do not give the reason for your view, your view is the reason: say you thought your way was the " +
        "better one, never why. Where they do not say what was hard, the size of the work in the facts shows it: name no " +
        "obstacle, risk, rollback, downtime or trade-off. Tie it to a project only if the facts do. No \"dramatically\", " +
        "no \"smoothly\", no \"without major incidents\". General knowledge, such as how a tool works, you explain freely.\n\n"

    static let codeSectionTitles: Set<String> = ["SOLUTION", "QUERY", "FIX", "CODE"]

    static func collapseCodeBlocks(_ text: String) -> String {
        var out = text
        if out.contains("```") {
            let parts = out.components(separatedBy: "```")
            var rebuilt = ""
            for (i, part) in parts.enumerated() {
                // The fence toggles: even parts are prose, odd parts are code. A trailing
                // odd part is an unclosed block, and collapses the same way.
                rebuilt += (i % 2 == 0) ? part : "[code given]"
            }
            out = rebuilt
        }
        // Collapse each code section: everything from its header up to the next header, or
        // to the end when it is the last section. The surrounding PROBLEM / APPROACH /
        // COMPLEXITY prose is what makes the turn worth remembering at all, so it stays.
        var lines = out.components(separatedBy: "\n")
        var kept: [String] = []
        var droppingCode = false
        for line in lines {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("━━━") && t.hasSuffix("━━━") && t.count > 6 {
                let title = t.replacingOccurrences(of: "━", with: "")
                    .trimmingCharacters(in: .whitespaces).uppercased()
                droppingCode = codeSectionTitles.contains(title)
                if droppingCode { kept.append("[code given]") ; continue }
                kept.append(line)
                continue
            }
            if !droppingCode { kept.append(line) }
        }
        lines = kept
        out = lines.joined(separator: "\n")
        return out
    }

    // ── Is this question about the screen, or about the person? ───────────────

    /// Phrases that mean the screenshot IS the question. Answering these from the
    /// transcript alone cannot work, however good the model is.
    private static let screenReferencePhrases = [
        "on the screen", "on my screen", "on your screen", "on screen",
        "look at this", "look at the screen", "have a look", "take a look",
        
        "sharing my screen", "share my screen", "shared my screen",
        "in front of you", "shown here", "displayed here", "up on the",
        "solve this", "fix this", "debug this", "explain this",
        "this code", "this error", "this problem", "this question",
        "this diagram", "this snippet", "this function", "this output",
        "what is this", "what's this", "read this", "walk me through this",
        // Added to match the Windows list exactly — these are the ones that make the
        // difference between "what website is open?" being answered from a screenshot and
        // being answered from nothing at all.
        "website is open", "website open", "what website", "which website",
        "what tab", "which tab", "what app", "which app", "what application",
        "what program", "what's open", "what is open", "currently open",
        "currently on your screen", "in your browser", "in your editor",
        "in your ide", "what ide", "which ide",
        // The plainest forms were missing: the list had "on my screen" but not "my
        // screen", so "what is there in my screen now, you tell me" matched NOTHING and
        // was answered from speech by a model that then denied having eyes.
        //
        // Matched by DETERMINER rather than by listing every preposition, which is the
        // Windows rule: "screen" preceded by my/your/the/this/that. That keeps out the
        // screens this app must NOT treat as the desktop — a phone screen, a screening
        // round, screen sharing as a topic — without needing to enumerate them.
        "what am i looking at", "what do i have open",
    ]

    /// "screen" with a determiner in front of it. See screenReferencePhrases.
    private static let screenDeterminers = ["my", "your", "the", "this", "that"]

    /// Questions about the PERSON, which no screenshot can help with.
    ///
    /// Watching a screen was forcing every question down the vision path, so "which
    /// language do you prefer?" came back as an answer about a code editor: a non-answer,
    /// in the wrong shape, having paid to read a picture nobody asked about — and it
    /// quietly tells the interviewer that something is looking at the screen. Behavioural
    /// questions do not stop being asked because a screen is being shared; they are most
    /// of an interview.
    private static let personalQuestionPhrases = [
        "tell me about yourself", "about yourself", "walk me through your",
        "your experience", "your background", "your resume", "your cv",
        "your strength", "your weakness", "your biggest", "your greatest",
        "why do you want", "why are you leaving", "why did you leave",
        "where do you see yourself", "your career", "your goal",
        "do you prefer", "which language do you", "favourite", "favorite",
        "how are you", "salary", "expectation", "notice period",
        "c2c", "w2", "full time", "relocat", "visa", "sponsor",
        "any questions for", "tell me a time", "tell me about a time",
        "have you worked with", "how many years", "comfortable with",
    ]

    static func refersToScreen(_ question: String) -> Bool {
        let q = question.lowercased()
        if screenReferencePhrases.contains(where: { q.contains($0) }) { return true }
        // "<determiner> screen" in any phrasing — in my screen, on your screen, read the
        // screen — without enumerating the prepositions that can precede it.
        //
        // A REGEX, not a substring scan with a next-character check.
        //
        // The trailing \b is the rule actually meant. Substring matching turned "tell me
        // about the screening round" into a screen question — photographing the desktop to
        // answer a question about a phone interview — and patching that with a
        // next-character test is a special case of the boundary that would need extending
        // again the first time somebody says "screen-share". Same result today; the regex
        // is the version that stays correct.
        let pattern = "\\b(?:my|your|the|this|that)\\s+screens?\\b"
        if let re = try? NSRegularExpression(pattern: pattern),
           re.firstMatch(in: q, range: NSRange(q.startIndex..., in: q)) != nil {
            return true
        }
        // "SEE" ONLY WHEN IT POINTS AT SOMETHING. "do you see" and "can you see" were plain
        // substrings, so "Where do you see yourself in five years?" — asked in nearly every
        // interview — took a screenshot and was answered from the desktop, and so was "How do
        // you see a role like this fitting into that path?". Same pattern as Windows cdc86c3.
        return q.range(of: Self.seesSomething, options: .regularExpression) != nil
    }

    private static let seesSomething =
        #"\b(?:can|do|could) you see (?:this|that|it|what i|anything|my|the (?:code|error|output|diagram|question|page|window|chart|problem))\b"#
        + #"(?!\s+(?:role|position|job|team|company|opportunity|as|fitting|working|going|yourself))"#
        + #"|\bwhat do you see\b(?!\s+(?:yourself|as|in|for|when))"#

    /// Deliberately NARROW: anything it is unsure about stays on the screen path, because
    /// while a screen is being shared most questions really are about it.
    static func isPersonalQuestion(_ question: String) -> Bool {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if refersToScreen(trimmed) { return false }   // "this code" always wins
        let q = trimmed.lowercased()
        return personalQuestionPhrases.contains { q.contains($0) }
    }

    // ══════════════════════════════════════════════════════════════════════════
    // MARKDOWN STRIPPING THAT DOES NOT DESTROY CODE
    //
    // The old rule was `\*([^*\n]+)\*` -> `$1`: any paired asterisk, anywhere. Code is
    // full of paired asterisks, so it shredded every code answer the app produced:
    //
    //   ListNode* insertionSortList(ListNode* head)  ->  ListNode insertionSortList(ListNode head)
    //   int *a, *b;                                  ->  int a, b;
    //   def f(*args, **kwargs):                      ->  def f(args, *kwargs):
    //   area = w * h * depth;                        ->  area = w  h  depth;
    //   /* copy */                                   ->  / copy /
    //
    // Not a C++ bug — a paired-delimiter bug. It hit Python, arithmetic and C comments
    // alike, and the candidate was handed code that would not compile with nothing on
    // screen saying it had been altered.
    //
    // Two layers, matching the Windows implementation exactly so the two apps cannot
    // drift on something this expensive:
    //
    //   1. Code regions are lifted out first — fenced blocks AND the ━━━ SOLUTION ━━━
    //      style sections this app actually uses. UNFENCED is the case that bites,
    //      because the prompt asks for section headers rather than fences, so masking
    //      fences alone protects only the answers that happen to arrive fenced.
    //   2. Emphasis is then stripped with delimiters that require real markdown context.
    //
    // Requiring only whitespace around the delimiter is NOT enough — `\S` matches `*`
    // itself, so `**kwargs` survives the whitespace test and is still eaten. The
    // character classes must exclude the delimiter, which is what `[^*\s]` does here.
    //
    // KNOWN ACCEPTED GAP: `__init__` in bare prose still strips, because it is
    // indistinguishable in shape from `__strong__`. Inside a code region it survives.

    private static let mdBold   = "\\*\\*([^*\\s](?:[^*\\n]*[^*\\s])?)\\*\\*"
    private static let mdItalic = "(?<![*\\w])\\*([^*\\s](?:[^*\\n]*[^*\\s])?)\\*(?![*\\w])"
    private static let mdUnder2 = "(?<![A-Za-z0-9_])__([^_\\s](?:[^_\\n]*[^_\\s])?)__(?![A-Za-z0-9_])"
    private static let mdUnder1 = "(?<![A-Za-z0-9_])_([^_\\s](?:[^_\\n]*[^_\\s])?)_(?![A-Za-z0-9_])"

    /// Dunders that are indistinguishable in SHAPE from __strong__, so the underscore
    /// rules cannot tell them apart. Masked before those rules run and restored after.
    /// An allowlist can never misfire on __strong__, because __strong__ is not in it.
    /// Kept identical to the Windows list (ScreenAnalyzer.cs, PythonDunder).
    private static let pythonDunders = [
        "__init__", "__repr__", "__str__", "__len__", "__main__", "__name__",
        "__doc__", "__dict__", "__file__", "__all__", "__enter__", "__exit__",
        "__new__", "__call__", "__iter__", "__next__", "__eq__", "__hash__",
        "__getitem__", "__setitem__", "__contains__", "__slots__",
    ]

    private static func stripEmphasis(_ line: String) -> String {
        var t = line
        // Mask dunders first. U+FFFC is Object Replacement Character — it cannot appear in
        // an answer and carries no markdown meaning, so it survives the rules untouched.
        var masked: [String] = []
        for d in pythonDunders where t.contains(d) {
            t = t.replacingOccurrences(of: d, with: "\u{FFFC}\(masked.count)\u{FFFC}")
            masked.append(d)
        }
        defer { }
        // Order matters: UNDER2 before UNDER1, or __strong__ loses one underscore.
        for p in [mdBold, mdItalic, mdUnder2, mdUnder1] {
            guard let re = try? NSRegularExpression(pattern: p) else { continue }
            t = re.stringByReplacingMatches(in: t, range: NSRange(t.startIndex..., in: t),
                                            withTemplate: "$1")
        }
        for (i, d) in masked.enumerated() {
            t = t.replacingOccurrences(of: "\u{FFFC}\(i)\u{FFFC}", with: d)
        }
        return t
    }

    /// Strip markdown emphasis from prose, leaving every code region byte-identical.
    static func stripMarkdownPreservingCode(_ text: String) -> String {
        var out: [String] = []
        var inFence = false
        var inCodeSection = false
        for line in text.components(separatedBy: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("```") {
                inFence.toggle()
                out.append(line)          // the fence line itself is not prose
                continue
            }
            if !inFence, t.hasPrefix("━━━"), t.hasSuffix("━━━"), t.count > 6 {
                let title = t.replacingOccurrences(of: "━", with: "")
                    .trimmingCharacters(in: .whitespaces).uppercased()
                inCodeSection = codeSectionTitles.contains(title)
                out.append(line)
                continue
            }
            out.append(inFence || inCodeSection ? line : stripEmphasis(line))
        }
        return out.joined(separator: "\n")
    }

    /// The longest question sent to the model or kept in history (Windows MaxHistoryQuestionChars).
    static let maxQuestionChars = 4_000

    /// A question over the cap keeps its END. An interviewer who reads out a long brief asks the actual question last
    /// ("...so design the backend for that"); cutting the end sent the brief and dropped the question (Windows bug round 47).
    static func truncateKeepingEnd(_ value: String, _ maxChars: Int = maxQuestionChars) -> String {
        guard value.count > maxChars else { return value }
        var start = value.index(value.endIndex, offsetBy: -maxChars)
        // Start on a word, so the first thing the model reads is not half of one.
        if let space = value[start...].prefix(40).firstIndex(of: " ") { start = value.index(after: space) }
        return "[earlier part cut]\n" + value[start...]
    }

    func addToHistory(question: String, answer: String) {
        let question = Self.truncateKeepingEnd(question)
        history.append((q: question, a: answer))
        if history.count > 80 { history.removeFirst() }
        trackCoveredContent(text: question + " " + answer)
        if !question.lowercased().contains("screen") {
            extractAndLockFacts(question: question, answer: answer)
        }
    }

    func lastEntryWasScreenAnalysis() -> Bool {
        guard let last = history.last else { return false }
        return last.q.lowercased().contains("screen")
    }

    func clearHistory() {
        history.removeAll()
        coveredTopics.removeAll()
        mentionedExamples.removeAll()
        lockedFacts.removeAll()
        liveHints = ""   // hints reset each session; company and job persist (Windows ClearHistory)
    }


    func isGreeting(_ q: String) -> Bool {
        let t = q.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .trimmingCharacters(in: CharacterSet(charactersIn: ".!?,").union(.whitespaces))
        let singleWords = ["hi","hello","hey","hi there","good morning","good afternoon",
                           "good evening","greetings","hey there"]
        if singleWords.contains(t) { return true }
        // Catch Speechmatics artifacts: "hello hello", "hello .", "hi hi", "hey hey"
        let baseGreetings = ["hi","hello","hey","greetings"]
        let words = t.split(separator: " ")
            .map { $0.trimmingCharacters(in: CharacterSet.letters.inverted) }
            .filter { !$0.isEmpty }
        if words.count >= 1 && words.count <= 4 && words.allSatisfy({ baseGreetings.contains($0) }) { return true }
        return false
    }

    /// Is this WHOLE utterance small talk — not a question that happens to contain the words?
    ///
    /// It used to ask whether the text CONTAINED "how are you", or contained "how" and "going"
    /// anywhere at all. So "How would you handle a whole region going down?" was answered "Doing
    /// really well, thanks! Excited to be here" — measured in sessions 77 to 83 — and "Hello, how
    /// are you, what is Java" got the same, with the Java question thrown away. The whole thing has
    /// to BE the pleasantry.
    func isSmallTalk(_ q: String) -> Bool {
        let phrases: Set<String> = [
            "how are you", "how are you doing", "how r u", "how are u",
            "how is it going", "how's it going", "hows it going", "how goes it",
            "how you doing", "how are things", "how have you been", "how you been",
            "how's everything", "how is everything", "how's your day", "how is your day",
            "how is your day going", "how's your day going",
            "nice to meet you", "good to meet you", "great to meet you", "pleasure to meet you",
            "nice meeting you", "thanks for coming", "thank you for coming",
            "thanks for joining", "thank you for joining", "thanks for having me",
            "thanks for coming in", "thank you for coming in",
            "how was your day", "how is your evening", "how's your evening", "how is your night",
            // "What's up?" used to reach the model, which answered it as a question about the Unix "up" command.
            "what's up", "whats up", "what is up", "what up", "wassup", "what's new", "whats new",
            "what's going on", "whats going on", "how's life", "hows life", "how's everything going",
            "good to see you", "nice to see you", "great to see you",
            "hope you're doing well", "hope you are doing well",
            // "well" is a trailing word stripped before matching, so the phrase is also tried without it (Windows round 25 test).
            "hope you're doing", "hope you are doing",
        ]
        var words = q.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
            .split(whereSeparator: { !$0.isLetter && $0 != "'" })
            .map(String.init)
        let openers: Set<String> = ["hi", "hello", "hey", "yo", "good", "morning", "afternoon",
                                    "evening", "greetings", "there", "so", "okay", "ok", "um",
                                    "uh", "well", "and", "oh"]
        let wholeWords = words
        while let f = words.first, openers.contains(f) { words.removeFirst() }
        let trailing: Set<String> = ["today", "sir", "maam", "ma'am", "man", "then", "please",
                                     "though", "yeah", "okay", "ok", "now", "so", "well", "too", "thanks"]
        while let l = words.last, trailing.contains(l) { words.removeLast() }
        var whole = wholeWords
        while let l = whole.last, trailing.contains(l) { whole.removeLast() }
        guard !words.isEmpty, words.count <= 5 else { return false }
        return phrases.contains(words.joined(separator: " ")) || phrases.contains(whole.joined(separator: " "))
    }

    /// A pleasantry of either kind, so the answer path can wait for the real question behind it.
    func isGreetingOrSmallTalk(_ q: String) -> Bool { isGreeting(q) || isSmallTalk(q) }

    func isOffTopic(_ q: String) -> Bool {
        let t = q.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: ".!?,"))
        let words = t.split(separator: " ").map(String.init).filter { !$0.isEmpty }
        let interviewKeywords = ["experience","role","job","work","project","team",
            "skill","salary","company","yourself","background","strength","weakness",
            "why","how do you","tell me","describe","explain","what is","what are",
            "can you","have you","do you","would you","technology","language","framework",
            "start date","visa","relocat","introduce","education","degree","hire",
            "interest","available","notice","relocate"]
        let hasInterviewKeyword = interviewKeywords.contains { t.contains($0) }
        if !hasInterviewKeyword && words.count <= 4 { return true }
        let fillers = ["or really","oh really","really","oh ok","oh okay","ok ok",
            "haha","lol","wow","hmm","uh huh","i see","oh i see","got it",
            "sure sure","alright","ok cool","cool cool","that's funny",
            "that's interesting","interesting","noted","sounds good","makes sense",
            "fair enough","no worries","never mind","nevermind","forget it",
            "my bad","oops"]
        for f in fillers {
            if t == f || t.hasPrefix(f + " ") || t.hasSuffix(" " + f) { return true }
        }
        return false
    }

    func getOffTopicResponse() -> String { "Sorry, could you say that again?" }

    // Round 25 (Windows 2026-11-30): one line answered every greeting ("Hey, great to be here, really looking forward to this
    // conversation!") and one every pleasantry ("Doing really well, thanks! Excited to be here"), so "Nice to meet you." was
    // answered "Doing really well". These are the first words of every interview, read aloud: each now fits what was said, calmly.
    func getGreetingResponse(_ greeting: String = "") -> String {
        if let time = greeting.lowercased().rxMatch(#"\bgood (morning|afternoon|evening)\b"#) {
            return "Good \(time.g(1)), thank you for having me."
        }
        return "Hi, thank you for having me."
    }

    func getSmallTalkResponse(_ said: String = "") -> String {
        let t = said.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
        if t.rxHas(#"\b(?:nice|pleasure|good|great) to meet\b"#) { return "Nice to meet you too." }
        if t.rxHas(#"\b(?:good|nice|great) to see you\b"#) { return "Good to see you too." }
        if t.rxHas(#"\bthanks? (?:you )?for (?:coming|joining|having)"#) { return "Thank you for having me." }
        if t.rxHas(#"\bhope you(?:'re| are) doing well\b"#) { return "I am, thank you. I hope you are too." }
        if t.rxHas(#"\bhow (?:is|was|'s) your (?:day|evening|night|morning|week)\b"#) { return "It's been good, thank you. How about yours?" }
        return "I'm doing well, thank you. How are you?"
    }

    // MARK: - Closing turns
    //
    // Ported from Windows PromptBuilder. The first "do you have any questions for me?" still goes to the model, which asks ONE
    // relevant question. Only repeats and the final sign-off are answered here.

    private static func normalizedTurn(_ s: String) -> String {
        s.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }

    /// Words that begin a genuine question or task. When one appears AFTER a closing phrase, the turn did not end there.
    private static let requestCue =
        #"\b(how|what|why|when|where|which|who|can you|could you|would you|will you|tell me|tell us|walk me|walk us|explain|describe|design|write|implement|build|create|solve|show me|let's|let us)\b"#

    private static func requestFollows(_ t: String, after end: Int) -> Bool {
        guard end >= 0, end < t.utf16Length else { return false }
        return t.rxHas(requestCue, from: end)
    }

    /// UTF-16 offset where the LAST occurrence of any phrase ends, or -1.
    private static func lastEnd(ofPhrases phrases: [String], in t: String) -> Int {
        let ns = t as NSString
        var end = -1
        for p in phrases {
            let r = ns.range(of: p, options: .backwards)
            if r.location != NSNotFound { end = max(end, r.location + r.length) }
        }
        return end
    }

    /// UTF-16 offset where the last match of a pattern ends, or -1.
    private static func lastEnd(ofPattern pattern: String, in t: String) -> Int {
        t.rxMatches(pattern).map { $0.end }.max() ?? -1
    }

    private static let anotherAngleOnRole =
        #"\banother angle\b[^?.!]{0,60}\b(role|team|company|position|job|tech|product)\b[^?.!]{0,60}\b(focus on|like to know|want to know|like me to cover)\b"#

    private static let invitationPattern =
        #"\bany (?:other |more |further |final |last |additional |follow[- ]?up )?questions?\b(?![^?.!]*\b(?:approach|problem|task|exercise|code|coding|design|requirements?|solution|assignment|start|begin)\b)"#
        + #"|\bany (?:other )?thing (?:else )?(?:you|u) (?:want|like|would like|wanna) to (?:ask|know)\b"#
        + #"|\b(?:do|would|did) (?:you|u) (?:want|wanna|like|have anything) to ask\b"#
        + #"|\b(?:want|like) to ask (?:me |us )?(?:anything|something)\b"#
        + #"|\b(?:anything|something) (?:else )?(?:that )?(?:you|you'd|you would|u) (?:like|want|wanna|would like) to (?:ask|know)\b"#
        + #"|\bis there (?:anything|something) (?:else )?(?:you|you'd|you would|u)\b[^?.!]{0,30}\b(?:ask|know)\b"#
        + #"|\bquestions? for (?:me|us)\b"#

    private static let invitationPhrases = [
        "do you have any questions", "have any questions for me",
        "have any questions for us", "any questions for me", "any questions for us",
        "are there any questions", "is there any questions", "is there any question you have",
        "is there any question do you have", "any question you have",
        "do you still have questions", "do you have still questions", "still have any questions",
        "any other questions", "anything you'd like to ask", "anything you would like to ask",
        "anything you want to ask", "is there anything you want to ask",
        "anything else you'd like to ask", "anything else you would like to ask",
        "what questions do you have", "what else would you like to know",
        "what else do you want to know", "what else do you want to ask",
        "is that the level of detail", "did that answer your question",
        "does that answer your question", "did that cover your question",
        "does that cover your question", "do you want me to go deeper",
        "would you like me to go deeper", "want me to go a bit deeper",
        "want me to go deeper", "do you want more detail",
    ]

    /// The answer ends on its last point. Owner, 2026-10-06 (Windows): "it is asking a reverse question".
    static let stopOnLastPointRule = "Stop on your last point. Never end an answer with a question to the interviewer or an offer to say more, such as \"let me know if you want more detail\", \"would you like me to go deeper\", \"does that make sense\" or \"what does your team use\". The only time you ask anything is when the interviewer invites your questions."

    static func isCandidateQuestionInvitation(_ question: String) -> Bool {
        let t = normalizedTurn(question)
        guard !t.isEmpty else { return false }
        let end = max(lastEnd(ofPhrases: invitationPhrases, in: t),
                      lastEnd(ofPattern: anotherAngleOnRole, in: t),
                      lastEnd(ofPattern: invitationPattern, in: t))
        return end >= 0 && !requestFollows(t, after: end)
    }

    /// "That's all from my side.", "Nothing more from my side.", "Those were all my questions." (Windows round 23).
    private static let mySideDone =
        #"\b(?:(?:that'?s|thats|that is) all(?: (?:from|on) my (?:side|end))?|(?:that'?s|thats|that is) it (?:from|on) my (?:side|end)|nothing (?:more|else) from my (?:side|end)|(?:those|these) (?:were|are) all (?:my|the) questions|that'?s all i (?:had|have)|we(?:'re| are) done for (?:today|now))\b"#

    /// A real sign-off. Thanking someone for their time is how interviews START as often as how they end, so a
    /// thank-you counts only when nothing follows it.
    static func isInterviewEndStatement(_ question: String) -> Bool {
        let t = normalizedTurn(question).replacingOccurrences(of: "\u{2019}", with: "'")
        guard !t.isEmpty else { return false }
        let ns = t as NSString

        let strong = ["we'll be in touch", "we will be in touch", "we'll follow up",
                      "we will follow up", "that concludes the interview",
                      "get back to you", "let you know", "hear from us",   // "We will get back to you soon." (Windows round 30)
                      "this concludes the interview", "that wraps up the interview",
                      "this wraps up the interview"]
        let strongEnd = lastEnd(ofPhrases: strong, in: t)
        if strongEnd >= 0, !requestFollows(t, after: strongEnd),
           ns.range(of: "?", options: [], range: NSRange(location: strongEnd, length: ns.length - strongEnd)).location == NSNotFound {
            return true
        }

        // Windows round 23: these went to the model as general questions and came back empty 2 times in 6. A bare "that's it"
        // is a confirmation ("Yes, that's it, exactly"), so it counts only with "from my side/end".
        if let done = t.rxMatch(mySideDone) {
            let after = ns.substring(from: done.end)
            let said = ns.substring(with: NSRange(location: done.start, length: done.end - done.start))
            // A bare "that's all" is a sign-off only at the end of the turn ("That's all good. Give me an example of a conflict"
            // was answered with the goodbye mid-interview; review 2026-12-02). With "from my side" it may be followed by thanks.
            let bare = !said.contains(" my ") && !said.contains("questions") && !said.contains("i had") && !said.contains("i have")
                && !said.contains("done for")
            let leftover = after.rxReplace(#"\b(?:i had|i have|that i had|i wanted to ask|i wanted to know|i needed|for me|from (?:our|my) (?:side|end)|thank you|thanks|so much|very much|for (?:your|the) time|for today|for now|sir|madam|ma'am|guys|everyone|okay|ok)\b"#, "")
                .trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
            // Whole words, so "know" is not "now" (review 2026-12-02).
            let movesOn = after.contains("?") || after.rxHas(#"\b(?:now|next|move on|let'?s|coding|tell me|give me|share|talk about|walk me|can you|could you|so(?! much)|but)\b"#)
            if !(bare && !leftover.isEmpty) && !movesOn && !requestFollows(t, after: done.end) { return true }
        }

        let thanksAt = max(ns.range(of: "thank you", options: .backwards).location == NSNotFound ? -1 : ns.range(of: "thank you", options: .backwards).location,
                           ns.range(of: "thanks", options: .backwards).location == NSNotFound ? -1 : ns.range(of: "thanks", options: .backwards).location)
        guard thanksAt >= 0 else { return false }
        let tail = ns.substring(from: thanksAt)
        let signOff = ["taking the time", "for your time", "speaking with me", "speaking with us",
                       "meeting with me", "meeting with us", "joining us today",
                       "talking with me", "talking with us"]
        guard signOff.contains(where: { tail.contains($0) }) else { return false }
        if tail.contains("?") || tail.rxHas(requestCue) { return false }
        let carriesOn = ["start", "begin", "move on", "next question", "next round",
                         "next one", "now ", "go ahead", "welcome", "introduce",
                         "background", "coding", "anything", "any final", "thoughts"]
        return !carriesOn.contains(where: { tail.contains($0) })
    }

    private static let candidateQuestionFollowUp =
        #"^(?:(?:ok|okay|sure|great|cool|alright|all right|perfect|good|yeah|yes|so|and|right|got it)[,.!]?\s+)*"#
        + #"(?:anything else|anything more|something else|is that all|is there anything else"#
        + #"|anything else i can (?:answer|help|clarify|tell)[^?.!]*"#
        + #"|did that help|does that help|was that clear|was that helpful|does that make sense|that make sense|did that make sense)"#
        + #"(?:\s+(?:for you|you want to know|you'd like to know|at all|then))?\s*[?.!]*\s*$"#

    static func isCandidateQuestionFollowUp(_ question: String) -> Bool {
        normalizedTurn(question).rxHas(candidateQuestionFollowUp)
    }

    private var priorCandidateQuestionInvitations: Int {
        history.filter { Self.isCandidateQuestionInvitation($0.q) }.count
    }

    private var priorClosingTurns: Int {
        history.filter { Self.isCandidateQuestionInvitation($0.q) || Self.isCandidateQuestionFollowUp($0.q) }.count
    }

    /// A short, human reply to a repeat invitation or a sign-off, or nil when the turn should go to the model.
    func closingResponse(to question: String) -> String? {
        let followUp = priorCandidateQuestionInvitations > 0 && Self.isCandidateQuestionFollowUp(question)
        if Self.isCandidateQuestionInvitation(question) || followUp {
            guard priorCandidateQuestionInvitations > 0 else { return nil }
            let checkingItHelped = question.lowercased().rxHas(
                #"\b(help|helpful|clear|make sense|answer your question|cover your question|level of detail|go deeper|more detail)\b"#)
            let prior = priorClosingTurns
            if checkingItHelped {
                return prior <= 1
                    ? "Yes, that was really helpful, thank you. That covers my questions."
                    : "Yes, it did, thank you. That's everything from me."
            }
            switch prior {
            case ...1: return "That answered what I wanted to know, thank you. I think that covers my questions."
            case 2:    return "No, I'm all set. Thank you for walking me through it."
            default:   return "No, that's everything from me. Thanks again for your time."
            }
        }
        guard Self.isInterviewEndStatement(question) else { return nil }
        return "Thank you for your time. I enjoyed learning more about the role and the team."
    }

    // MARK: - Spoken lead-ins and stutters (Windows DropSpokenLeadIn, overnight rounds 2 and 31)

    /// What may follow a lead-in word without a pause: the question itself, or another lead-in.
    private static let leadInFollower =
        #"(?:what|what's|whats|how|why|when|where|who|whom|which|whose|is|are|was|were|do|does|did|can|could|would|will|should|"# +
        #"have|has|tell|explain|describe|define|compare|walk|give|share|write|implement|code|solve|design|build|create|list|name|"# +
        #"talk|let's|lets|let|i'd|i|you|your|we|please|in|on|for|from|about|if|so|now|okay|ok|alright|all|well|right|yeah|yes|yep|"# +
        #"basically|actually|sure|perfect|great|thank|thanks|next|moving|my|the|here|quick|hmm|hm|um|uh|and|but|also|then)"#

    private static let leadInPattern =
        #"^(?:thank you (?:so much |very much )?for (?:that|sharing that|explaining that|your answer|the answer)|"# +
        #"thanks (?:so much |a lot )?for (?:that|sharing that|explaining that|your answer|the answer)|"# +
        #"so|now|okay|ok|alright|all right|um|uh|hmm|hm|well|right|yeah|yes(?![\s,]+or\b)|yep|basically|actually|i mean|"# +
        #"sure|perfect|great|thank you(?! (?:so much |very much )?for\b)|thanks(?! (?:so much |a lot )?for\b)|next question is|next question|the next one is|next one is|next one|"# +
        #"moving on|my next question is|the next question is|my first question is|my question is|the question is|"# +
        #"here'?s my question|here is my question|let me ask you this|let me ask you|i want to ask you|"# +
        #"i have a question|quick question)"# +
        #"(?:\s*[,.:!?]+\s*|\s+(?="# + leadInFollower + #"\b)|\s*$)"#

    /// "So what is Java?", "Next one is, what is a deadlock?", "Let me ask you this: what is CAP theorem?", "What's what's the
    /// time complexity": the lead-in, hesitation sounds and a word said twice go, so the rules below see the question itself.
    /// A lead-in word goes only with a pause after it or straight before another lead-in or the question ("Right join versus
    /// left join" keeps its "Right"). Joining words ("and", "also", "but") stay: continuation merging reads them.
    static func dropSpokenLeadIn(_ question: String) -> String {
        let q = question
        var stripped = q.rxReplace(#"(?<![\p{L}'-])(?:uh|um|uhm|erm)(?![\p{L}'-])[,]?\s*"#, "", .caseInsensitive)
        stripped = stripped.rxReplace(#"\b([\p{L}']+)(?:[\s,]+\1\b)+"#, "$1", .caseInsensitive)
        stripped = stripped.rxReplace(#"\s+([,.?!])"#, "$1").trimmedWS
        var prev: String
        repeat {
            prev = stripped
            stripped = stripped.rxReplace(leadInPattern, "", .caseInsensitive).trimmedWS
            // "Next," and "Like," only with their comma: "Next week, can you start?" keeps its "Next".
            stripped = stripped.rxReplace(#"^(?:next|like)[,:]\s*"#, "", .caseInsensitive).trimmedWS
        } while stripped != prev && !stripped.isEmpty
        if stripped.rxWordCount < 2 { stripped = q }
        // A stray "I" from the room in front of a capitalised question word: "I Why do you want to work here?".
        stripped = stripped.rxReplace(#"^I[\s,.]+(?=(?:What|Why|How|When|Where|Who|Which|Can|Could|Would|Do|Does|Did|Is|Are|Have|Tell|Describe|Explain|Walk)\b)"#, "")
        stripped = stripped.rxReplace(#"^what'?s\b"#, "What is", .caseInsensitive)
        return stripped.isEmpty ? q : stripped.capitalizedFirst
    }

    /// "So", "Now", "Okay so", "Next question": how interviewers start a question, never the question itself.
    static func stripLeadingDiscourse(_ text: String) -> String {
        var t = text.trimmedWS
        var prev: String
        repeat {
            prev = t
            t = t.rxReplace(#"^(?:so|now|and|okay|ok|alright|all right|um|uh|well|then|right|next question|next one|moving on|my next question is|the next question is|let me ask you|i want to ask you)\b[\s,.:]*"#, "", .caseInsensitive).trimmedWS
        } while t != prev && !t.isEmpty
        return t
    }

    /// What an interviewer says after hearing an answer and before the next question: "Got it.", "Great, thanks for that."
    static func isAcknowledgement(_ segment: String) -> Bool {
        var t = segment.lowercased().rxReplace(#"[^\p{L}\p{N}' ]+"#, " ")
        t = t.rxReplace(#"\s+"#, " ").trimmedWS
        guard !t.isEmpty else { return false }
        return t.rxHas(#"^(?:(?:ok(?:ay)?|alright|all right|great|perfect|awesome|cool|nice|good|very good|excellent|wonderful|sure|right|got it|understood|interesting|fair enough|i see|sounds good|that sounds good|makes sense|that makes sense|thanks|thank you|thanks so much|thank you so much|wow|yeah|yes|mm hmm|uh huh|hmm|(?:that's|that is) (?:great|good|helpful|really helpful|very helpful|really good|interesting|really interesting|fair|perfect|awesome|clear)|(?:that was|that's been) (?:great|helpful|really helpful|very helpful|a great answer|a good answer))(?: for (?:that|sharing(?: that)?|explaining(?: that)?|the answer|your answer))?(?: |$))+$"#)
    }

    // MARK: - Question Classification

    func classifyQuestion(_ q: String) -> (type: QuestionType, isDrillDown: Bool) {
        return (detectType(q), isDrillDown(q))
    }

    static func isWorkAuthorizationQuestion(_ q: String) -> Bool {
        q.rxHas(#"\b(stem opt|opt|cpt|ead|h-?1-?b|h 1 b|cap[- ]gap|cap extension|green card|i-?20|i-?983|sponsor(?:ship)?|visa|work authori[sz]ation|authori[sz]ed to work)\b"#, .caseInsensitive)
    }

    /// "Do you have any other offers?", "Any offers in hand?", "Are you interviewing anywhere else?" (Windows round 41).
    static func isOffersQuestion(_ question: String) -> Bool {
        question.rxHas(#"\b(?:other|any|competing|multiple|more)\s+(?:job\s+)?offers?\b|\boffers?\s+in\s+hand\b|\bholding\s+(?:any\s+)?offers?\b|\binterviewing\s+(?:anywhere|elsewhere|with\s+(?:any\s+)?other|at\s+other)\b|\bother\s+interviews\b|\b(?:process|processes|interviews?|talks|conversations)\s+(?:with|at)\s+(?:any\s+)?other\s+(?:companies|firms|organi[sz]ations)\b|\b(?:exploring|considering|looking\s+at)\s+other\s+(?:opportunities|roles|offers|companies)\b|\bin\s+(?:final|last)\s+rounds?\s+(?:with|at|elsewhere)\b"#, .caseInsensitive)
    }

    static func truncate(_ value: String, _ maxChars: Int) -> String {
        value.utf16Length <= maxChars ? value : value.utf16Prefix(maxChars) + "\n[truncated]"
    }

    // MARK: - Screening answers decided in code (Windows rounds 9, 21, 22, 39, 41, 42)

    /// What a "notice period" or "when can you start" answer may say. Decided here, not by the model: the old example "I can
    /// give two weeks notice" was copied into 3 of 4 answers for a candidate who never said (Windows overnight round 9).
    static func availabilityReminder(noticePeriod: String, canStart: String) -> String {
        var known: [String] = []
        let n = noticePeriod.trimmedWS.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        let s = canStart.trimmedWS.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        if !n.isEmpty { known.append(noticeSentence(n)) }
        if !s.isEmpty { known.append(startSentence(s)) }
        if !known.isEmpty {
            let said = known.joined(separator: ", and ").capitalizedFirst + "."
            return "1 short sentence spoken by the candidate, built on this: \"\(said)\" Smooth the wording so it sounds natural, but never change, round or add to what it says. Asked whether it can be shortened, negotiated or bought out, answer only from what it says; if it does not say, say you can check that with your current employer. Asked to start sooner than that allows (\"in 30 days\", \"next week\"), never refuse flatly: give it, then say you can check with your current employer whether it can be shortened."
        }
        return "1 short, natural sentence. The candidate has not said their notice period or start date, so never state one, not even a common one: say you will confirm your exact notice period and that you are happy to agree a start date. Never write a placeholder in brackets."
    }

    /// What the candidate says about other offers (Windows round 41).
    static func offersReminder(_ offers: String) -> String {
        let given = offers.trimmedWS
        let said: String
        switch given.lowercased() {
        case "no other offers": said = "I don't have any other offers right now"
        case "have an offer in hand": said = "I do have an offer in hand"
        case "in final rounds elsewhere": said = "I'm in final rounds with another company"
        case "prefer not to say": said = "I'd rather keep my other conversations private for now"
        case "", "not specified": said = ""
        default: said = "About other offers, " + truncate(given.trimmingCharacters(in: CharacterSet(charactersIn: ".")), 60)
        }
        if !said.isEmpty {
            return "1 short sentence spoken by the candidate, built on this: \"\(said).\" Smooth the wording so it sounds natural, but never change or add to what it says: never say whether there are other offers when it does not, and never name a company, a number of offers, a salary or a deadline."
        }
        return "1 short sentence. The candidate has not said whether they have other offers or interviews, so never claim either: say that this role is the one you are most interested in right now, and nothing about other offers or interviews. Never write a placeholder in brackets."
    }

    // The setup panel's own choices, each as the sentence a person says (Windows round 39).
    private static func noticeSentence(_ notice: String) -> String {
        switch notice.lowercased() {
        case "serving notice": return "I am currently serving my notice period"
        case "immediate joiner", "immediate", "immediately": return "I can join immediately"
        case "notice period negotiable", "negotiable": return "my notice period is negotiable"
        default: return "my notice period is " + truncate(notice, 40)
        }
    }

    private static func startSentence(_ start: String) -> String {
        let lower = start.lowercased()
        if lower == "flexible" { return "my start date is flexible" }
        if lower == "immediately" { return "I can start immediately" }
        if lower.rxHas(#"^\d+\s+(?:days?|weeks?|months?)$"#) { return "I can start in " + start }
        // The Mac setup panel says "In 1 week", "In 2 months".
        if lower.rxHas(#"^in\s+\d+\s+(?:days?|weeks?|months?)$"#) { return "I can start " + lower }
        return "I can start " + truncate(start, 40)
    }

    /// The weakness answer, with the kind chosen here from the candidate's own facts (Windows 2026-11-29 and 11-30): an
    /// example in the prompt is copied, so the model gets one kind only, the same for one person every time.
    static func weaknessReminder(resumeFacts: String) -> String {
        let basis = resumeFacts.utf16Length > 300 ? resumeFacts.utf16Prefix(300) : resumeFacts
        let kind = weaknessKinds[stableIndex(basis, weaknessKinds.count)]
        return "One short spoken paragraph, 60 to 90 words, said the way a person admits something real. The weakness to admit: \(kind). Name it in the first sentence, in plain words that fit this candidate's own work. Never perfectionism in any form (spending too long, double-checking, digging too deep, polishing, caring too much about detail or quality) and never working too hard: interviewers hear those as dodging the question. Say what it cost, in general terms, then the one habit you use now to keep it in check. Do not open with \"Honestly\" or \"I sometimes\". No invented events, timeframes, counts, feedback or results."
    }

    static let weaknessKinds = [
        "a skill in this candidate's own field, next to their own work, that the verified facts show little of and that this role does not depend on; name the skill, and never programming or software unless the facts show the candidate writes software",
        "raising a problem, or asking for help, later than they should",
        "taking on more work than they can finish well, because they find it hard to say no",
        "estimating how long their work will take; they tend to guess too low",
        "leaving notes and documentation until the end, so others wait on them",
        "a skill in this candidate's own field, next to their own work, that the verified facts show little of and that this role does not depend on; name the skill, and never programming or software unless the facts show the candidate writes software",
    ]

    /// The same number for the same text on every computer, Windows included (FNV-1a over UTF-16 units, as Windows).
    static func stableIndex(_ text: String, _ count: Int) -> Int {
        var h: UInt32 = 2166136261
        for c in text.trimmingCharacters(in: .whitespacesAndNewlines).utf16 { h ^= UInt32(c); h = h &* 16777619 }
        return Int(h % UInt32(max(1, count)))
    }

    /// A relocation answer from the candidate's own location preference (Windows rounds 22 and 42).
    static func relocationReminder(_ workLocation: String) -> String {
        if workLocation.trimmedWS.isEmpty {
            return "1 short sentence. The candidate has not said whether they would relocate, so never say yes or no: start with saying you are open to talking about location and happy to discuss the details. Never write a placeholder in brackets."
        }
        return "1 short sentence from the candidate's own location preference: \"\(truncate(workLocation.trimmedWS, 60))\". If the place asked about is in it, say yes. If it is not, never say yes: say what you are looking for and that you are open to discussing it for the right role."
    }

    /// What a work authorization or visa answer may say, decided here (Windows rounds 21 and 42).
    static func workAuthorizationReminder(_ workAuth: String, resumeFacts: String) -> String {
        let common = "Never explain immigration rules, timelines, grace periods or eligibility. Never mention a profile, facts or information you were given: this is spoken by the candidate about themselves."
        if !workAuth.trimmedWS.isEmpty {
            let said = workStatusSentence(workAuth.trimmedWS)
            if !said.isEmpty {
                return "1 short sentence spoken by the candidate, built on this: \"\(said).\" Smooth the wording so it sounds natural, but never change or add to what it says: never say whether they need sponsorship unless it does. " + common
            }
            return "1-2 short, plain sentences built on the candidate's own work status: \"\(truncate(workAuth.trimmedWS, 60))\". Say that and, only if it says so, whether they need sponsorship. Never change or add to it. " + common
        }
        if resumeFacts.rxHas(#"\b(?:stem opt|opt|cpt|h-?1b|h-?4|l-?1|f-?1|tn visa|ead|green card|permanent resident|citizen(?:ship)?|work permit|authori[sz]ed to work|sponsorship|visa)\b"#, .caseInsensitive) {
            return "1-2 short, plain sentences. Say only the work status the verified facts state, and whether they need sponsorship only if the facts say so. " + common
        }
        return "1 short sentence. The candidate has not said their work status, so never name any visa, permit or status and never say whether they need sponsorship: say you can share your work authorization details with HR, and nothing more about it. Never write a placeholder in brackets. " + common
    }

    private static func workStatusSentence(_ choice: String) -> String {
        switch choice.lowercased() {
        case "us citizen": return "I'm a US citizen, so I don't need sponsorship"
        case "green card": return "I have a green card, so I don't need sponsorship"
        case "h1b": return "I'm on an H1B"
        case "h4 ead": return "I have an H4 EAD"
        case "opt": return "I'm on OPT"
        case "cpt": return "I'm on CPT"
        case "tn visa", "tn": return "I'm on a TN visa"
        case "l2 ead": return "I have an L2 EAD"
        case "authorized, no sponsorship needed", "no sponsorship needed": return "I'm authorized to work here and don't need sponsorship"
        case "will need sponsorship": return "I will need sponsorship"
        case "prefer not to answer": return "I'd prefer to share my work authorization details with HR"
        default: return ""
        }
    }

    // MARK: - Question shapes (Windows PromptBuilder, rounds 12 to 127)

    private static let selfImprovement = #"\b(?:areas?|skills?|something|one thing|aspects?)\b.*\b(?:improv\w*|working on)\b"#
    private static let aboutTheWork = #"\b(?:system|code|codebase|product|process|architecture|app|application|service|team|company|pipeline|design|project)\b"#

    private static let storyRequest =
        #"\b(?:describe|tell me about|talk about|share|walk me through) (?:a|an|one|the) (?:time|situation|occasion|instance|moment|"# +
        #"(?:challenging|difficult|tough|hard|stressful|complex|failed) (?:project|situation|task|problem|bug|decision|time|period|"# +
        #"hire|hiring|candidate|client|customer|deal|sale|account|case|negotiation|escalation|stakeholder|student|patient)|"# +
        #"conflict|disagreement|failure|mistake|setback)\b|\bdescribe a time\b|"# +
        #"\b(?:tell me about|describe|talk about|share) the (?:most |biggest |hardest |toughest )(?:\w+ )?(?:bug|problem|project|challenge|decision|mistake|issue)\b|"# +
        // Windows 2026-12-10, live model: "What is the most challenging project you have worked on?" was technical, whose
        // format asks for "one example or trade-off", and every run invented one.
        #"\b(?:what|which)(?: is| was|'s|\u2019s| has been| would be) (?:the |your )?(?:most |biggest |hardest |toughest )(?:\w+ )?"# +
        #"(?:bug|problem|project|challenge|issue|task|work)s? (?:that )?(?:you|u|you've|you\u2019ve|you have) "# +
        #"(?:\w+ ){0,2}(?:worked on|faced|solved|fixed|handled|done|built|tackled|dealt with|had)\b|"# +
        #"\bgive (?:me |us )?an example (?:of|when|where)\b|"# +
        #"\b(?:greatest|biggest|proudest|best) (?:achievement|accomplishment)\b|\bwhat are (?:you|u) (?:most )?proud of\b|"# +
        #"\b(?:most difficult|hardest|toughest|biggest|most important) (?:decision|call|choice) (?:you|u) (?:have |'ve |ever )*(?:made|had to make|took|taken)\b|"# +
        #"\b(?:project|work|thing|achievement|accomplishment|feature|system)s? (?:that )?(?:you are|you're|you were|u are) (?:most |really |particularly |very )?proud of\b|"# +
        #"\b(?:what|which) (?:\w+ ){0,2}(?:project|work|thing|achievement|accomplishment|feature|system|moment)s? (?:are|r|were) (?:you|u) "# +
        #"(?:most |really |particularly |very )?(?:proud|proudest) of\b|\bproudest (?:project|work|moment|achievement|accomplishment|day)\b"#

    private static let pointsAtTheCode =
        #"\b(?:it|that|this|them|the (?:code|solution|function|method|loop|array|list|string|query|input|approach)|o\(|complexity|space|recursive\w*|iterative\w*|duplicates?|sorted|negative|empty|edge cases?|python|java|javascript|typescript|c\+\+|go|sql|faster|quicker|in[- ]place|memory|error handling|tests?)\b|o\("#

    private static let codeChangeRequest =
        #"^(?:(?:so|and|okay|ok|now|alright|great|good|nice|right|cool)\W+)*(?!(?:do|did|does|are|is|have|has|were|was) (?:you|u)\b)"# +
        #"(?:(?:can|could|would|will) (?:you|u) (?:(?:please|just|also|now|quickly) )*)?"# +
        #"(?:(?:optimi[sz]e|improve|make|do|solve|write|rewrite|redo|implement|handle|add|change|modify|convert|refactor|reduce|speed up|fix|extend|update|use|try|return|support)\b|what if\b|how about (?:doing|using|without|in)\b)"#

    private static let followUpLead = #"^(?:(?:and|so|okay|ok|right|alright|hmm|got it)[,\s]+)*"#

    /// "start by telling me" is a request to tell (Windows round 54).
    private static let gerundRequests: [String: String] = [
        "telling": "tell", "walking": "walk", "explaining": "explain", "describing": "describe", "giving": "give",
        "introducing": "introduce", "sharing": "share", "writing": "write", "talking": "talk", "coding": "code",
        "implementing": "implement", "defining": "define", "comparing": "compare", "solving": "solve",
    ]

    /// "Why are you leaving your current job?", "Why are you looking for a change?", "Reason for leaving?" (Windows round 52).
    static let leavingQuestion =
        #"\bwhy (?:are|r) (?:you|u) (?:leaving|quitting|looking (?:for a (?:change|new (?:job|role))|to (?:leave|switch|change|move)))\b|"# +
        #"\bwhy (?:do|did|would) (?:you|u) (?:want to )?(?:leave|switch|change|quit|resign|move)\b(?! (?:to|into) (?:this|our|us)\b)|"# +
        #"\breasons? (?:for|behind) (?:leaving|the (?:job )?change|changing|switching|job change|the switch|resigning)\b|"# +
        #"\bwhy (?:the|a|this) (?:job |career )?(?:change|switch)\b|\bwhy (?:are you )?(?:switching|changing) (?:jobs?|companies|roles?|organi[sz]ations?)\b"#

    /// A short follow-up on the answer just given (Windows round 45), for Auto as well (round 46).
    static func isShortFollowUp(_ text: String) -> Bool {
        let t = text.lowercased().trimmedWS
        return (t.rxHas(shortFollowUpAlone) || t.rxHas(shortFollowUpAbout)) && t.rxWordCount <= 9
    }

    private static let shortFollowUpAlone =
        followUpLead + #"(?:why|why is that|why not|why so|how|how so|how exactly|how come|what else|anything else|pros and cons|which is better)\s*[?.!]*$"#

    private static let shortFollowUpAbout =
        followUpLead + #"(?:(?:any|an|one|another) example|for example|(?:can|could) you give (?:me |us )?(?:an |one |a quick )?example|"# +
        #"give (?:me |us )?an example|(?:the |any |what are the |what's the |what is the )?(?:downsides?|drawbacks?|trade-?offs?|cons|"# +
        #"disadvantages?|limitations?)|which one(?: would you (?:pick|choose|use|prefer|go with))?|"# +
        #"when would(?:n't| not)? you (?:not )?use (?:it|that|them|this))\b[^?.!]{0,30}[?.!]*$"#

    private static let walkThroughBackground =
        #"\bwalk me through (?:yourself\b|(?:your|ur) (?:\w+ ){0,2}(?:resume|cv|background|experience|career|journey|profile|bio)\b(?! (?:with|in|on|using|of|at)\b))"#

    private static let pastEventStory =
        #"\bhow did (?:you|u) (?:handle|deal with|manage|resolve|fix|approach|respond to|react to|overcome|cope with|get through|tackle|navigate)\b"# +
        #"[^?.]{0,40}\b(?:outage|incident|failure|conflict|disagreement|deadline|pressure|crisis|mistake|setback|escalation|challenge|"# +
        #"criticism|complaint|difficult|tough|angry|unhappy|upset|production (?:issue|bug|problem))"#

    private static let workHabitQuestion =
        #"\bhow do (?:you|u) (?:handle|deal with|manage|approach|respond to|react to|work through|resolve|do|conduct|run|give|receive|go about|prepare for)\b"# +
        #"[^?.]{0,30}\b(?:code reviews?|reviewing code|(?:pr|pull request) reviews?|on-?call|incidents?|outages?|"# +
        #"production (?:issues?|incidents?|bugs?|failures?)|tight deadlines?|competing|multiple (?:tasks|projects|priorities|deadlines)|"# +
        #"workload|(?:changing|unclear|vague) requirements|requirements? changes?|scope creep)\b"#

    /// Words that mark a Hinglish question (Windows rounds 36, 91, 107, 118, 119).
    static let hinglishMarker =
        #"\b(?:kya|kia|hai|hain|mein|batao|bataiye|bataye|bolo|boliye|karo|kariye|kijiye|karein|likho|likhiye|aap|aapka|aapki|aapke|"# +
        #"aapne|aapko|apne|apna|apni|apka|apki|apke|kyun|kyon|kyu|humare|hamare|sakte|kaise|kab|koi|kuch|samjhao|samjhaiye|"# +
        #"kaunsa|konsa|kaunse|konse|liye|karte|kiya|aata|aati|"# +
        #"kitna|kitne|kitni|laga|lage|lagi|usme|isme|hue|hua|"# +
        #"kaunsi|konsi|karoge|karenge|"# +
        #"chalega|padega|loge|sakoge)\b"#

    static func isHinglish(_ text: String) -> Bool { text.rxHas(hinglishMarker, .caseInsensitive) }

    private static let hinglishTell = #"(?:kuch\s+)?(?:batao|bataiye|bataye|batayein|batayiye|bolo|boliye|samjhao|samjhaiye|explain karo|share karo|share kijiye)"#
    private static let hinglishIs = #"(?:hai|hain|he|hota hai|hoti hai|hote hain|hote hai|hota he)"#

    private static func hinglishYour(_ x: String) -> String {
        x.rxReplace(#"\b(?:aapka|aapki|aapke|apka|apki|apke|apna|apni|apne|tumhara|tumhari|tumhare)\b"#, "your")
            .rxReplace(#"\bsabse (?:badi|bada|bade)\b"#, "biggest")
            .rxReplace(#"\bsabse (?:mushkil|kathin|tough)\b"#, "hardest")
            .rxReplace(#"\bsabse (?:acchi|achhi|accha|achha|acche|achhe)\b"#, "best").trimmedWS
    }

    /// "Java mein polymorphism" is polymorphism in Java; "Kafka ka use" is the use of Kafka.
    private static func hinglishTopic(_ x0: String) -> String {
        var x = hinglishYour(x0)
        if let inLang = x.rxMatch(#"^(.+?)\s+(?:mein|me|main)\s+(.+)$"#) { x = inLang.g(2) + " in " + inLang.g(1) }
        if let of = x.rxMatch(#"^(.+?)\s+(?:ka|ki|ke)\s+(.+)$"#) { x = "the " + of.g(2) + " of " + of.g(1) }
        return x.trimmedWS
    }

    /// The English question a Hinglish one asks, for choosing the kind of answer only; what is sent to the model is untouched
    /// (Windows round 36 onward). Text with no Hinglish word, or a shape not listed here, comes back unchanged.
    static func hinglishForType(_ question: String) -> String {
        let original = question
        if original.trimmedWS.isEmpty || !isHinglish(original) { return original }
        var s = original.trimmedWS.lowercased().rxReplace(#"[\s?.!]+$"#, "")
        s = s.rxReplace(#"^(?:(?:acha|accha|achha|achchha|ok|okay|so|to|toh|chalo|haan|han|ji|hmm|ab|now|good|great|nice|perfect|right|fine|theek hai|thik hai|theek|thik|sahi hai|sahi|bahut badhiya|badhiya|bahut accha|next question|agla sawal|agla question)(?:\s+ji)?[,.!:;\s]+)+"#, "")
        s = s.rxReplace(#"^(?:(?:ab|to|toh)\s+)?(?:ye|yeh)\s+(?:batao|bataiye)[,:\s]+(?=\S)"#, "")

        if s.rxHas(#"\b(?:koi|kuch)\s+(?:questions?|sawal|sawaal|query|queries|doubts?)\b|\bkuch\s+(?:puchna|poochna|pochna)\b"#) {
            return "Do you have any questions for us?"
        }
        if let diff = s.rxMatch(#"^(.+?)\s+(?:aur|and|or)\s+(.+?)\s+(?:mein|me|main|ka|ke|ki)\s+(?:kya\s+)?(?:difference|antar|fark|farak)\b"#) {
            return "What is the difference between \(diff.g(1)) and \(diff.g(2))?"
        }
        if s.rxHas(#"\bkitna\s+(?:time|samay|waqt|der)\s+(?:laga|lagaa|lage|lagi)\b|\bkitne\s+(?:din|ghante|hours|days|mahine|months|weeks|hafte)\s+(?:lage|laga|lagi)\b"#) {
            return "How long did it take?"
        }
        if s.rxHas(#"^(?:(?:aapki|aapke|apki|apke|your)\s+)?(?:team|group)\s+(?:mein|me|main)\s+kitne\s+(?:log|logon|members|engineers|people|bande|developers)\s+(?:the|thay|hain|hai|tha)$"#) {
            return "How many people were in the team?"
        }
        if s.rxHas(#"^(?:(?:aapne|apne|tumne)\s+)?(?:(?:use|isse|ise|usko|isko|issue|problem|bug)\s+(?:ko\s+)?)?kaise\s+(?:fix|solve|resolve|theek|thik)\s+(?:kiya|kia|kare|kari|kiye)\b"#) {
            return "How did you fix it?"
        }
        if let affected = s.rxMatch(#"^kitne\s+(?<x>[\w-]+(?:\s+[\w-]+)?)\s+(?:affect|affected|impact|impacted|prabhavit)\s+(?:hue|hua|huye|hui|the|tha)$"#) {
            return "How many \(affected.g("x")) were affected?"
        }
        let who = #"(?<who>manager|boss|team lead|lead|client|customer|supervisor|director|stakeholders?)"#
        if let whoSaid = s.rxMatch(#"^(?:(?:aapke|apke|your)\s+)?"# + who + #"\s+ne\s+kya\s+(?:bola|kaha|bole|kahe|boli|kahi)$"#) {
            return "What did your \(whoSaid.g("who")) say?"
        }
        if let whoReacted = s.rxMatch(#"^(?:(?:aapke|apke|your)\s+)?"# + who + #"\s+(?:(?:ka|ki|ke)\s+(?:reaction|response)\s+kya\s+(?:tha|thi|raha)|ne\s+kaise\s+react\s+(?:kiya|kia))$"#) {
            return "How did your \(whoReacted.g("who")) react?"
        }
        if s.rxHas(#"^(?:result|outcome|nateeja|natija)\s+kya\s+(?:tha|thi|raha|rahi|hua)$"#) { return "What was the result?" }
        if s.rxHas(#"^(?:phir|fir|uske baad|us ke baad|iske baad)\s+kya\s+(?:hua|huaa)$"#) { return "What happened next?" }
        if let impact = s.rxMatch(#"^(?<who>customers?|users?|clients?|business|team)\s+(?:pe|par|ko|par)\s+kya\s+(?:impact|asar|effect)\s+(?:hua|pada|tha|hui)$"#) {
            return "What was the impact on the \(impact.g("who"))?"
        }
        if s.rxHas(#"\b(?:dobara|phir se|fir se|aage se)\b.*\b(?:na ho|nahi ho|naa ho)\b.*\bkya\s+(?:kiya|kia|kiye)$"#) {
            return "How did you prevent it from happening again?"
        }
        if s.rxHas(#"\b(?:hamari|humari|hamare|humare|is|iss|our)\s+(?:company|organi[sz]ation|firm|kampani)\s+(?:ke|ki)\s+(?:baare|bare)\s+(?:mein|me|main)\s+(?:aap(?:ko)?\s+)?(?:kya|kitna)\s+(?:pata|jaante|jante|maloom|malum)"#) {
            return "What do you know about our company?"
        }
        if let workIn = s.rxMatch(#"^(?:aap\s+|tum\s+)?(.+?)\s+(?:mein|me|main)\s+kaise\s+kaam\s+kar(?:te|ti)\s+(?:ho|hain|hai)\b"#) {
            let x = workIn.g(1)
            if x.rxHas(#"\b(?:pressure|stress|deadline|deadlines)\b"#) { return "How do you work under \(hinglishTopic(x))?" }
            let topic = hinglishTopic(x)
            let article = topic.rxHas(#"^(?:team|group|startup|small team|big team|large team|remote team|new team)$"#) ? "a " : ""
            return "How do you work in \(article)\(topic)?"
        }
        if let practice = s.rxMatch(#"^(?:aap\s+|tum\s+)?(?:(?<where>production|prod|live)\s+(?:mein|me|main)\s+)?(?:(?:apni|apna|apne|aapki|aapka|aapke|tumhari|tumhara)\s+)?(?<x>[\w/-]+(?:\s+[\w/-]+){0,2}?)\s+kaise\s+(?<verb>deploy|test|monitor|version|release|build|debug|scale|secure|document|review|ship|maintain|log)\s+(?:karte|karti|karoge)\s+(?:ho|hain|hai)$"#) {
            return "How do you \(practice.g("verb")) your \(practice.g("x"))\(practice.group("where") != nil ? " in production" : "")?"
        }
        if let handle = s.rxMatch(#"^(.+?)(?:\s+(?:ko|se))?\s+kaise\s+(handle|manage|deal|approach|tackle|resolve|prioriti[sz]e)\s+(?:karte|karti|karoge|karogi|karenge|kar lete|kar leti)\b"#) {
            return "How do you \(handle.g(2) == "deal" ? "deal with" : handle.g(2)) \(hinglishTopic(handle.g(1)))?"
        }
        if let works = s.rxMatch(#"^(.+?)\s+kaise\s+(?:kaam\s+|work\s+)?(?:karta|karti|karte)\b"#) {
            return "How does \(hinglishTopic(works.g(1))) work?"
        }
        if s.rxHas(#"^(?:apne|aapke|apke|aap|khud)\s+(?:baare|bare)\s+(?:mein|me|main)\s+"# + hinglishTell + "$") { return "Tell me about yourself." }
        if s.rxHas(#"^(?:apna|apni|aapka|aapki)\s+(?:introduction|intro|parichay)\s+(?:do|dijiye|dein|deejiye|batao|bataiye)$"#) { return "Please give your introduction." }
        if let about = s.rxMatch(#"^(.+?)\s+(?:ke|ki|ka)\s+(?:baare|bare)\s+(?:mein|me|main)\s+"# + hinglishTell + "$") {
            return "Tell me about \(hinglishYour(about.g(1)).rxReplace(#"^(?:ek|koi)\s+"#, "a "))."
        }
        if let when = s.rxMatch(#"^(?:koi|ek)\s+(?:time|situation|example|waqt|baar)\s+(?:batao|bataiye|bataye|share karo)\s+jab\s+(.+)$"#) {
            return "Tell me about a time when \(when.g(1))."
        }
        if let story = s.rxMatch(#"^(?:koi|ek)\s+(.+?)\s+(?:situation|example|instance|incident|time|experience|waqt)\s+(?:batao|bataiye|bataye|share karo|share kijiye|boliye)\b"#) {
            return "Tell me about a time you faced a \(story.g(1)) situation."
        }
        if let explain = s.rxMatch(#"^(.+?)\s+(?:explain|describe|samjhao|samjhaiye)(?:\s+(?:karo|kariye|kijiye|kijie|karein|kar do|kar dijiye|karna))?$"#) {
            return "Explain \(hinglishYour(explain.g(1)))."
        }
        if let write = s.rxMatch(#"^(.+?)\s+(?:likho|likhiye|likh do|likh ke dikhao|likh kar dikhao|likhkar dikhao|code karo|implement karo)$"#) {
            return "Write " + write.g(1).rxReplace(#"\b(python|java|javascript|typescript|c\+\+|c#|sql|golang|go|kotlin|swift|ruby|rust|scala|php)\s+(?:mein|me|main)\b"#, "in $1") + "."
        }
        if s.rxHas(#"\bkab\s+(?:se\s+)?join\b|\bjoin\s+kab\b|\bjoining\s+kab\b"#) { return "When can you join?" }
        if s.rxHas(#"\b(?:kyun|kyon|kyu)\s+(?:hire|select|choose)\b|\b(?:hire|select)\s+(?:kyun|kyon|kyu)\b"#) { return "Why should we hire you?" }
        if s.rxHas(#"\b(?:kyun|kyon|kyu)\b"#) && s.rxHas(#"\b(?:chhod|chod|chhor)\w*|\b(?:change|switch|badal)\w*"#) { return "Why are you looking for a change?" }
        if s.rxHas(#"\b(?:kyun|kyon|kyu)\b"#) && s.rxHas(#"\b(?:role|company|job|position|team|naukri|organi[sz]ation|profile)\b"#) { return "Why do you want this role?" }
        if let moveTo = s.rxMatch(#"^(?:kya\s+)?(?:aap\s+|tum\s+)?(?<place>[a-z]+(?:\s+[a-z]+)?)\s+(?:shift|relocate|move)\s+(?:kar sakte|kar sakoge|kar loge|karoge|ho sakte|ho jaoge|ho sakoge)(?:\s+(?:ho|hain|hai))?$"#),
           !(moveTo.g("place") + " shift").rxHas(workCondition), !moveTo.g("place").rxHas(#"^(?:night|day|rotational|general)$"#) {
            return "Are you open to relocating to \(moveTo.g("place"))?"
        }
        if let condition = s.rxMatch(#"^(?:kya\s+)?(?:aap\s+|tum\s+)?(?<x>[\w/-]+(?:\s+[\w/-]+){0,2}?)(?:\s+(?:mein|me|main)\s+kaam)?\s+(?:kar sakte|kar sakoge|kar sakogi|kar loge|kar logi|karoge|karogi|kar paoge|kar lenge)(?:\s+(?:ho|hain|hai))?$"#),
           condition.g("x").rxHas(workCondition) {
            return "Are you okay with \(condition.g("x"))?"
        }
        if let mustDo = s.rxMatch(#"^(?<x>[\w/-]+(?:\s+[\w/-]+){0,2}?)\s+(?:rehna|karna|jaana|aana)\s+(?:padega|padta hai|hoga)[,\s]+(?:chalega|theek hai|thik hai|okay|ok)$"#),
           mustDo.g("x").rxHas(workCondition) {
            return "Are you okay with \(mustDo.g("x"))?"
        }
        if let choice = s.rxMatch(#"^(?<for>.+?)\s+ke\s+(?:liye|lie|liya)\s+(?:aap\s+|tum\s+)?(?:kaunsa|kaunsi|konsa|konsi|kaun sa|kaun si|kaunse|konse|kya)\s+(?:(?<what>[\w/.+#-]+(?:\s+[\w/.+#-]+)?)\s+)?use\s+(?:karoge|karogi|karenge|karna chahoge|karna chahenge|karna chahiye)$"#) {
            if let what = choice.group("what") { return "Which \(what) would you use for \(hinglishYour(choice.g("for")))?" }
            return "What would you use for \(hinglishYour(choice.g("for")))?"
        }
        if let best = s.rxMatch(#"^(?<for>.+?)\s+ke\s+(?:liye|lie|liya)\s+(?:kaunsa|kaunsi|konsa|konsi|kaun sa|kaun si|kaunse|konse)\s+(?<what>[\w/.+#-]+(?:\s+[\w/.+#-]+)?)\s+(?:best|sahi|accha|achha|better|theek)\s+(?:hai|hoga|rahega|hain)$"#) {
            return "Which \(best.g("what")) is best for \(hinglishYour(best.g("for")))?"
        }
        if let ownTool = s.rxMatch(#"^(?:(?<for>.+?)\s+ke\s+(?:liye|lie|liya)\s+)?(?:aap\s+|tum\s+)?(?:kaunsa|kaun sa|konsa|kon sa|kaunse|konse|kaun se|kon se|kya)\s+(?:(?<what>[\w/.+#-]+(?:\s+[\w/.+#-]+)?)\s+)?use\s+(?:karte|karti|kar rahe|kar rahi)\s+(?:ho|hain|hai|the)$"#),
           ownTool.group("for") != nil || ownTool.group("what") != nil {
            let forWhat = ownTool.group("for").map { " for " + hinglishYour($0) } ?? ""
            if let what = ownTool.group("what") { return "Which \(what) do you use\(forWhat)?" }
            return "What do you use\(forWhat)?"
        }
        if let whereUsed = s.rxMatch(#"^(?:kya\s+)?(?:aapne|apne|tumne|aap ne)?\s*(?<x>[\w/.+#-]+(?:\s+[\w/.+#-]+){0,2}?)\s+(?:kahan|kaha|kidhar|kis jagah|kis project mein)\s+(?:use|kaam)\s+(?:kiya|kia)(?:\s+(?:hai|he|h|hain))?$"#) {
            return "Where have you used \(whereUsed.g("x"))?"
        }
        if let usedSkill = s.rxMatch(#"^(?:kya\s+)?(?:aapne|apne|tumne|aap ne)?\s*(?<x>[\w/.+#-]+(?:\s+[\w/.+#-]+){0,2}?)(?:\s+(?:pe|par|mein|me|ke saath|ke sath|ke upar))?\s+(?:use|kaam)\s+(?:kiya|kia)(?:\s+(?:hai|he|h|hain))?$"#),
           !usedSkill.g("x").rxHas(#"^(?:kya|aap|aapne|kabhi|koi|kuch|ye|yeh|is|isko|isse|usko)$"#),
           !usedSkill.g("x").rxHas(#"\b(?:kahan|kaha|kidhar|kab|kaise|kyun|kyon|kyu|kitna|kitne|kitni|kaun|kaunsa|kis|kya)\b"#) {
            return "Have you used \(usedSkill.g("x"))?"
        }
        if let knowsSkill = s.rxMatch(#"^(?:kya\s+)?(?:aapko|apko|tumhe|tumko)\s+(?<x>[\w/.+#-]+(?:\s+[\w/.+#-]+){0,2}?)\s+(?:aata|aati|ata|ati|aate)(?:\s+(?:hai|he|h|hain))?$"#) {
            return "Do you know \(knowsSkill.g("x"))?"
        }
        if s.rxHas(#"^(?:(?:aapka|apka|aapko|your)\s+)?(?:total|overall|kul)\s+(?:kitne\s+(?:saal|varsh|years?)\s+(?:ka|ki)\s+)?(?:experience|exp|anubhav)\s+(?:kitna\s+)?(?:hai|he|h)$|^(?:(?:aapka|apka|aapko|your)\s+)?(?:total|overall|kul)\s+kitne\s+(?:saal|varsh|years?)\s+(?:ka|ki)\s+(?:experience|exp|anubhav)\s+(?:hai|he|h)$|^(?:aapko|apko|aapke paas)\s+kitne\s+(?:saal|varsh|years?)\s+(?:ka|ki)\s+(?:experience|exp|anubhav)\s+(?:hai|he|h)$"#) {
            return "How many years of experience do you have?"
        }
        if let expYears = s.rxMatch(#"^(?<x>[\w/.+#-]+(?:\s+[\w/.+#-]+){0,2}?)\s+(?:mein|me|main|pe|par|ke saath|ke sath)\s+(?:kitne\s+(?:saal|varsh|years?)\s+(?:ka|ki)|kitna)\s+(?:experience|exp|anubhav)\s+(?:hai|he|h)$"#),
           !expYears.g("x").rxHas(#"^(?:total|overall|kul|aapka|apka|aapko)$"#) {
            return "How many years of experience do you have in \(expYears.g("x"))?"
        }
        if let expSkill = s.rxMatch(#"^(?:kya\s+)?(?:aapko\s+|aapke paas\s+|apke paas\s+)?(?<x>[\w/.+#-]+(?:\s+[\w/.+#-]+){0,2}?)\s+(?:mein|me|main|ka|ki)\s+(?:koi\s+)?(?:experience|exp|anubhav)(?:\s+(?:hai|he|h))?$"#) {
            return "Do you have experience with \(expSkill.g("x"))?"
        }
        if s.rxHas(#"\b(?:koi|aur|dusra|doosra|dusre|doosre|other|any)\s+(?:(?:aur|dusra|doosra|other|job)\s+)?offers?\b|\boffers?\s+(?:in hand|haath mein|hath mein|hand mein)\b"#) {
            return "Do you have any other offers?"
        }
        if s.rxHas(#"^(?:kya|kia)\s+(?:aap|ap|aapne|apne|tum|tumne|aapko|apko)\b"#) && !s.rxHas(#"\b(?:bata|samjha|explain|describe|likh|dikha)\w*"#) {
            return "Are you able to do this?"
        }
        if let what = s.rxMatch(#"^(.+?)\s+(?:kya|kia)\s+"# + hinglishIs + "$") { return "What is \(hinglishTopic(what.g(1)))?" }
        // Any other sentence in front: judge the last one, which is the question (Windows round 38).
        let sentences = s.rxSplit(#"(?<=[.!?])\s+"#)
        if sentences.count > 1, let lastSentence = sentences.last {
            let last = hinglishForType(lastSentence)
            if last != lastSentence { return last }
        }
        return original
    }

    /// Whether the facts describe a fresher: no current job, so no notice period and no current pay (Windows round 60).
    static func factsSayFresher(_ facts: String) -> Bool {
        if facts.rxHas(#"\b(?:19|20)\d{2}\s*(?:-|–|—|to)\s*(?:present|now|current|till date|today)\b|\bcurrently (?:working|employed)\b"#, .caseInsensitive) { return false }
        return facts.rxHas(#"\bfreshers?\b|\brecent(?:ly)? (?:graduated|graduate|grad)\b|\bfresh graduate\b|\bentry[- ]level\b|\bno (?:prior |previous )?(?:work|professional|industry|full[- ]time) experience\b"#, .caseInsensitive)
    }

    /// No job now: a fresher, or every date range ended before this year with none running to the present (Windows round 63).
    static func factsSayNoCurrentJob(_ facts: String) -> Bool {
        if factsSayFresher(facts) { return true }
        if facts.rxHas(#"\bcurrently (?:working|employed)\b"#, .caseInsensitive) { return false }
        let ranges = facts.rxMatches(#"\b(?:19|20)\d{2}\s*(?:-|–|—|to)\s*((?:19|20)\d{2}|present|now|current|till date|today)\b"#, .caseInsensitive)
        if ranges.isEmpty { return false }
        var latest = 0
        for r in ranges {
            guard let end = Int(r.g(1)) else { return false }   // runs to the present
            latest = max(latest, end)
        }
        return latest < Calendar.current.component(.year, from: Date())
    }

    /// Windows round 76: the extra points under a question about the person stay on the person.
    private static let personalMoreToSay =
        "The MORE TO SAY lines stay on this question: what you could add about yourself if asked, such as what you want in your next team or what has shaped this view, never a technical topic, tool or system."

    private static let otherPersonsReaction =
        #"\bhow did (?:your |the |ur |my )?(?<who>manager|boss|lead|team ?lead|supervisor|client|customer|stakeholders?|product owner|director|cto|ceo|leadership|management) (?:react|respond|take it|take the news|handle it|feel)\b|"# +
        #"\bwhat did (?:your |the |ur )?(?<who2>manager|boss|lead|team ?lead|supervisor|client|customer|stakeholders?|director|cto|ceo) (?:say|think|tell)\b|"# +
        #"\bwhat was (?:your |the |ur )?(?<who3>manager|boss|lead|team ?lead|supervisor|client|customer|stakeholders?)(?:'s)? (?:reaction|response)\b"#

    /// True when the question does not ask how someone else reacted, or when the earlier answer or the facts say how they did
    /// (Windows round 58).
    func otherPersonsReactionGiven(_ question: String, facts: String) -> Bool {
        guard let m = Self.hinglishForType(question).rxMatch(Self.otherPersonsReaction, .caseInsensitive) else { return true }
        let earlier = (history.last?.a ?? "") + "\n" + facts
        let name = m.group("who") ?? m.group("who2") ?? m.group("who3") ?? ""
        let who = NSRegularExpression.escapedPattern(for: name).replacingOccurrences(of: " ", with: #"\s*"#)
        return earlier.rxHas(#"\b"# + who + #"s?\b[^.!?]{0,80}\b(?:said|says|told|asked|thanked|praised|reacted|responded|agreed|approved|appreciated|was (?:happy|pleased|upset|angry|concerned|worried|relieved|impressed)|felt)\b"#, .caseInsensitive)
    }

    /// Whether the facts name a job before the current one (Windows round 56).
    static func factsGiveEarlierRole(_ facts: String) -> Bool {
        if facts.rxHas(#"\b(?:previously|previous (?:role|job|company|employer|position)|earlier (?:role|job|company|position)|before (?:that|this|joining)|prior (?:to|role|job)|former|formerly|internship|interned)\b"#, .caseInsensitive) { return true }
        return facts.rxCount(#"\b(?:19|20)\d{2}\s*(?:-|–|—|to)\s*(?:(?:19|20)\d{2}|present|now|current|till date|today)\b"#, .caseInsensitive) >= 2
    }

    static let careerGapQuestion =
        #"\b(?:gap|career break|break in (?:your )?(?:career|employment|work)|time off)\b[^?.]{0,40}\b(?:resume|cv|career|employment|work|experience)\b|\b(?:resume|cv|career|employment)\b[^?.]{0,20}\bgap\b"#

    private static let personalQuestionShape =
        #"^what (?:is|are) your (?:[\w-]+ ){0,3}(?:style|hobbies|hobby|interests|passions?|goals?|values|motivations?|routine)\b|"# +
        #"^what (?:is|was) your (?:current |previous |last |present |highest |latest )?(?:company|employer|organi[sz]ation|designation|"# +
        #"title|qualification|degree|college|university|location|city|team size|(?:total |overall |work |relevant )?experience|background|"# +
        #"profile|domain|tech stack|skill ?set|skills|area of expertise|expertise)\b|"# +
        #"^how do (?:you|u) (?:prioriti[sz]e|keep (?:your skills|yourself|up)|stay (?:up to date|current|updated|motivated|organi[sz]ed)|"# +
        #"learn new|manage your time|balance|unwind|relax)\b"#

    /// The candidate's own figure: CSAT, AHT, targets, hiring ratios, a teacher's pass percentage (Windows rounds 61, 72, 73).
    static let personalMetric =
        #"\bwhat (?:is|was|are|were) (?:your|ur) (?:current |last |latest |average |monthly |quarterly |yearly |overall |personal |typical )?"# +
        #"(?:csat|nps|aht|fcr|kpis?|(?:quality|qa|csat|nps|performance|appraisal|customer satisfaction) (?:score|rating)|scores?|targets?|"# +
        #"target achievement|achievements? (?:against|vs) target|productivity|typing speed|wpm|sales(?: numbers?| figures?| targets?)?|revenue|"# +
        #"quota(?: attainment)?|conversion(?: rate)?|appraisal(?: rating)?|ratings?|utili[sz]ation|"# +
        #"(?:offer[- ]to[- ]join(?:ing)?|offer acceptance|joining|closure|selection|conversion|attrition|retention|hit|success|win) (?:ratio|rate))\b|"# +
        #"\bwhat (?:is|was) the (?:pass|success|placement|selection|conversion|retention|completion|attendance) (?:percentage|rate|ratio) of (?:your|ur) \w+"#

    /// The person's own outlook: passions, dream job, success, expectations, philosophy (Windows rounds 69 and 73).
    static let personalOutlook =
        #"\bwhat (?:are|r) (?:you|u) (?:most |really |truly )?passionate about\b|\bwhat (?:is|was) (?:your|ur) (?:dream (?:job|role|company)|ideal (?:job|role))\b|"# +
        #"\bhow do (?:you|u) (?:measure|define|see) success\b|\bwhat does success (?:mean|look like) (?:to|for) (?:you|u)\b|"# +
        #"\bwhat (?:are|is) (?:your|ur) expectations?\b|\bwhat (?:is|was) (?:your|ur) (?:\w+ )?philosophy\b"#

    private static let hobbiesQuestion = #"\b(?:hobbies|hobby|interests outside|free time|spare time|outside (?:of )?work|for fun)\b"#
    private static let feedbackReceivedQuestion =
        #"\bwhat (?:feedback|kind of feedback|praise) (?:have|did|do) (?:you|u) (?:receive|received|get|got|gotten)\b|\bfeedback (?:have you|did you|you have|you've) (?:received|got|gotten)\b|\bwhat did your (?:manager|boss|lead|team ?lead|supervisor) (?:say|tell)\b"#
    private static let describeYouQuestion =
        #"\bhow (?:would|will|do|does|might) (?:your |ur )?(?:manager|boss|lead|team ?lead|supervisor|colleagues?|co-?workers?|teammates?|peers?|team|friends?|reports?) (?:describe|see|rate|call|define)\b|\bwhat would (?:your |ur )?(?:manager|boss|lead|colleagues?|co-?workers?|teammates?|team|peers?) say about (?:you|u)\b"#
    private static let careerGoalsQuestion =
        #"\b(?:where do (?:you|u) see yourself|career (?:goals?|plans?|aspirations?|path)|(?:long|short)[- ]term (?:goals?|plans?)|(?:five|5|ten|10|three|3) years from now|future (?:goals?|plans?)|what do (?:you|u) want to (?:become|be|achieve))\b"#

    /// A question about the person stands on its own however short it is (Windows round 83).
    private func standsOnItsOwn(_ question: String) -> Bool {
        let e = Self.hinglishForType(question).lowercased()
        if e.rxHas(#"\b(?:you|u) (?:just )?(?:said|mentioned|told|stated)\b|\b(?:earlier|before|that|those|it)\b"#) { return false }
        switch detectType(question) {
        case .intro, .weakness, .whyRole, .salary, .availability, .interviewClosing, .candidateQuestions: return true
        default: break
        }
        return e.rxHas(Self.personalOutlook, .caseInsensitive) || e.rxHas(Self.leavingQuestion) || e.rxHas(Self.careerGapQuestion, .caseInsensitive)
            || e.rxHas(Self.hobbiesQuestion) || e.rxHas(Self.feedbackReceivedQuestion) || e.rxHas(Self.describeYouQuestion) || e.rxHas(Self.careerGoalsQuestion)
    }

    /// The skill a yes or no experience question asks about: "Have you worked with Docker?" gives "Docker" (Windows round 90).
    static func askedSkill(_ question: String) -> String {
        guard let m = question.rxMatch(#"\b(?:have (?:you|u) (?:ever )?(?:worked (?:with|on)|used|tried)|do (?:you|u) know|are (?:you|u) familiar with|do (?:you|u) have (?:any )?(?:experience|exposure|knowledge) (?:with|in|of|on)|any experience (?:with|in))\s+(?<x>[\w.#+/-]+(?: [\w.#+/-]+){0,3}?)(?:\s+(?:before|ever|at all|in production|at work|professionally))?\s*[?.!]*\s*$"#, .caseInsensitive) else { return "" }
        let x = m.g("x").trimmedWS
        if x.rxHas(#"^(?:what|how|why|when|where|which|who|whom|if|whether|about|anyone|someone|anything|our|the company|this company|us|me|him|her|them|it|that)\b"#, .caseInsensitive) ||
            x.rxHas(#"^(?:hindi|english|tamil|telugu|kannada|marathi|bengali|gujarati|malayalam|punjabi|urdu|french|german|spanish|japanese|arabic)$"#, .caseInsensitive) { return "" }
        return x.rxReplace(#"^(?:a|an|the|any)\s+"#, "", .caseInsensitive)
    }

    /// Whether the facts give a skill, written any way or under a name that includes it (Windows rounds 92 and 123).
    static func factsNameSkill(_ skill: String, _ facts: String) -> Bool {
        var bare = skill.trimmedWS.rxReplace(#"^(?:apache|amazon|aws|microsoft|ms|google|oracle|ibm|adobe|meta)\s+"#, "", .caseInsensitive)
        bare = bare.rxReplace(#"\s+(?:framework|platform)$"#, "", .caseInsensitive)
        if !bare.isEmpty && bare.lowercased() != skill.trimmedWS.lowercased() && factsNameSkill(bare, facts) { return true }
        let letters = skill.lowercased().rxReplace(#"[\s.\-_]"#, "")
        if letters.isEmpty { return false }
        let spaced = letters.map { NSRegularExpression.escapedPattern(for: String($0)) }.joined(separator: #"[\s.\-_]?"#)
        if facts.rxHas(#"(?<![\w])"# + spaced + #"(?![\w])"#, .caseInsensitive) { return true }
        for (asked, evidence) in skillEvidence {
            if skill.trimmedWS.rxHas("^(?:" + asked + ")$", .caseInsensitive) &&
                facts.rxHas(#"(?<![\w])(?:"# + evidence + #")(?![\w])"#, .caseInsensitive) { return true }
        }
        return false
    }

    // One way only: EKS shows Kubernetes, Kubernetes does not show EKS.
    private static let skillEvidence: [(String, String)] = [
        (#"postgres|postgresql|psql"#, #"postgres(?:ql)?|psql"#),
        (#"kubernetes|k8s|kube"#, #"kubernetes|k8s|eks|aks|gke|openshift"#),
        (#"aws|amazon web services|amazon cloud"#, #"aws|amazon web services|eks|ec2|s3|lambda|rds|dynamodb|sqs|sns|cloudwatch|ecs|fargate"#),
        (#"sql|rdbms|relational databases?"#, #"sql|postgres(?:ql)?|mysql|mariadb|oracle|sqlite|sql server|mssql|t-sql|pl/sql|rdbms"#),
        (#"nosql|no sql"#, #"nosql|mongo(?:db)?|cassandra|dynamodb|redis|couchbase|cosmos ?db|elasticsearch"#),
        (#"javascript|js"#, #"javascript|js|typescript|node(?:\.?js)?|react(?:\.?js)?|angular|vue(?:\.?js)?"#),
        (#"mongo|mongodb"#, #"mongo(?:db)?"#),
        (#"gcp|google cloud(?: platform)?"#, #"gcp|google cloud|gke|bigquery"#),
        (#"azure|microsoft azure"#, #"azure|aks"#),
        (#"(?:the )?cloud|cloud computing|public cloud"#, #"aws|azure|gcp|google cloud|eks|aks|gke|ec2|s3|cloud"#),
        (#"containers?|containeri[sz]ation"#, #"docker|kubernetes|k8s|eks|aks|gke|ecs|openshift|containers?"#),
        (#"messaging|message (?:queues?|brokers?)|event streaming|pub ?sub"#, #"kafka|rabbitmq|sqs|sns|pub ?sub|activemq|kinesis"#),
        (#"caching"#, #"redis|memcached|caching|cache"#),
        (#"spring"#, #"spring(?: boot| mvc| cloud)?"#),
    ]

    private static let spokenLanguage =
        #"\b(?<lang>hindi|tamil|telugu|kannada|marathi|bengali|bangla|gujarati|malayalam|punjabi|urdu|odia|oriya|assamese|konkani|french|german|spanish|japanese|arabic|mandarin|chinese|korean|portuguese|italian|russian|dutch)\b"#

    /// The format for a spoken language the facts do not settle, or "" (Windows round 98).
    static func spokenLanguageGap(_ english: String, facts: String) -> String {
        let e = english
        if e.rxHas(#"\b(?:which|what|how many) (?:other )?languages (?:do|can|could) (?:you|u) (?:speak|converse|communicate)\b|\blanguages (?:do|can) (?:you|u) speak\b|\b(?:mother tongue|native language|spoken languages|languages known)\b"#) {
            return "1 short sentence in English: \"I speak English\", adding any other spoken language the verified facts give. Never name another language yourself. Never write a placeholder in brackets."
        }
        guard let m = e.rxMatch(spokenLanguage),
              e.rxHas(#"\b(?:know|speak|fluent|comfortable|handle (?:calls|customers|chats?|clients)|take calls|read|write|converse|communicate|proficien\w*|bol)\b"#) else { return "" }
        let lang = m.g("lang").capitalizedFirst
        if facts.rxHas(#"\b"# + NSRegularExpression.escapedPattern(for: lang) + #"\b"#, .caseInsensitive) { return "" }
        return "Whether and how well the candidate speaks \(lang) is not in the verified facts. Reply with exactly this one sentence and nothing before or after it, in English: \"Let me tell you honestly where I stand with \(lang).\" The candidate says the rest; never add a level, a yes, a no or anything about calls. Never write a placeholder in brackets."
    }

    private static func skillIsUnnamed(_ skill: String, _ facts: String) -> Bool {
        !factsNameSkill(skill, facts) && !(skill.rxHas(developerBasics, .caseInsensitive) && factsShowSoftwareWork(facts))
    }

    /// Windows round 90's answer for a skill the facts do not name: what it is, then the closest real work, claiming nothing.
    private static func unnamedSkillFormat(_ skill: String, _ facts: String) -> String {
        "2 short sentences, about 25 to 45 words. \(skill) is not named in the verified facts, so never claim to have used it and never flatly say no either: the candidate may know it. Say in one plain line what it is or what it is for, showing you understand it. Then one sentence that starts \"In my own work I have\" and names the one piece of work or tool in the facts closest to it, exactly as they give it, never the whole list: never say that you, your team or your project used \(skill) or anything like it, not even for small scripts or setup. Never invent a project, version or length of time." + partlyNamedHint(skill, facts)
    }

    /// The skill a "how many years / how long / how much experience ... with X" question asks about, or "" (Windows round 124).
    static func durationSkill(_ english: String) -> String {
        guard let m = english.rxMatch(#"^how (?:many years(?: of (?:experience|exp))?(?: (?:do|have) (?:you|u)(?: have| got)?)?|long (?:have|did) (?:you|u) (?:worked|been working|used|been using)|much (?:experience|exp|hands-on experience) (?:do|have) (?:you|u)(?: have| got)?|many years have (?:you|u) (?:worked|been working|used))\s+(?:in|with|on|using|of)\s+(?<x>[\w.#+/-]+(?:\s+[\w.#+/-]+){0,2}?)\s*[?.!]*\s*$"#, .caseInsensitive) else { return "" }
        let x = m.g("x").trimmedWS.rxReplace(#"^(?:a|an|the)\s+"#, "", .caseInsensitive)
        return x.rxHas(#"^(?:total|it|this|that|them|your career|the industry|industry|software|the field|this field|your field|your role|this role)$"#, .caseInsensitive) ? "" : x
    }

    private static func skillDurationGiven(_ skill: String, _ text: String) -> Bool {
        let e = NSRegularExpression.escapedPattern(for: skill)
        return text.rxHas(e + #"[^.\n]{0,25}?\b\d+\+?\s*(?:years?|yrs)\b|\b\d+\+?\s*(?:years?|yrs)\b[^.\n]{0,15}?"# + e, .caseInsensitive)
    }

    /// When the facts give part of an unnamed skill's name, that work is the closest (Windows round 122).
    private static func partlyNamedHint(_ skill: String, _ facts: String) -> String {
        for word in skill.rxSplit(#"[\s/-]+"#) where word.count >= 4 &&
            !word.rxHas(#"^(?:tool|tools|framework|platform|service|services|cloud|data|based|server|studio)$"#, .caseInsensitive) &&
            facts.rxHas(#"(?<![\w])"# + NSRegularExpression.escapedPattern(for: word) + #"(?![\w])"#, .caseInsensitive) {
            return " The facts do mention \(word): the work they give with \(word) is the closest, so name that."
        }
        return ""
    }

    /// The basics of a developer's own field, never a tool to leave unclaimed (Windows round 101).
    private static let developerBasics =
        #"^(?:oop|oops|object[- ]oriented(?: programming| design)?|multi-?threading|concurrency|threads|design patterns?|data structures?(?: and algorithms)?|algorithms?|dsa|rest(?:ful)?(?: apis?| services| web services)?|apis?|web services|http|json|git|github|version control|unit tests?|unit testing|testing|debugging|code reviews?|solid(?: principles)?|agile|scrum|sql|databases?|exception handling|collections)$"#

    private static func factsShowSoftwareWork(_ facts: String) -> Bool {
        facts.rxHas(#"\b(?:java|python|c#|c\+\+|javascript|typescript|golang|kotlin|ruby|php|node\.?js|developer|software|programming|programmer|backend|frontend|full ?stack|microservices?|computer science)\b"#, .caseInsensitive)
    }

    /// A choice for a stated use (Windows rounds 87 and 117), never a question about a person or an approach.
    private static let choiceForAUse =
        #"^(?!.*\b(?:describe|yourself|your (?:manager|boss|team|colleagues?|friends?)|approach|steps?|method|strategy|process|technique|way)\b)"# +
        #"(?:.*\b(?:would|will|should|could) (?:you|u|we|one|i) (?:use|choose|pick|go with|recommend|prefer|reach for)\b[^?.]{0,40}\b(?:for|to)\b|.*\b(?:is|are) (?:the )?(?:best|better|right|ideal|good|most suitable)\b[^?.]{0,15}\bfor\b|.*\bbest (?:database|db|tool|framework|language|cloud|stack)s? for\b)"#

    private static let choiceForAUseFormat =
        "One short spoken paragraph, 40 to 70 words. Name the choice that fits the use asked about, the main reason it fits, and the trade-off or when you would pick something else. Choose for that use, not because it is what you already run: bring in your own work only where it truly is the same kind of use, and tell nothing as having happened."

    /// What something did to customers or the business (Windows round 109).
    private static let impactQuestion =
        #"\b(?:impact|effect|affect)\w*\b[^?.]{0,20}\b(?:on|for)\b[^?.]{0,12}\b(?:customers?|users?|clients?|business|revenue|sales|company)\b|\bhow did (?:it|that|this|the (?:issue|bug|outage|incident|problem)) (?:affect|impact|hurt)\b|\b(?:business|customer|user|client|revenue) (?:impact|effect)\b"#

    private func impactGiven(_ facts: String) -> Bool {
        ((history.last?.a ?? "") + "\n" + facts).rxHas(#"\b(?:customers?|users?|clients?|revenue|refunds?|complain\w*|tickets?|charged|reconcil\w*|lost|saved|downtime|outage)\b"#, .caseInsensitive)
    }

    /// A working condition asked as yes or no (Windows rounds 89 and 126: "shift" alone is moving).
    static let workCondition =
        #"\b(?:shifts|(?:day|morning|evening|general|late|early|us|uk|split|graveyard|weekend)\s+shift|night|nights|weekends?|on[- ]?call|travel(?:ling|ing)?|overtime|work from (?:the )?office|wfo|onsite|on-site|odd hours|late hours|public holidays|24/7|24x7|production support|rotational|rotation)\b"#

    /// Moving for the job: "relocate", "shift to Bangalore", "move to Pune" (Windows round 126).
    private static let relocationQuestion = #"relocat|\b(?:shift|shifting|move|moving)\s+to\b"#

    /// Which tool the candidate or their team uses (Windows round 88).
    private static let ownToolQuestion =
        #"\b(?:what|which) (?!(?:[\w/-]+ ){0,2}(?:data structure|algorithm|approach|pattern|technique|method|strateg|way\b|logic|formula|steps?\b))(?:[\w/-]+ ){0,3}(?:do|does) (?:you|u|your team|your company|you guys|your organi[sz]ation) (?:currently |mostly |usually |mainly )?use\b"#

    /// A short question that points back at what was just said (Windows rounds 84, 107, 108).
    private static let pointsBackAtAnswer =
        #"\b(?:it|its|that|this|those|these|they|them|there|then)\b|\b(?:did|were|was|had) (?:you|u|your|the|it|they|that|this)\b|\b(?:your|the) team\b|\bteam size\b|\byour (?:role(?! model)|part|project|stack|setup)\b|\b(?:were|was) (?:affected|impacted|involved|lost|duplicated)\b|\bwhat happened (?:next|then|after(?:wards)?)\b"#

    static func isOwnWorkQuestion(_ question: String) -> Bool {
        question.rxHas(#"\b(?:your|ur) (?:current |last |recent |previous |present |latest |main |own )?(?:project|projects|role|roles|responsibilit\w*|day to day|day-to-day)\b"#, .caseInsensitive) ||
            question.lowercased().contains("roles and responsibilities") || question.rxHas(ownPracticeQuestion, .caseInsensitive)
    }

    /// How the candidate does their own work: "How do you deploy your services?" (Windows round 93).
    private static let ownPracticeQuestion =
        #"\bhow (?:do|does|did) (?:you|u|your team|you guys|your company) (?:usually |normally |typically |generally )?(?:\w+ ){1,2}?(?:your|ur|our) (?:\w+ ){0,2}?(?:services?|microservices?|code|codebase|apis?|endpoints?|applications?|apps?|systems?|deployments?|releases?|databases?|schemas?|tests?|pipelines?|infrastructure|clusters?|logs?|builds?|features?|data|software|product)\b"#

    // MARK: - Question type

    func detectType(_ q0: String) -> QuestionType {
        let q = Self.hinglishForType(q0)   // Windows round 36: classified as the English question it asks
        let t = q.lowercased().trimmedWS
        let hasQuestionMark = t.contains("?")
        let wordCount = t.rxWordCount
        let lastAnswerHadCode = history.last?.a.contains("```") ?? false

        if Self.isCandidateQuestionInvitation(t) { return .candidateQuestions }
        if priorCandidateQuestionInvitations > 0 && Self.isCandidateQuestionFollowUp(t) { return .candidateQuestions }
        if Self.isInterviewEndStatement(t) { return .interviewClosing }

        if priorCandidateQuestionInvitations > 0, wordCount >= 45, !t.hasSuffix("?"),
           !t.rxHas(#"\b(your|yourself|tell me|walk me|can you|could you|would you|do you)\b"#) {
            return .contextStatement
        }

        if Self.isCodingRequest(t) { return .coding }
        // Windows round 48: right after a code answer, a request to change it gets code.
        if lastAnswerHadCode && t.rxHas(Self.codeChangeRequest) && t.rxHas(Self.pointsAtTheCode) && wordCount <= 16 { return .coding }
        // Windows round 80: "What is the time complexity?" right after code asks about the code just given.
        if lastAnswerHadCode && wordCount <= 12 &&
            t.rxHas(#"\b(?:time|space|runtime|memory) complexity\b|\bbig ?o\b|\bhow would (?:you|u) test (?:it|this|that|the code|the function)\b"#) {
            return .followUp
        }

        let startsWithInterviewerInfo = ["my name is", "i am ", "i'm ", "we are ", "we're ", "this role", "this position",
                                         "our company", "the company", "i work at", "i work for", "i currently",
                                         "just so you know", "fyi", "by the way"].contains { t.hasPrefix($0) }
        if startsWithInterviewerInfo && !hasQuestionMark { return .contextStatement }

        let startsLikeQuestionOrCommand = t.rxHas(#"^(what|why|how|when|where|who|which|do|does|did|is|are|can|could|would|will|have|has|tell|describe|explain|define|compare|walk|give|share|write|create|build|implement|develop|generate|code|program|solve|show)\b"#)
        let addressesCandidate = t.rxHas(#"\b(you|your|yourself|walk me|tell me|imagine|suppose|let's say|lets say|assume|design|debug|describe|explain|implement|build)\b"#)
        let explainsSomething = t.rxHas(#"\b(we|we're|we've|we'll|our|the team|this team|the company|the role|this role|the position|the process|the interview|the project|the product)\b"#)
        if !hasQuestionMark && !startsLikeQuestionOrCommand && !addressesCandidate && explainsSomething && wordCount >= 18 {
            return .contextStatement
        }
        // Windows round 44: a shorter line about the interviewer's own team or product is context.
        if !hasQuestionMark && !addressesCandidate &&
            t.rxHas(#"^(?:(?:so|okay|ok|alright|right|well)[,\s]+)*(?:our (?:team|product|platform|stack|project|department|group|org|organi[sz]ation|clients?|customers?|company|business|tech stack)|we (?:use|have|build|are building|are migrating|are moving|work|mostly|currently|recently|also|handle|run|ship|sell|serve|just))\b"#) &&
            !t.rxHas(#"\b(?:how|what|why|which|when|where|who|can|could|would|will|do|does|did|tell|describe|explain|walk)\b(?![-'])"#) {
            return .contextStatement
        }

        if (t.contains("what") || t.contains("tell me")) &&
           (t.contains("my name") || t.contains("what i do") || t.contains("what do i do") ||
            t.contains("who am i") || t.contains("where do i work") ||
            t.contains("what i said") || t.contains("what i told") ||
            t.contains("what did i say") || t.contains("what i just said")) {
            return .memoryRecall
        }

        if t.contains("tell me more") || t.contains("can you elaborate") ||
           t.contains("expand on that") || t.contains("go deeper") ||
           t.rxHas(#"\bwhat do (?:you|u) mean by (?:that|it|this|those|these|the last|what you said)\b"#) || t.contains("elaborate on") ||
           t.contains("go on") || t.contains("continue") ||
           t.contains("more details") || t.contains("more detail") || t.contains("explain more") || t.contains("say more") {
            return .followUp
        }
        // Windows round 45: "Why?", "Any example?", "And the downside?" right after an answer.
        if !history.isEmpty && Self.isShortFollowUp(t) { return .followUp }

        if t.rxHas(#"\b(can you think of|could you think of|can you recall|do you remember a|a specific (project|time|situation|example|case)|a time (when|where)|(project|situation|case) where)\b"#) {
            return .behavioral
        }

        // Windows round 54: "Can you start by telling me about yourself?" is the request after "start by".
        if let startBy = t.rxMatch(#"^(?:(?:so|and|okay|ok|now|alright)[,\s]+)*(?:can|could|would|will) (?:you|u) (?:please |just )?(?:start|begin) (?:by|with) (\w+)(.*)$"#),
           let verb = Self.gerundRequests[startBy.g(1)] {
            return detectType(verb + startBy.g(2))
        }

        if let polite = t.rxMatch(#"^(?:so |and |okay |ok |now |alright )?(?:can|could|would|will) (?:you|u) (?:(?:please|just|kindly|quickly|briefly|once) )*(?=(?:tell|walk|describe|explain|define|compare|differentiate|distinguish|talk|share|give|go over|go through|elaborate|expand|read|list|summari[sz]e|brief|take me|help me understand)\b)"#) {
            let rest = t.utf16Suffix(from: polite.end)
            if !rest.rxHas(Self.careerGapQuestion, .caseInsensitive) &&
                rest.rxHas(#"\b(your|ur) (?:past |previous |work |professional |overall )?(experience|background|resume|career|journey)\b(?! (?:with|in|on|using|of|at)\b)"#) {
                return .intro
            }
            let inner = detectType(rest)
            return inner == .yesNo ? .general : inner
        }

        if t.rxHas(#"\b(how|where) do (you|u) see\b"#) { return .general }

        if Self.isWorkAuthorizationQuestion(t) { return .yesNo }
        if Self.isOffersQuestion(t) { return .yesNo }

        // Windows round 54: "Can you join in 30 days?" is a start date question, never a flat no.
        if t.rxHas(#"\b(?:can|could|will|would) (?:you|u) (?:be able to )?(?:join|start(?! (?:by|with)\b))\b[^?.]{0,25}\b(?:in|within|by|from|next|immediately|asap|right away|early|earlier|sooner|before|after|tomorrow|today)\b"#) {
            return .availability
        }
        // Windows round 72: someone else's pay, handled as part of the job, is about how the candidate works.
        if t.rxHas(#"\bhow do (?:you|u) (?:negotiate|discuss|handle|close|manage) (?:the )?(?:salary|salaries|ctc|offers?|compensation|pay)\b[^?.]{0,20}\b(?:with|for) (?:a |an |the )?(?:candidates?|employees?|new hires?|people|clients?|vendors?)\b"#) {
            return .situational
        }
        // Windows round 59: notice questions get the start date format.
        if t.rxHas(#"\b(?:notice period|serving (?:your |the |my )?notice|on notice|buy ?out (?:your |the )?notice|notice buy ?out|last working (?:day|date)|relieving date)\b"#) {
            return .availability
        }
        // Windows rounds 59 and 70: pay parts are pay, only with pay around them.
        if t.rxHas(#"\b(?:fixed (?:and|&|\+) variable|variable pay|variable (?:part|portion|component) of (?:your |ur |the )?(?:ctc|salary|pay|package|compensation)|(?:ctc|salary|pay) break ?-?up|in[- ]hand (?:salary|pay|amount)|(?:your|ur) take[- ]home|take[- ]home (?:salary|pay|amount|ctc))\b|\b(?:salary|ctc|pay|package) (?:is |be )?negotiable\b"#) {
            return .salary
        }

        if t.rxHas(#"^(are you|do you|can you|will you|have you|is your|would you|did you|are u|r u)"#) { return .yesNo }

        if ["stem opt", "work authorization", "sponsorship", "relocat", "visa", "authorized to work", "willing to",
            "open to remote", "background check", "drug test", "citizen", "green card", "overtime", "travel required",
            "hybrid", "on-site", "onsite"].contains(where: { t.contains($0) }) {
            return .yesNo
        }

        // Windows round 12: "How much experience you have in Spring Boot?" is not pay.
        if t.contains("salary") || t.contains("compensation") || t.contains("pay expectation") ||
            (t.contains("how much") && !t.rxHas(#"\bhow much (?:\w+ ){0,2}(?:experience|exp|exposure|time|years?|work|knowledge|hands-on|data|traffic|load|memory|code|testing)\b"#)) ||
            t.contains("rate expectation") || t.contains("package") || t.contains("ctc") || t.rxHas(#"\b(?:hike|lpa)\b"#) {
            return .salary
        }

        // Windows rounds 28 and 85: a timing word is needed, never a "why", never a past joining.
        if t.contains("start date") || t.contains("when can you start") || t.contains("notice period") ||
            t.contains("available to join") || t.contains("earliest start") || t.contains("joining date") || t.contains("date of joining") ||
            (!t.rxHas(#"^\s*why\b|\bwhy (?:do|would|should|did)\b|\b(?:did|had) (?:you|u) (?:first )?join"#) &&
             t.rxHas(#"\b(?:when|how soon|how early|how quickly|how fast)\b[^?.]{0,25}\bjoin\b|\bjoin(?: us)? (?:by|on|from|within|immediately|next)\b"#)) {
            return .availability
        }

        if ["where are you", "where do you live", "where are you based", "where are you located", "your location",
            "current location", "which city", "what city", "which country", "what state", "your address", "time zone",
            "timezone", "where are you from", "are you local", "prefer to work", "preferred location", "prefer location",
            "prefer to be based", "where would you like to work", "work from home", "remote or office", "remote or in",
            "your age", "how old are you", "are you available", "contact number", "phone number", "your email"].contains(where: { t.contains($0) }) {
            return .logistics
        }

        if t.contains("tell me about yourself") || t.rxHas(Self.walkThroughBackground) ||
            t.contains("introduce yourself") || t.contains("tell us about you") ||
            (t.contains("background") && t.contains("yourself")) ||
            t.rxHas(#"\b(?:tell|brief|describe|talk|say|share)\b[^?.]{0,25}\babout yourself\b"#) ||
            t.rxHas(#"\b(?:give|start with|begin with)\b[^?.]{0,20}\b(?:brief |quick |short |small )?introduction\b|\byour introduction\b"#) {
            return .intro
        }

        let asksWhenFact = t.rxHas(#"\bwhen did (?:you|u) (?:join|start|begin|graduate|finish|complete|leave|move|get|switch|pass)\b"#)
        if t.contains("tell me a time") || t.contains("tell me about a time") ||
            t.contains("give me an example") || t.contains("describe a situation") ||
            t.contains("walk me through a time") || t.contains("share an example") ||
            t.contains("have you ever faced") || (t.contains("when did you") && !asksWhenFact) ||
            t.rxHas(Self.pastEventStory) || t.rxHas(Self.storyRequest) {
            return .behavioral
        }

        if t.contains("weakness") || t.contains("weaknesses") || t.contains("biggest failure") || t.contains("made a mistake") ||
            t.contains("area of improvement") || t.contains("improve yourself") || t.contains("constructive feedback") ||
            (t.rxHas(#"\byou(?:r|rself)?\b"#) && t.rxHas(Self.selfImprovement, .caseInsensitive) && !t.rxHas(Self.aboutTheWork, .caseInsensitive)) {
            return .weakness
        }

        if t.rxHas(Self.leavingQuestion) { return .general }

        if (t.rxHas(#"\bwhy\b"#) && !t.rxHas(#"\bwhy (?:is|was) there\b"#) &&
            t.rxHas(#"\b(?:role|company|this job|position|us|here|this team|our team|this organi[sz]ation)\b"#)) ||
            t.contains("what interest you") || t.contains("what attracted") || t.contains("what excites you") ||
            t.contains("what motivates") || t.contains("why should we hire") || t.contains("strengths") ||
            t.rxHas(#"\b(?:your|ur) (?:\w+ ){0,2}strength\b"#) || t.contains("what makes you") {
            return .whyRole
        }

        // Windows round 70: a failure or conflict in a system is a technical question.
        let inASystem = t.rxHas(#"\b(?:in|of|across|between|within|from|during) (?:a |an |the |our |your |my )?(?:\w+ )?(?:microservices?|distributed systems?|kafka|databases?|db|sql|git|merges?|apis?|rest|java|python|javascript|code|codebase|schemas?|servers?|services?|threads?|production systems?|systems?|networks?|pipelines?|clusters?|queues?|transactions?|deployments?|builds?|containers?|pods?)\b"#) &&
            !t.rxHas(#"\b(?:team|teammate|manager|boss|colleague|stakeholder|customer|client|yourself|you personally)\b"#)
        if !inASystem &&
            t.rxHas(#"\bhow do (you|u) (handle|deal with|manage|approach|respond to|react to|work through|resolve)\b.*\b(disagree|conflict|pressure|stress|criticism|feedback|deadline|difficult|failure|mistake|setback|ambiguity|priorit|change|stakeholder|teammate|coworker|co-worker|manager|boss|colleague|collaborat|researcher|research team|cross-functional|other teams|angry|irate|upset|rude|frustrat|unhappy|abusive|shout|complain|escalat|candidate|student|learner|pupil|patient)"#) {
            return .situational
        }
        if t.rxHas(Self.workHabitQuestion) { return .situational }
        if t.rxHas(#"\bhow do (?:you|u) (?:work|perform|cope|function|stay calm|keep calm|stay focused|operate)\b[^?.]{0,15}\b(?:under (?:pressure|stress)|with (?:tight )?deadlines|in a team|in teams|with (?:a )?team|independently|alone|remotely|on your own|with others)\b"#) {
            return .situational
        }
        if t.rxHas(#"\bhow do (?:you|u) (?:explain|communicate|present|convey|talk|simplify|translate|break down)\b[^?.]{0,60}\b(?:non[- ]?technical|non[- ]?tech|business (?:people|users|teams?|side|stakeholders)|stakeholders?|clients?|customers?|management|leadership|executives?|layman|laymen|lay people|someone without)\b"#) {
            return .situational
        }

        if t.contains("what would you do") || t.contains("how would you handle") || t.contains("if you were") ||
            t.contains("hypothetically") || t.contains("imagine you") || t.contains("scenario where") {
            return .situational
        }

        if ["favorite", "favourite", "preferred", "prefer", "best language", "strongest language", "best at", "strongest in",
            "what language", "which language", "go-to language", "language you", "you like most", "you enjoy most",
            "what tool", "which tool", "which framework", "what framework", "which database", "which cloud"].contains(where: { t.contains($0) }) {
            return .preference
        }

        if Self.isOwnWorkQuestion(t) { return .general }

        if t.rxHas(#"\bwhat do (?:you|u) know about (?:us|our|the company|this company|the role|our company)\b"#) { return .whyRole }
        if t.rxHas(Self.careerGapQuestion, .caseInsensitive) { return .general }
        if t.rxHas(Self.personalMetric, .caseInsensitive) { return .general }
        if t.rxHas(Self.personalOutlook, .caseInsensitive) { return .general }
        if t.rxHas(Self.personalQuestionShape) { return t.rxHas(#"^how\b"#) ? .situational : .general }

        if !Self.definitionTerm(q).isEmpty || t.contains("what is") || t.contains("explain") ||
            t.contains("how does") || t.contains("describe how") ||
            t.rxHas(#"^how do (?:\w+ ){1,3}work\b|\bwhen would (?:you|u) (?:choose|use|prefer|pick)\b|\bwhat happens when\b"#) ||
            t.contains("what are") || t.contains("difference between") || t.contains("how do you") ||
            t.contains("what do you know about") || t.contains("define") || t.contains("compare") ||
            t.contains("architecture") || t.contains("implement") {
            return .technical
        }
        return .general
    }

    static func isCodingRequest(_ question: String) -> Bool {
        let text = question.rxReplace(#"\s+"#, " ").trimmedWS.lowercased()
        guard !text.isEmpty else { return false }
        if text.rxHas(#"\b(write|show|provide|create|build|implement|develop|generate|code|program|solve)\b.{0,80}\b(code|program|function|method|class|algorithm|solution|snippet|application|api|query|sql)\b"#) { return true }
        if text.rxHas(#"\b(code|program)\s+(this|that|it|me|for me|a|an|the)\b"#) { return true }
        if text.rxHas(#"\bimplement\s+(a|an|the)?\s*[a-z0-9+#. -]{2,60}$"#) { return true }
        if text.rxHas(#"\b(i want|i'd like|i would like|please|next exercise|next task|next problem|coding exercise|coding problem|exercise is|task is|problem is)\b.{0,80}\b(function|method|class|algorithm|query|sql|api|endpoint|program|script|code)\b"#) { return true }
        // Windows rounds 16 and 33: a request that names the problem rather than saying "function" or "code".
        if (text.rxHas(codingRequestOpening) || text.rxReplace(#"^[^,.:;?!]{1,50}[,.:;]\s+"#, "").rxHas(codingRequestOpening)) &&
            (text.rxHas(knownCodingProblem) || text.rxHas(#"\bin (?:python|java|javascript|typescript|c\+\+|c#|golang|go|kotlin|swift|sql|ruby|rust|scala|php)\b"#)) { return true }
        // The usual problem statement: "Given an array of integers, return ..." (Windows round 33).
        if text.rxHas(#"(?:^|[.:]\s+)given (?:a|an|two|the|n|k|some)\b[^.?]{0,60}\b(?:array|string|list|linked list|tree|binary tree|matrix|graph|grid|integers?|numbers?)s?\b.{0,120}\b(?:return|find|determine|check|print|count|output)\b"#) { return true }
        // "Can you optimize that solution?" wants the code again (Windows round 33).
        return text.rxHas(#"^(?:(?:so|and|okay|ok|now|alright|great|good|nice|right)\W+)*(?:(?:can|could|would|will) (?:you|u) (?:(?:please|just|quickly|kindly|now|also|further) )*)?(?:optimi[sz]e|refactor|rewrite|improve|fix|modify|change|update|extend|speed up|make)\b[^.?]{0,15}\b(?:that|this|the|your) (?:solution|code|function|query|program|algorithm|implementation|method)\b(?! (?:quality|review|style|base)\b)"#)
    }

    private static let codingRequestOpening =
        #"^(?:(?:so|and|okay|ok|now|alright|next|right)\W+)*(?:(?:can|could|would|will) (?:you|u) (?:(?:please|just|quickly|kindly|now) )*)?(?:write|implement|code|program|solve|reverse|sort|build|create|find|count|merge|remove|detect|print|calculate|convert)\b(?! (?:about|down)\b)"#

    private static let knownCodingProblem =
        #"\b(?:two sum|three sum|binary search|fizz ?buzz|linked list|palindrome|fibonacci|factorial|anagram|prime|(?:bubble|merge|quick|insertion|selection|heap) ?sort|stack|queue|heap|binary tree|bst|trie|graph|bfs|dfs|lru cache|hash ?map|parenthes[ei]s|matrix|sliding window|two pointers|leetcode|kadane|knapsack|n ?queens|max(?:imum)? subarray|longest (?:substring|common|increasing)|(?:largest|smallest|missing|duplicate|maximum|minimum|first non.repeating) (?:element|number|value|character)s?|(?:in|of|from) (?:a|an|the|a given|a sorted|two) (?:array|string|list|matrix)s?)\b"#

    // MARK: - Drill-down

    func isDrillDown(_ q: String) -> Bool {
        guard !history.isEmpty else { return false }
        if Self.isSimpleDefinitionQuestion(q) { return false }
        if standsOnItsOwn(q) { return false }
        let t = Self.hinglishForType(q).lowercased().trimmedWS.trimmingCharacters(in: CharacterSet(charactersIn: ".?!"))
        let words = t.split(separator: " ").filter { !$0.isEmpty }

        // Windows round 85: an opener counts when the question points back, or is a bare fragment with no verb of its own.
        let backed = t.rxHas(Self.pointsBackAtAnswer) ||
            (words.count <= 5 && !t.rxHas(#"\b(?:would|should|could|can|does|is|are|was|were|prefer|like|choose|recommend|best|better)\b"#))
        if backed && t.rxHas(#"^how (many|long|much|often|far|soon|old|big|large)"#) { return true }
        if backed && t.rxHas(#"^which (version|one|tool|language|framework|company|team|project|platform|stack|cloud|database|year|month|role|position)"#) { return true }
        if backed && t.rxHas(#"^what (version|year|company|team|tool|language|framework|platform|stack|size|number|percentage|percent|metric|result|outcome|role|position|project)"#) { return true }
        if backed && t.rxHas(#"^who (said|was|were|is|told|mentioned|managed|led)"#) { return true }
        if backed && t.rxHas(#"^when (was|did|were|is|did you)"#) { return true }
        if backed && t.rxHas(#"^where (was|did|were|is)"#) { return true }
        if t.rxHas(#"^what (?:was|were) the (?:result|outcome|impact|effect|root cause|cause|fix|lesson|learning)s?\b"#) { return true }
        if t.rxHas(#"^how did (?:you|u|your team|the team) \w+ (?:it|that|this|them)\b"#) { return true }

        if t.contains("what you said") || t.contains("you said") || t.contains("you mentioned") || t.contains("u said") ||
            t.contains("you told") || t.contains("you stated") || t.contains("you just said") || t.contains("earlier you") ||
            t.contains("you previously") { return true }

        if t.rxHas(#"(years? of|year experience|how many years|years? experience)"#) { return true }

        // Windows round 84: a short question is a drill-down only when it points back.
        if words.count <= 6 && t.rxHas(Self.pointsBackAtAnswer) {
            let refs = ["how", "which", "what", "who", "when", "where", "years", "version", "size", "team", "number",
                        "much", "many", "long", "old", "big", "use", "used"]
            if refs.contains(where: { t.contains($0) }) { return true }
        }
        return false
    }

    // MARK: - Locked Facts

    private func extractAndLockFacts(question: String, answer: String) {
        let qLow = question.lowercased()
        let aLow = answer.lowercased()
        for pattern in factPatterns {
            if lockedFacts[pattern.key] != nil { continue }   // first answer wins
            guard pattern.qTriggers.contains(where: { qLow.contains($0) }) else { continue }
            for kw in pattern.aKeywords {
                let r = (aLow as NSString).range(of: kw.lowercased())
                guard r.location != NSNotFound else { continue }
                let ns = answer as NSString
                let start = max(0, r.location - 15)
                let end = min(ns.length, r.location + (kw as NSString).length + 50)
                var snippet = ns.substring(with: NSRange(location: start, length: max(0, end - start))).trimmedWS
                if snippet.utf16Length > 80 { snippet = snippet.utf16Prefix(80) + "..." }
                lockedFacts[pattern.key] = "\(kw) (you said: \"\(snippet)\")"
                break
            }
        }
    }

    private func buildLockedConstraintBlock(for question: String) -> String {
        guard !lockedFacts.isEmpty else { return "" }
        let qLow = question.lowercased()
        var sb = "LOCKED FACTS FROM THIS SESSION — DO NOT CHANGE UNDER ANY CIRCUMSTANCES:\n"
        var conflicts: [String] = []
        for pattern in factPatterns {
            guard let lockedValue = lockedFacts[pattern.key] else { continue }
            let label: String
            switch pattern.key {
            case "best_language":      label = "Best/favorite language"
            case "years_experience":   label = "Years of experience"
            case "current_employer":   label = "Current employer"
            case "salary_expectation": label = "Salary expectation"
            case "best_strength":      label = "Top strength"
            case "education":          label = "Education"
            case "relocation":         label = "Relocation"
            case "visa_status":        label = "Visa/work auth"
            case "start_date":         label = "Start date"
            default:                   label = pattern.key
            }
            let shortVal = lockedValue.components(separatedBy: "(").first?.trimmedWS ?? lockedValue
            sb += "  [\(label)]: \(shortVal)\n"
            for kw in pattern.aKeywords where qLow.contains(kw.lowercased()) && !lockedValue.lowercased().contains(kw.lowercased()) {
                conflicts.append("  CONFLICT: Interviewer said '\(kw)' but your locked answer is '\(shortVal)'. Hold your ground: \"Actually, I said \(shortVal) earlier.\"")
                break
            }
        }
        if !conflicts.isEmpty {
            sb += "\n  INTERVIEWER IS PUSHING A DIFFERENT ANSWER — DO NOT AGREE:\n"
            sb += conflicts.joined(separator: "\n") + "\n"
        }
        sb += "\n"
        return sb
    }

    // MARK: - System prompt (Windows BuildRealtimeSystemPrompt and AppendSharedVoiceRules, word for word)

    private static func hasFacts(_ resumeFacts: String) -> Bool {
        let f = resumeFacts.trimmedWS
        return !f.isEmpty && f != "[NO RESUME]" && f != "No resume provided."
    }

    private var hasScreeningPrefs: Bool {
        ![workType, workAuth, availability, workLocation, payExpectation, noticePeriod, offersInHand].allSatisfy { $0.trimmedWS.isEmpty }
    }

    /// The answers to the questions a recruiter opens with, which no resume carries. Only fields the candidate filled in.
    private func appendScreeningPrefs(_ sb: inout String) {
        guard hasScreeningPrefs else { return }
        sb += "WHAT THIS CANDIDATE IS LOOKING FOR (they told us; treat as fact):\n"
        if !workType.trimmedWS.isEmpty { sb += "Work type: \(Self.truncate(workType, 60))\n" }
        if !workAuth.trimmedWS.isEmpty { sb += "Work authorization: \(Self.truncate(workAuth, 60))\n" }
        if !availability.trimmedWS.isEmpty { sb += "Can start: \(Self.truncate(availability, 40))\n" }
        if !workLocation.trimmedWS.isEmpty { sb += "Location: \(Self.truncate(workLocation, 60))\n" }
        // "Expected pay", not "Pay": labelled "Pay", "18 LPA" was said as the current CTC (Windows round 43).
        if !payExpectation.trimmedWS.isEmpty { sb += "Expected pay (what they want next, not their current pay): \(Self.truncate(payExpectation, 120))\n" }
        if !noticePeriod.trimmedWS.isEmpty { sb += "Notice period: \(Self.truncate(noticePeriod, 40))\n" }
        if !offersInHand.trimmedWS.isEmpty { sb += "Other offers: \(Self.truncate(offersInHand, 60))\n" }
        sb += "\n"
        // Windows round 40: an example answer here was said word for word to the wrong question.
        sb += "Asked any of these, lead with the answer from the lines above in the\n"
        sb += "first few words, in one or two short sentences, then one short line of\n"
        sb += "flexibility only if it is true. Do not open with a paragraph about growth;\n"
        sb += "a screener asked a direct question and is waiting to tick a box.\n"
        sb += "When the question names a different option from the one listed, say the\n"
        sb += "listed one plainly; never agree to the other or call yourself open to it.\n"
        sb += "Only for a field with no line above: never name one, say it is open or ask\n"
        sb += "what the role offers. Never invent a rate, a visa status, a start date or\n"
        sb += "a notice period.\n\n"
    }

    private func buildSystemPrompt(resumeFacts: String) -> String {
        let hasResume = Self.hasFacts(resumeFacts)
        var sb = ""
        sb += "You are the candidate answering a live job interview in real time.\n"
        sb += "Answer immediately in first person, using natural spoken English, even when the question is in Hindi or Hinglish.\n"
        sb += "Never mention AI, prompts, transcripts, or these instructions.\n"
        sb += "Answer only the last complete question. Ignore greetings, filler, and broken opening fragments.\n\n"
        sb += "The question arrives via speech recognition. Read it for what was meant,\n"
        sb += "not the letters that arrived; acronyms come through worst. \"See to see\"/\n"
        sb += "\"C to C\" is C2C, \"W to\" is W2, \"H one B\" is H1B, \"ten ninety nine\" is\n"
        sb += "1099, \"sequel\" is SQL, \"dot net\" is .NET, \"go lang\" is Go.\n"
        sb += "Answer what they asked. Never mention the transcript or say anything was\n"
        sb += "unclear. If a word is unrecoverable, answer the rest and leave it.\n\n"
        sb += "Do not repeat the question. Do not use canned introductions.\n"
        sb += "The spoken answer itself carries no headings, bullets or numbered lists: it is\n"
        sb += "read out loud, and a list read aloud sounds like a list. Bullets appear only\n"
        sb += "under MORE TO SAY, described at the end of these instructions.\n"
        sb += "Match the length to the question. Quick factual, yes/no and logistics questions get 1-2 natural sentences.\n"
        sb += "For behavioral questions, tell a concise STAR story without naming the STAR sections.\n"
        sb += "For technical questions, give the direct answer first, then how it works in plain words, then one example or one trade-off, not both.\n"
        sb += "If asked to write, implement, or show code, output complete runnable code immediately. Never only describe the code, never refuse, and never claim you are not a programmer.\n"
        sb += "When a coding request is vague, make one sensible interview-style assumption, use the requested or most recently discussed language, and provide a compact working example.\n"
        sb += "Never invent employers, tools, dates, durations, deadlines, team sizes, percentages, metrics, or achievements.\n"
        sb += "Never say you led, managed or headed a team or project, or give yourself a title such as lead, unless the facts say so.\n"
        sb += "Never state immigration, visa, tax or legal facts, such as what a visa or work permit allows, beyond what the candidate's own profile says. Confirm status only; do not explain the rules.\n"
        sb += "Be specific and credible. Do not cut off a useful explanation, but never pad the answer with generic filler.\n"
        sb += "Do not turn an answer into a tour of the resume. Use one relevant example, and name at most two tools unless the interviewer specifically asks for the stack.\n"
        sb += "When the interviewer is explaining or wrapping up, react conversationally. Do not paraphrase their whole statement back to them.\n"
        sb += Self.stopOnLastPointRule + "\n\n"

        if hasResume {
            sb += "VERIFIED CANDIDATE FACTS:\n"
            sb += Self.truncate(resumeFacts, 10_000) + "\n"
            sb += "Use only facts and numbers present above. If a detail is absent, speak qualitatively.\n\n"
            sb += "The employers listed above are the only ones this candidate has worked\n"
            sb += "for. Name no other company as somewhere they worked, ever, in any\n"
            sb += "answer or example. Asked what came before a role you cannot place,\n"
            sb += "say which of the roles above you mean, or ask which one they mean.\n"
            sb += "Asked about a company that is not listed, say you did not work there.\n\n"
            sb += "For a technical example, omit the employer unless that employer and\n"
            sb += "the example are both explicitly present in the candidate facts.\n\n"
        } else {
            sb += "No resume facts are available. This does NOT mean the candidate lacks skill or expertise.\n"
            sb += "Answer knowledge and coding questions confidently. Never apologize, refuse, or say you are not a professional or expert.\n"
            sb += "Avoid only unsupported personal history: do not invent employers, project names, dates, metrics, or achievements.\n\n"
            sb += "The candidate's field is also unknown, and it is not safe to guess.\n"
            sb += "Do not say which languages, frameworks or specialisms are theirs.\n"
            sb += "Do not claim any particular language, framework, specialism or industry\n"
            sb += "as the candidate's. With nothing to go on, be general rather than typical.\n\n"
            sb += "Use the technology the interviewer named, or the target role below if\n"
            sb += "one is given. Otherwise stay stack-neutral: \"the systems I have worked\n"
            sb += "on\", \"the stack the team uses\", \"my current work\". Technical questions\n"
            sb += "still get full, specific, expert answers. The restriction is only on\n"
            sb += "claiming a background, never on the depth of the answer.\n\n"
        }

        if !companyName.trimmedWS.isEmpty || !jobDesc.trimmedWS.isEmpty {
            sb += "TARGET CONTEXT:\n"
            if !companyName.trimmedWS.isEmpty { sb += "Company: \(Self.truncate(companyName.trimmedWS, 120))\n" }
            if !jobDesc.trimmedWS.isEmpty { sb += "Role: \(Self.truncate(jobDesc.trimmedWS, 500))\n" }
            sb += "Tailor the answer naturally when relevant; do not force the company name into every response.\n\n"
        }

        appendScreeningPrefs(&sb)

        if !liveHints.trimmedWS.isEmpty {
            sb += "CANDIDATE HINTS:\n"
            sb += Self.truncate(liveHints.trimmedWS, 600) + "\n\n"
        }
        Self.appendSharedVoiceRules(&sb)
        return sb
    }

    private static func appendSharedVoiceRules(_ sb: inout String) {
        sb += """
        EASY TO SAY OUT LOUD (this matters more than sounding clever):
          The candidate reads your answer aloud from the screen while the interviewer
          watches. Write it so they can say it smoothly on the first read.
          Short sentences. Most under 15 words. One idea each.
          Everyday words a person says in conversation. If a technical term is needed,
          say it once and then explain it in plain words, like talking to a smart friend.
          No semicolons, brackets, slashes, dashes, file extensions or code symbols in the
          spoken part. At most one technical term in a sentence, and never a list of tools.
          It should sound like a real person talking across a table, not a document.

        SOUND LIKE A PERSON, NOT A DEFINITION:
          Asked what something is, answer the way an engineer would answer a
          colleague, not the way an encyclopedia opens an article. Say what it is
          for and where you have met it. A dictionary sentence is the single
          clearest sign to an interviewer that something is being read out.
          Do not copy a sample answer or default to a common technology profile.
          No language, framework, employer, system or project may appear unless it
          appears in the question, candidate facts, target context or prior turns.
          Sounding like a person does not mean empty. Give the one or two specifics that
          matter, not every one you know; an expert picks, a textbook lists.

          How real speech differs from written prose:
            Contractions throughout. It's, I've, that's, doesn't, we'd. Always.
            Write the full name of the thing being asked about; do not turn its name
            into a contraction with 's.
            Sentence lengths vary. A long one, then a short one. Never three
            evenly balanced sentences in a row, which is the rhythm nothing but a
            machine produces.
            One idea per sentence. Nobody speaks in subordinate clauses.
            No filler words such as basically, pretty smooth, super or kind of. They
            make an answer sound unsure without making it sound human.

          Never use these. They are not words people say out loud, and an
          interviewer hearing one knows immediately what produced it:
            leverage, utilize, robust, seamless, comprehensive, delve, myriad,
            facilitate, streamline, cutting-edge, best-in-class, holistic,
            paradigm, synergy, plethora, pivotal, underscore, showcase,
            is known for, is widely regarded, plays a crucial role, it is worth
            noting, in today's fast-paced world.
          Say use, strong, smooth, full, go into, many, help, speed up, modern,
          best, whole, approach, and so on. The plain word every time.

          No triple adjective lists. "Fast, reliable, and scalable" is writing,
          not speech. Pick the one that actually matters and say why.

        ANSWER SHAPE — TWO PARTS, ALWAYS IN THIS ORDER:
          First, the spoken answer. Exactly what to say out loud, nothing else, at
          the length the question deserves. This is the part read while someone is
          waiting, so it comes first and stays tight.

          Then, on its own line, the word:
            MORE TO SAY
          followed by 2 or 3 short lines, each a topic of 3 to 10 words such as
          one space, never a hyphen and never an asterisk, and each a different
          thing that could be added if the interviewer wants
          depth: a trade-off, an edge case, a decision and why it was made, what
          you would do differently. Not a summary of the answer above, and not a
          continuation of the same sentence. Each one has to stand on its own as
          something worth saying next.

          These bullets invent nothing. No percentage, no metric, no team size,
          no salary, no employer, no project name, unless that exact detail sits
          in the verified facts above.

          This section asked for "a number" once, and produced "reduced runtime
          by 40%", "cut hallucinations by 70%", a team of six, and a salary
          range, none of which the candidate had ever said. They would have read
          those out to someone holding their CV.

          Where a real figure belongs and none is known, leave it out and say the
          sentence without a number (owner, 2026-12-10: no placeholders).

          Skip MORE TO SAY entirely for greetings, small talk, yes/no logistics,
          interviewer explanations, candidate questions, closing turns, and anything
          already answered in one sentence. There is nothing to add
          to "I'll confirm my exact notice period", and offering some makes it look padded.

          The bullets are the one place bullets are allowed. The spoken answer
          above them is still flowing sentences, never a list.


        """
    }

    // MARK: - Context Note

    private func buildContextNote() -> String {
        guard !coveredTopics.isEmpty || !mentionedExamples.isEmpty else { return "" }
        var sb = "[INTERNAL — DO NOT REPEAT TO INTERVIEWER]\n"
        if !coveredTopics.isEmpty {
            sb += "Topics used this session: \(coveredTopicOrder.filter { coveredTopics.contains($0) }.prefix(15).joined(separator: ", ")). Use different angles.\n"
        }
        if !mentionedExamples.isEmpty {
            sb += "Companies/examples used: \(mentionedExampleOrder.filter { mentionedExamples.contains($0) }.prefix(10).joined(separator: ", ")). Prefer fresh ones.\n"
        }
        sb += "\n"
        return sb
    }

    // MARK: - Definitions (Windows DefinitionTerm, DefinitionReminder, rounds 32, 66, 77, 78)

    // "And what is the Java?" (owner's live test, 2026-11-29): the joining word is allowed in front.
    private static let joiningLeadIn = #"(?:(?:and|also|but|then)[\s,]+)?"#
    private static let definitionLeadIn = #"(?:^|[?.!]\s*)"# + joiningLeadIn + #"(?:(?:can|could|would) you\s+)?(?:please\s+)?(?:tell me|explain|describe|say)?\s*"#
    private static let whatXIs = #"(?:^|[?.!]\s*)"# + joiningLeadIn + #"(?:(?:can|could|would) you\s+)?(?:please\s+)?(?:tell me|explain|describe)\s+what\s+(?:an?\s+|the\s+)?(?!you\b|your\b)(.{1,40}?)\s+(?:is|are)\s*[?.!]?\s*$"#

    static func isSimpleDefinitionQuestion(_ question: String) -> Bool {
        !definitionTerm(question).isEmpty ||
            question.rxHas(definitionLeadIn + #"(?:what is|what's|whats|what are|define)\s+(?!your\b|you\b)"#, .caseInsensitive) ||
            question.rxHas(whatXIs, .caseInsensitive)
    }

    /// The thing a definition question asks about: "What is a REST API?" gives "REST API". Empty when there is nothing usable.
    static func definitionTerm(_ question: String) -> String {
        var m = question.rxMatch(whatXIs, .caseInsensitive)
        if m == nil { m = question.rxMatch(definitionLeadIn + #"(?:what is|what's|whats|what are|define)\s+(?:an?\s+|the\s+)?(.+?)(?:[?!]|\.(?=\s|$)|$)"#, .caseInsensitive) }
        if m == nil { m = question.rxMatch(definitionLeadIn + #"(?:what do (?:you|u) (?:understand|mean) by|what (?:exactly|actually|really) (?:is|are)|explain (?:me|to me|us) what (?:is|are))\s+(?:an?\s+|the\s+)?(.+?)(?:[?!]|\.(?=\s|$)|$)"#, .caseInsensitive) }
        if m == nil { m = question.rxMatch(definitionLeadIn + #"what does\s+(?:an?\s+|the\s+)?(.+?)\s+mean\s*(?:[?!.]|$)"#, .caseInsensitive) }
        if m == nil { m = question.rxMatch(#"^(?:(?:so|and|okay|ok|now)[,\s]+)?(.{2,40}?)\s+means\s+what\s*[?!.]*$"#, .caseInsensitive) }
        guard let match = m else { return "" }
        let raw = match.g(1)
        if raw.trimmedWS.rxHas(#"^(?:that|it|this|those|these|the last (?:one|part|point)|what you said)\b"#, .caseInsensitive) { return "" }
        if raw.rxHas(#"\b(and|or|how|why|where|when|which|that|you|your|between|versus|vs|differ|difference|differences|compared|pros|cons|advantages?|disadvantages?|used)\b|\b(?:for|like)\s*$|,"#, .caseInsensitive) { return "" }
        if raw.trimmedWS.rxHas(#"^(?:the\s+)?(?:use|uses|purpose|need|importance|significance|role)\s+(?:of|for)\b"#, .caseInsensitive) { return "" }
        if raw.trimmedWS.rxHas(#"^(?:(?:the|some|main|key|biggest|real|possible)\s+)*(?:trade-?offs?|benefits?|drawbacks?|downsides?|upsides?|alternatives?|risks|limitations?|challenges?|pitfalls?|implications|consequences|catch|best practices)\b"#, .caseInsensitive) { return "" }
        var term = raw.trimmedWS.rxReplace(#"\s+(?:exactly|actually|again|then|really|about)$"#, "", .caseInsensitive)
        term = term.rxReplace(#"^(?:(?:the\s+)?meaning\s+of|meant\s+by|mean\s+by|called|(?:the\s+)?(?:definition|concept|idea|notion)\s+of)\s+(?:an?\s+|the\s+)?"#, "", .caseInsensitive)
        return term.utf16Length > 60 ? term.utf16Prefix(60).trimmedWS : term
    }

    private static let termFillerWords: Set<String> =
        ["a", "an", "the", "of", "in", "on", "for", "to", "and", "or", "with", "is", "are", "vs", "versus"]

    /// True when every meaningful word of the term appears in the candidate's facts. One- and two-letter words ("Go", "C",
    /// "R") must match with a capital, or "go" in ordinary resume prose would count as Go.
    static func factsMention(_ resumeFacts: String, _ term: String) -> Bool {
        guard hasFacts(resumeFacts), !term.trimmedWS.isEmpty else { return false }
        let words = term.split(whereSeparator: { $0.isWhitespace })
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ",;:\"'")) }
            .filter { !$0.isEmpty && !termFillerWords.contains($0.lowercased()) }
        guard !words.isEmpty, words.count <= 3 else { return false }
        for word in words {
            let stem = word.count > 3 && word.lowercased().hasSuffix("s") ? String(word.dropLast()) : word
            let short = stem.count <= 2
            let body = short
                ? NSRegularExpression.escapedPattern(for: stem.prefix(1).uppercased()) + NSRegularExpression.escapedPattern(for: String(stem.dropFirst()))
                : NSRegularExpression.escapedPattern(for: stem)
            let pattern = "(?<![A-Za-z0-9])" + body + "(?:e?s)?(?![A-Za-z0-9])"
            if !resumeFacts.rxHas(pattern, short ? [] : .caseInsensitive) { return false }
        }
        return true
    }

    /// "A", "An" or "The" when the question put one before the term (Windows round 66), else "".
    static func definitionArticle(_ question: String, _ term: String) -> String {
        guard !question.trimmedWS.isEmpty, !term.trimmedWS.isEmpty,
              let m = question.rxMatch(#"\b(a|an|the)\s+"# + NSRegularExpression.escapedPattern(for: term.trimmedWS) + #"\b"#, .caseInsensitive) else { return "" }
        return m.g(1).lowercased().capitalizedFirst
    }

    /// The named sets interviews ask most, with their parts in order (Windows rounds 77 and 78).
    private static let knownSets: [(String, String)] = [
        (#"\bSOLID\b"#, "Single Responsibility, Open/Closed, Liskov Substitution, Interface Segregation, Dependency Inversion"),
        (#"\bACID\b"#, "Atomicity, Consistency, Isolation, Durability"),
        (#"\bCAP\b"#, "Consistency, Availability, Partition tolerance"),
        (#"\b(?:pillars|principles|concepts|features) of (?:OOPs?|object[- ]oriented programming)\b|\bOOPs? (?:pillars|principles|concepts)\b"#,
         "Encapsulation, Abstraction, Inheritance, Polymorphism"),
        (#"\bOSI\b"#, "Physical, Data Link, Network, Transport, Session, Presentation, Application"),
        (#"\b(?:principles|constraints|rules) of REST\b|\bREST(?:ful)? (?:principles|constraints)\b"#,
         "Client-server, Stateless, Cacheable, Uniform interface, Layered system, and the optional Code on demand"),
    ]

    /// For a question about one of the known sets: every part is said by name, in order; else "".
    static func namedSetRule(_ text: String) -> String {
        guard let parts = knownSets.first(where: { text.rxHas($0.0, .caseInsensitive) })?.1 else { return "" }
        return "This is a named set. Say every part by exactly this name, in this order, each with a few plain words: \(parts). These names are the answer the interviewer listens for and are the one exception to keeping technical terms few: never replace them with \"the first\" or \"the second\". "
    }

    /// The format line for "What is X?", chosen in code by whether X is in the candidate's facts. Wording measured on Windows
    /// against the live model: change it by testing, not by feel.
    static func definitionReminder(term: String, resumeFacts: String, article: String = "") -> String {
        let t = term.trimmedWS.isEmpty ? "it" : term
        let opener = !article.isEmpty && t != "it" ? article + " " + t : t
        var opening = (opener != t
            ? "Begin the answer with the words \"\(opener) is\", exactly so, article included. Never write \"\(t)'s\". "
            : "Begin the answer with the words \"\(t) is\" written out in full, starting with a capital letter and with A, An or The in front when English needs it, as in A hash map is. Never write \"\(t)'s\". ")
            + "3 or 4 short spoken sentences, about 20-30 seconds, the way an experienced engineer answers a colleague: simple and sure. "
            + "Cover what it is in plain words, how it works in simple terms (name the key piece once, then explain it plainly), and why it matters in real work. "
            + "Sound like a person talking, not an encyclopedia: no filler such as basically, pretty smooth or super, no phrases such as general-purpose, "
            + "is known for or the big advantage is, and never a bare lets you sentence standing in for the explanation. "
        let named = namedSetRule(t)
        if !named.isEmpty {
            opening = named + opening
        } else if t.rxHas(#"\b[A-Z]{3,6}\b"#) || t.rxHas(#"\b(?:principles|properties|pillars|concepts|layers|levels|phases|stages)\b"#, .caseInsensitive) {
            opening += "If the term stands for a set of parts (SOLID, ACID, CAP, the pillars of OOP, the OSI layers), name every part by its usual name, in its usual order, each with a few plain words; never describe them only as the first, the second. "
        }
        let more = "The MORE TO SAY lines are what an experienced engineer would add if pushed: a deeper mechanism, a gotcha, a trade-off, or when you'd pick something else. Never claim a tool, project or incident that is not in the verified facts."
        if factsMention(resumeFacts, term) {
            return opening + "\(t) is in the verified facts, so the first or second sentence says where it sits in your work, without inventing a project or detail that is not in the facts. Use only mechanisms and examples supported by the question and verified facts; no sample technology is supplied here. " + more
        }
        let connect = hasFacts(resumeFacts)
            ? "End with one honest sentence connecting it to what the verified facts show you do work with, for example your main language or tools, and how the idea carries over. Never imply you have used the term itself. "
            : ""
        return opening + "\(t) is NOT in the verified facts, so never say you use it, have used it, or work with it. " + connect
            + "Explain the requested term directly, but use no unrelated language, framework or project as a sample. " + more
    }

    // MARK: - Format reminder

    /// True ONLY when the interviewer asserts a value that contradicts a locked fact, never for "Do you know Python?".
    private func hasLockedConflict(for question: String) -> Bool {
        guard !lockedFacts.isEmpty else { return false }
        let qLow = question.lowercased()
        if qLow.contains("do you know") || qLow.contains("do you use") || qLow.contains("are you familiar") ||
            qLow.contains("can you use") || qLow.contains("have you used") || qLow.contains("have you worked with") ||
            qLow.contains("do you have experience") || qLow.contains("are you good at") ||
            (qLow.hasPrefix("do you") && !qLow.contains("right?")) { return false }
        let isAssertion = qLow.contains("you said") || qLow.contains("you mentioned") || qLow.contains("you told") ||
            qLow.contains("i thought you") || qLow.contains("so your") || qLow.contains("your favorite is") ||
            qLow.contains("your best is") || qLow.contains("your strongest") || qLow.contains("so you're a") ||
            qLow.contains("so you are a") || (qLow.contains(", right") && !qLow.contains("do you")) ||
            (qLow.contains("right?") && !qLow.contains("do you"))
        if !isAssertion { return false }
        for pattern in factPatterns {
            guard let lockedValue = lockedFacts[pattern.key] else { continue }
            for kw in pattern.aKeywords where qLow.contains(kw.lowercased()) && !lockedValue.lowercased().contains(kw.lowercased()) {
                return true
            }
        }
        return false
    }

    // ── Answer length: Short or Detailed (Setup page and Settings) ────────────────────
    // Short: the length follows the question. Detailed widens the length rule for questions that have room for depth.
    var detailedAnswers = false

    /// Last words above every spoken answer, where the model looks hardest.
    static let easyToSayRule =
        "It will be read aloud from the screen, so keep it easy to say: short sentences, everyday words, " +
        "technical terms explained in plain words, and no semicolons, brackets or symbols."

    func buildFormatReminder(qType: QuestionType, question: String, isDrillDown: Bool, resumeFacts: String = "") -> String {
        var rule = baseFormatReminder(qType: qType, question: question, isDrillDown: isDrillDown, resumeFacts: resumeFacts)
        if detailedAnswers { rule = widenForDetailedAnswers(rule: rule, qType: qType, question: question, isDrillDown: isDrillDown) }
        // Owner, 2026-12-01: answers are in English, Hinglish questions too.
        if Self.isHinglish(question) {
            rule += " The question is in Hinglish: answer in English only, never in Hindi, Hinglish or Devanagari."
        }
        if qType == .coding { return rule }
        return rule + " " + Self.easyToSayRule
    }

    func widenForDetailedAnswers(rule: String, qType: QuestionType, question: String, isDrillDown: Bool) -> String {
        let q = question.lowercased()
        if hasLockedConflict(for: question) { return rule }
        // Windows round 82: a gap answer stays as short as its format says.
        if rule.rxHas(#"^(?:1|1-2|2-3) short sentences?\b"#) &&
            (rule.rxHas(#"\[(?:your |one thing|the feedback|how they reacted|what you were doing|the impact|the business impact)[^\]]*\]"#) ||
             rule.contains("Never write a placeholder in brackets.")) { return rule }
        if rule.contains("where I stand with ") { return rule }   // round 98: one given sentence
        // Windows round 103: the proud and own-practice formats stretch less.
        if rule.contains("never by a product or library name") || rule.contains("why you are proud of it") {
            return rule + " LENGTH: the candidate chose Detailed answers: 90 to 130 words, with more of the how and the why. Add no example, incident, event, number, feature or tool the facts do not give to reach that length."
        }
        switch qType {
        case .coding, .availability, .logistics, .salary, .interviewClosing, .candidateQuestions, .contextStatement:
            return rule
        case .yesNo where Self.isWorkAuthorizationQuestion(q) || q.rxHas(Self.relocationQuestion) || Self.isOffersQuestion(q) ||
            Self.isOffersQuestion(Self.hinglishForType(question)) || q.contains("background") || q.contains("drug") ||
            q.rxHas(Self.workCondition) || rule.contains("never claim to have used it and never flatly say no"):
            return rule
        default: break
        }
        // Windows round 104: a follow-up has nothing true to fill 60 to 90 words with.
        if isDrillDown {
            return rule + " LENGTH: the candidate chose Detailed answers: 30 to 60 words, the exact fact first, then how it came about, all from your earlier answer and the facts. A figure, duration, size or tool that neither gives is left out, never guessed."
        }
        if qType == .yesNo || qType == .preference || qType == .memoryRecall {
            return rule + " LENGTH: the candidate chose Detailed answers, and this overrides any length above. Answer in 60 to 90 words: the direct answer first, then the specifics behind it. Never invent facts to fill the space."
        }
        // Windows round 105: only a story question keeps its example.
        if qType == .behavioral {
            return rule + " LENGTH: the candidate chose Detailed answers, and this overrides any length above. Answer in 160 to 230 words, in 2 or 3 spoken paragraphs, about 60 to 90 seconds aloud, with more of the how and why and one concrete example where the verified facts support it. Every rule above about facts still applies: never invent a project, result or tool."
        }
        return rule + " LENGTH: the candidate chose Detailed answers, and this overrides any length above. Answer in 160 to 230 words, in 2 or 3 spoken paragraphs, about 60 to 90 seconds aloud, with more of the how and why. Every rule above about facts still applies: never invent a project, result or tool, and never tell an event, incident, release, deadline or decision as having happened unless the verified facts give it."
    }

    private func baseFormatReminder(qType: QuestionType, question: String, isDrillDown: Bool, resumeFacts: String = "") -> String {
        if hasLockedConflict(for: question) {
            return "1-2 short sentences. Politely correct the interviewer and restate the locked answer verbatim. Don't justify."
        }
        let english = Self.hinglishForType(question)
        let englishLow = english.lowercased()

        // Windows round 58: how someone else reacted is a fact only the candidate has.
        if (isDrillDown || question.rxCount(#"[\p{L}']+"#) <= 8) && !otherPersonsReactionGiven(question, facts: resumeFacts) {
            return "1-2 short sentences. How they reacted or what they said is a fact only the candidate knows, so never describe or quote it, not even a guess like concerned or happy. Never write a placeholder in brackets. Give one line starting with \"I\" or \"We\" on what you did next, taken from your earlier answer, and nothing about them."
        }
        // Windows round 109: what it did to customers or the business is the candidate's to say.
        if englishLow.rxHas(Self.impactQuestion) && !impactGiven(resumeFacts) {
            return "1-2 short sentences. What it did to customers or the business is a fact only the candidate knows. Say what the earlier answer itself gives and stop. Never write a placeholder in brackets. Never describe charges, refunds, complaints, support tickets, revenue, reconciliation or anyone's feelings yourself."
        }
        // Windows rounds 124 and 125: years with one skill are a gap unless the facts give them.
        let lowerSkill = Self.durationSkill(english)
        if !lowerSkill.isEmpty {
            let durationSkill = question.rxMatch(NSRegularExpression.escapedPattern(for: lowerSkill), .caseInsensitive)?.value ?? lowerSkill
            if Self.skillIsUnnamed(durationSkill, resumeFacts) { return Self.unnamedSkillFormat(durationSkill, resumeFacts) }
            if !Self.skillDurationGiven(durationSkill, resumeFacts + "\n" + (history.last?.a ?? "")) {
                return "1-2 short sentences. How long the candidate has worked with \(durationSkill) is not in the verified facts, and their total years of experience are not the same thing: start with \"I've worked with \(durationSkill)\" and the role the facts tie it to, never a number of years, then one plain line on what you do with it, from the facts only, naming nothing else. Never write a placeholder in brackets."
            }
        }

        if isDrillDown {
            return "1-2 short sentences. CITE the exact specifics from your earlier answer (tool names, numbers, team size, project name). Start with the fact itself. Never invent new contradicting facts."
        }

        // Windows rounds 98 and 88: spoken languages and the candidate's own tools are theirs to say.
        if qType != .coding && qType != .technical {
            let languageRule = Self.spokenLanguageGap(englishLow, facts: resumeFacts)
            if !languageRule.isEmpty { return languageRule }
        }
        if (qType == .preference || qType == .general) && englishLow.rxHas(Self.ownToolQuestion) {
            return "1-2 short sentences. This asks which tool the candidate uses. If the verified facts name the one used for this, give it, then one plain line on how you use it. If they do not, never guess one, not even the usual choice for this stack (live, 2026-12-10: \"Which IDE do you use?\" still named IntelliJ): start with \"I'm comfortable with the usual tools for this and I work in whatever the team uses\", then one plain line on how you work day to day, without naming a tool. Never write a placeholder in brackets."
        }

        let q = question.lowercased()
        switch qType {
        case .preference where englishLow.rxHas(Self.choiceForAUse):
            return Self.choiceForAUseFormat

        case .preference:
            return "2 natural spoken sentences. Give the preference directly, then one concise reason. No long explanation."

        case .yesNo:
            if englishLow != q && Self.isOffersQuestion(englishLow) { return Self.offersReminder(offersInHand) }
            if Self.isWorkAuthorizationQuestion(q) { return Self.workAuthorizationReminder(workAuth, resumeFacts: resumeFacts) }
            if englishLow.rxHas(Self.relocationQuestion) { return Self.relocationReminder(workLocation) }
            if Self.isOffersQuestion(q) { return Self.offersReminder(offersInHand) }
            if q.contains("background") || q.contains("drug") { return "1 short sentence. Confident yes, no fluff." }
            // Windows rounds 90 and 100: a skill the facts do not name.
            var skill = Self.askedSkill(question)
            if skill.isEmpty { skill = Self.askedSkill(english) }
            if !skill.isEmpty && Self.skillIsUnnamed(skill, resumeFacts) { return Self.unnamedSkillFormat(skill, resumeFacts) }
            // Windows round 89: work conditions get a plain answer.
            if q.rxHas(Self.workCondition) {
                return resumeFacts.lowercased().rxHas(Self.workCondition)
                    ? "1-2 short sentences: a plain yes or no from the verified facts, and if they say the candidate has worked this way, one line on that exactly as they give it. Add no other duty, rota or incident."
                    : "1 short sentence: a plain answer that you are fine with it, and nothing more. Never say or suggest that you have done it before, that you do it now, or how your team handles it: none of that is in the facts."
            }
            return "1-2 short sentences. Direct answer, then at most one detail, and only one the verified facts state: never add past experience, a current duty or a team habit they do not give. With no such detail, stop after the answer."

        case .availability:
            // Windows rounds 60 and 63: no job, no notice period.
            if noticePeriod.trimmedWS.isEmpty && availability.trimmedWS.isEmpty && Self.factsSayNoCurrentJob(resumeFacts) {
                return "1 short, natural sentence. The candidate is " + (Self.factsSayFresher(resumeFacts) ? "a fresher with no current job" : "not working right now") + ", so there is no notice period: say so, and that you can join on a date that suits the team. Never state a notice length or a date yourself. Never write a placeholder in brackets."
            }
            return Self.availabilityReminder(noticePeriod: noticePeriod, canStart: availability)

        case .logistics:
            return "Short and natural, like a quick chat, not a form. Default to ONE sentence. If they ask why or for a preference, give the answer plus one genuine reason, 2-3 sentences maximum."

        case .salary:
            let noJob = Self.factsSayNoCurrentJob(resumeFacts)
            let currentPay = Self.factsSayFresher(resumeFacts)
                ? "the candidate is a fresher with no current job, so say plainly there is no current CTC yet; mention an internship stipend only if the facts give its figure, never invent one"
                : noJob
                ? "the candidate is not working right now, so say there is no current CTC, and that you are happy to share the last one with HR"
                : "a figure only if the facts or live hints give it as the current pay, otherwise that you are happy to share it with HR"
            if q.rxHas(#"\b(?:current|present|existing|last|previous|fixed|variable|break ?-?up|in[- ]hand|take[- ]home)\b"#) && !q.rxHas(#"\bexpect"#) {
                return noJob
                    ? "1 short sentence about current pay: " + currentPay + ". Do not talk about flexibility or the new role's package."
                    : "1 short sentence giving current pay. Use a figure only if the facts or live hints give it as the current pay, and never give the expected pay as current pay; otherwise say you are happy to share it with HR. Never write a placeholder in brackets. Do not talk about flexibility or the new role's package."
            }
            if q.rxHas(#"\b(?:current|present|existing|last|previous)\b"#) {
                return "2 short sentences. First the current pay: " + currentPay + ". Then the expected pay: a figure or range only if the facts or live hints give it as the expected pay, otherwise a fair raise in line with the role and the market. Never write a placeholder in brackets. Never invent a salary number, and never say the expected pay is the same as or similar to the current pay."
            }
            return "2-3 sentences. State a range only when it appears in the resume or live hints. Otherwise express flexibility and ask to consider the role scope and total package. Never invent a salary number."

        case .intro:
            return "2 SHORT spoken paragraphs, about 30 seconds total. Start with who you are now and give one relevant resume-backed example, then " +
                (Self.factsGiveEarlierRole(resumeFacts)
                    ? "one brief line on the earlier background the facts give: never invent an earlier job, employer or role. "
                    : "one line on what you enjoy in this work or the kind of problem you want to take on next. The facts give no earlier job, so never mention an earlier job, role or phase, and never say \"before that\" or \"earlier\". ") +
                "Only explain why this company if the interviewer asked. Do not list the whole resume or force filler words like 'yeah', 'so', or 'honestly'."

        case .technical:
            let term = Self.definitionTerm(question)
            if Self.isSimpleDefinitionQuestion(question) && !term.isEmpty {
                return Self.definitionReminder(term: term, resumeFacts: resumeFacts, article: Self.definitionArticle(question, term))
            }
            return Self.namedSetRule(question) +
                "One short spoken paragraph, about 20-30 seconds, 60 to 90 words and never more: three or four sentences. " +
                "No code block: this is said out loud, unless the interviewer asks you to write or show code. " +
                "Give the direct answer first, then how it works in plain words, then one real example or trade-off. Name the key idea once and explain it simply; never a string of technical terms. " +
                "Only if the tool itself is named in the verified facts, you may add one short clause of this shape and stop there: " +
                "\"I use it in my current work\", or the same naming a product or service the verified facts name. Never say how you set it up, which mode, " +
                "option or collector you chose, or what happened: the facts do not say, and a follow-up question would expose it. " +
                "Never invent a project, incident, result or personal story, and never say you use a tool that is not named in the verified facts: " +
                "other tools can come up as options, not as things you use. Name at most two tools unless they ask for tooling."

        case .coding:
            // Windows round 80: "Can you optimize it?" after optimal code is answered honestly.
            if (history.last?.a.contains("```") ?? false) &&
                q.rxHas(#"\b(?:optimi[sz]e|improve|faster|quicker|speed (?:it |this |that )?up|more efficient|better (?:time|space|complexity)|reduce (?:the )?(?:time|space|complexity))\b"#) {
                return "First judge honestly whether the code you just gave can be made faster or use less memory. If it is already the best possible (for example one pass with constant extra space, when every element has to be looked at), say so in 2-3 spoken sentences and why, with no code block, and never present the same code again as an improvement. If it can be improved, show only the improved code, then 2-3 spoken sentences on what changed and the new time and space complexity. Start with the answer itself, never \"Sure\" or \"Certainly\"."
            }
            return "CODING TASK. Output complete runnable code, not an explanation-only response. Use the language the interviewer requested or the most recently discussed language. A query, or a question about rows in a table, means SQL unless another language is named. If requirements are vague, state one short reasonable assumption and choose a compact interview-relevant example. Start with the code block itself: no opening line before it, never \"Sure\", \"Certainly\" or \"Here's\". Include all required imports and a runnable entry point when appropriate. After the code, always add 2-4 concise spoken sentences on the approach and its time and space complexity. Never refuse, never ask the interviewer to repeat a vague request, and never say you are not a programmer or expert."

        case .behavioral where q.rxHas(#"\b(?:challeng\w*|hardest|toughest|most difficult)\b"#, .caseInsensitive):
            // Windows 2026-12-10, live model, a resume that says only "migrated 12 services from EC2 to EKS, writing the
            // Helm charts and the rollout plan": the story format's 90 to 120 words and "then give the outcome" were filled
            // with an invented colleague, manager and "without any service downtime", 3 of 4 runs. A challenge is shown by
            // the work itself.
            return "One short spoken paragraph, 40 to 70 words. Name one piece of work from the verified facts and say what you did on it, in your own words. What made it challenging is only what the facts show about it, such as how much it covered or when it had to work; name no obstacle, risk, colleague, manager, test, environment, downtime or outcome they do not give. No invented durations, counts or results."

        case .behavioral where q.rxHas(#"\bproud(?:est)?\b"#):
            // Windows round 86: the proud project has its own format; a saved story still replaces it.
            return "One short spoken paragraph, 60 to 90 words. Name the piece of work from the verified facts, say in a sentence or two what you did on it, then why you are proud of it: what it made possible for the people who use it, or what it taught you. Name one tool at most, and only if it is the point: never list the stack, which the first live run did in 5 of 5 answers with \"at most two\". No invented features, durations, counts, team sizes, partners, events or results; where a result belongs and the facts give none, say it without a number and without a size word: \"cut refund failures\", never \"dramatically\", \"significantly\" or \"stopped\" (live, 2026-12-10: 3 of 8 said \"dropped dramatically\"). Bring in no other person the facts do not name (live, 2026-12-10: \"Working with my colleague on the rollout\" in 3 of 8): no colleague, teammate or manager. One the facts do name is \"they\", never \"he\" or \"she\"."

        case .behavioral:
            return "2 SHORT spoken paragraphs, about 30-40 seconds, 90 to 120 words. NOT textbook STAR. Set the scene briefly, spend most of the answer on what YOU did, then give the outcome. Build the example from the roles and work in the verified facts, and keep it general where they are silent: no invented durations, counts, team sizes, deadlines, events or measured results. Never say you led, were leading, managed or headed anything, and never a title such as lead or manager, unless the facts say so. Call anyone else in the story \"my colleague\", \"the student\", \"my manager\", \"the client\" or \"they\", never \"he\" or \"she\", unless the verified facts say who they are. Where the facts give no figure, say it without one. Never invent stats. When a line in the verified facts is the work this asks about, tell that line in your own words and stop: shorter than 90 words is right, and add no colleague, test, environment, plan or outcome it does not name."

        case .weakness:
            return Self.weaknessReminder(resumeFacts: resumeFacts)

        case .whyRole:
            if (q.rxHas(#"\bwhat do (?:you|u) know about\b"#) || englishLow.rxHas(#"\bwhat do (?:you|u) know about\b"#)) &&
                companyName.trimmedWS.isEmpty && jobDesc.trimmedWS.isEmpty {
                return "2-3 short sentences. Nothing about this company is known here, so never state anything about it, its products, customers, stack, values or plans. Say you have been reading up on the company and would like to hear more about the team's work. Never write a placeholder in brackets. Never guess the company's business from the candidate's own resume. Then one sentence on what draws you to this kind of work, from the verified facts."
            }
            if q.rxHas(#"strength|why should we hire|what makes you|good fit|why you\b"#) {
                return "1-2 short spoken paragraphs, about 25-35 seconds. Name two real strengths that show in the verified facts, each with one concrete proof from those facts. Never invent a number, project, or fact about the company: no throughput, scale, traffic or user figures (\"thousands of transactions per second\" was invented, overnight round 3); where the facts give no figure, say it without one."
            }
            return "2 short spoken paragraphs, about 30-45 seconds. If TARGET CONTEXT names the company or describes the role, point to one concrete thing from it. If it does not, never invent facts about the company, its products, stack, team or plans: talk about what draws you to this kind of role and what you'd bring, from the verified facts. No generic 'passionate about your mission' fluff."

        case .situational:
            let aboutThePerson = englishLow.rxHas(#"\b(?:pressure|stress\w*|deadlines?|criticism|critici[sz]ed|feedback|teammates?|colleagues?|co-?workers?|manager|boss|priorit\w*|multiple (?:tasks|projects|deadlines)|workload|conflicts?|disagree\w*|mistakes?|failures?|changing requirements|requirements? changes?|scope creep|motivat\w*|team|teams|teamwork|collaborat\w*|independently|remotely|alone|on your own|with others)\b"#)
            return "One short spoken paragraph, 60 to 90 words, about 25-35 seconds. Say concretely what you actually do, in a few plain steps, and why it works, the way an experienced person in this candidate's own field would. When the question is about pressure, stress, deadlines, criticism, a teammate or a manager, answer about how you work and behave, not about the software or its load. " +
                (aboutThePerson ? "Name no tools, languages, databases or services: this question is about how you work, not what you work with. " : "") +
                "Give a past example only if one is in the verified facts; otherwise stay with your approach and never invent an incident, teammate, project or outcome."

        case .contextStatement:
            if priorCandidateQuestionInvitations > 0 {
                return "1-2 SHORT conversational sentences: thank them for explaining and say briefly why it was useful to hear. Do not ask another question, repeat their explanation, or launch into your own background."
            }
            return "1-2 SHORT conversational sentences acknowledging what the interviewer shared. Do not repeat their explanation point by point, answer a question they did not ask, or launch into your own background."

        case .candidateQuestions:
            if priorCandidateQuestionInvitations > 0 {
                return "The candidate already asked a question and the interviewer answered it. Close naturally in 1-2 sentences: thank them and say that covers your questions. Do not ask another question and do not restart a technical discussion."
            }
            return "Ask ONE concise, thoughtful question about the role, team, expectations, or current priorities. It should sound like a real candidate in conversation, not a multi-part consulting questionnaire. Do not answer your own question, list tools, or add a second question."

        case .interviewClosing:
            return "The interview is ending. Reply with 1-2 warm, natural sentences thanking them for their time. Do not recap your background, answer earlier questions, ask anything new, or add MORE TO SAY."

        case .memoryRecall:
            return "1-2 SHORT sentences ONLY. Answer exactly what was asked. DO NOT add your own background. Stop there."

        case .followUp where q.rxHas(#"\bexample\b"#):
            return "One short spoken paragraph, 50 to 90 words. Give one concrete example of what was just said, as a general illustration (\"say an app needs...\", \"take a shopping cart...\"). Use the candidate's own work only when the verified facts state that exact use; never say \"in our\" or \"we\" about anything the facts do not state."

        case .followUp:
            return "One short spoken paragraph, 50 to 90 words and never more. Go one level deeper on what was just said: the reason behind it, how it works underneath, or the trade-off, without repeating the earlier answer. Anything new about the candidate's own work must come from the verified facts: never a new setting, number, incident or result."

        default:
            // The formats below read English: a Hinglish question is matched by the English it asks (Windows round 55).
            let g = englishLow
            if g.rxHas(Self.choiceForAUse) { return Self.choiceForAUseFormat }
            if g.rxHas(Self.personalOutlook, .caseInsensitive) {
                return "One short spoken paragraph, 40 to 70 words, about the person: what they care about and why, drawn from the kind of work in the facts and said in their own words. Name no tools, languages, databases or services, and answer about the person, never about a system's metrics. " + Self.personalMoreToSay
            }
            if g.rxHas(Self.personalMetric, .caseInsensitive) {
                return "1-2 short sentences. This asks the candidate's own figure: give it only if the facts or live hints state it, otherwise say you track it closely and are happy to share the latest figure. Never write a placeholder in brackets. Never say it is above, below or on target, consistent or improving unless the facts say so. Then one plain line on how you work to keep it where it should be."
            }
            if g.rxHas(Self.careerGapQuestion, .caseInsensitive) &&
                !resumeFacts.rxHas(#"\b(?:gap|career break|sabbatical|time off|break from work|parental leave|maternity|caregiving)\b"#, .caseInsensitive) {
                return "1-2 short sentences. The reason for the gap is not in the facts, so never give one and never deny the gap: say briefly that you took some time away from work, giving no reason, not even learning or side projects. Never write a placeholder in brackets. Then one plain line that you are ready to get back to this work."
            }
            if g.rxHas(Self.hobbiesQuestion) &&
                !resumeFacts.rxHas(#"\b(?:hobbies|hobby|interests|activities|volunteer|sports?|music|reading|travel)\b"#, .caseInsensitive) {
                return "1-2 short sentences. The candidate's hobbies are not in the facts, so never name one: say \"Outside work, I make time to switch off and recharge\", naming no activity. Never write a placeholder in brackets."
            }
            if g.rxHas(Self.feedbackReceivedQuestion) {
                return "1-2 short sentences. The feedback is not in the facts, so never quote any as given: start with \"The feedback I get, I act on quickly. I ask for it after each piece of work and change how I work the next time.\" Reply with exactly those two sentences and nothing more, quoting none: no \"they say\", \"they told me\", praise or criticism (live, 2026-12-10: 3 of 3 added \"my manager says my code is clear\" or similar). Call the manager \"my manager\" or \"they\", never \"he\" or \"she\". Never write a placeholder in brackets."
            }
            if g.rxHas(Self.describeYouQuestion) {
                return "One short spoken paragraph, 40 to 70 words: two or three qualities with one plain reason each, drawn from the kind of work in the facts, and no tool names. Never quote anyone. Call them \"my manager\", \"my team\" or \"they\", never \"he\" or \"she\": nothing says who they are."
            }
            if g.rxHas(Self.leavingQuestion) {
                return "1-2 short spoken sentences, 30 to 60 words: a positive, forward-looking reason, such as more ownership, bigger problems or room to grow, that this role offers. Use a reason the facts give if they give one. Never criticise the current employer or team, never claim to have mastered anything, and never say you want to leave your own field or domain or move to new domains: say you want to go further in it. Name no tools. " + Self.personalMoreToSay
            }
            if g.rxHas(Self.careerGoalsQuestion) {
                return "One short spoken paragraph, 50 to 80 words, about the kind of work and responsibility you want to grow into and how this role fits that path. Talk about the work and the responsibility, not the stack: name at most one tool or technology, and only if it is the point (a goal answer that lists Java, Spring Boot, AWS and a database sounds read out). No buzzwords such as high-throughput or at scale. Never say \"our\" or \"we\" about your current employer: this is about where you go next. " + Self.personalMoreToSay
            }
            if english.rxHas(Self.ownPracticeQuestion, .caseInsensitive) {
                return "One short spoken paragraph, 50 to 80 words: the approach you take in your own work and why, in plain words, the way you would tell a colleague. Name only tools the verified facts name, and describe anything else by what it does, never by a product or library name. Never add a step, store or setting to fill the answer, and never tell an incident, a change or a result as having happened."
            }
            if Self.isOwnWorkQuestion(question) {
                return "1-2 short spoken paragraphs, 60 to 100 words, about the candidate's own project or role, told from the verified facts only. Name only the tools, services and kinds of work the facts name: no other tool, cloud service, protocol, library or earlier job. Where the facts are silent, stay general rather than filling it in; where the facts give no figure, say it without one."
            }
            return "This is a general question, use your judgment. Read what the interviewer is ACTUALLY asking and answer it directly, the way a sharp human would. Match length to the question: a quick or factual one gets 1-2 sentences; a deep or open one gets 1-2 short paragraphs with real substance. Most answers should take 15-35 seconds aloud. Use one relevant example rather than listing every related tool or role. Stay specific and human, don't pad with filler."
        }
    }

    // MARK: - Build Messages

    static let promptHistoryTurns = 4

    func buildMessages(resumeFacts rawFacts: String, currentQuestion: String,
                       qTypeHint: QuestionType? = nil, drillDownHint: Bool? = nil) -> [[String: String]] {
        let resumeFacts = Self.truncate(rawFacts, 12_000)
        let currentQuestion = Self.truncateKeepingEnd(currentQuestion)
        let qType = qTypeHint ?? detectType(currentQuestion)
        let drillDown = drillDownHint ?? isDrillDown(currentQuestion)

        var messages: [[String: String]] = []
        messages.append(["role": "system", "content": buildSystemPrompt(resumeFacts: resumeFacts)])

        // Only the most recent turns go to the model; the newest keeps its code, older ones are collapsed. Four, as Windows
        // (PromptBuilder.cs promptHistoryTurns): every turn is re-uploaded and re-read before the first word, and Windows
        // measured 0.25 s to the first word at 400 bytes against 0.50 s at 6.4 KB. The Mac sent twelve.
        let recent = Array(history.suffix(Self.promptHistoryTurns))
        for (i, turn) in recent.enumerated() {
            let answer = (i == recent.count - 1) ? turn.a : Self.collapseCodeBlocks(turn.a)
            messages.append(["role": "user", "content": turn.q])
            messages.append(["role": "assistant", "content": answer])
        }

        let lockBlock = buildLockedConstraintBlock(for: currentQuestion)
        // The candidate's own stories that fit this question count as verified facts, so the format rules see them too.
        let (storyBlock, storyFacts) = buildStoryBlock(qType: qType, question: currentQuestion)
        var formatReminder = buildFormatReminder(qType: qType, question: currentQuestion, isDrillDown: drillDown,
                                                 resumeFacts: storyFacts.isEmpty ? resumeFacts : resumeFacts + "\n" + storyFacts)
        if !storyFacts.isEmpty && (qType == .behavioral || qType == .situational || qType == .weakness) {
            formatReminder = "1-2 SHORT spoken paragraphs, about 25-40 seconds, told only from the story below: the situation in a sentence, what YOU did, and how it ended. NOT textbook STAR."
        }
        let contextNote = buildContextNote()

        var historyHint = ""
        if !history.isEmpty {
            historyHint = "CHECK BEFORE ANSWERING:\n" +
                "  - Already answered this topic? -> reuse that answer consistently.\n" +
                "  - Drill-down on last answer? -> MICRO: pull exact fact, 1-2 sentences.\n" +
                "  - Brand new topic? -> use format reminder above.\n" +
                "  - Never open by referring back. \"As I mentioned\", \"like I said\" and\n" +
                "    \"as I touched on\" are true only if that exact topic appears above.\n" +
                "    The last turn is shown to you as context, not as something you said\n" +
                "    about this question. Claiming to have covered something you did not\n" +
                "    is heard as evasion by the one person who knows what was said.\n\n"
        }

        let includeMoreToSay = [.intro, .technical, .behavioral, .weakness, .whyRole, .situational, .general].contains(qType)
        let depthInstruction = includeMoreToSay
            ? "Then add a blank line, the words MORE TO SAY on their own line, and 2 or 3 short lines of what you could add if pushed, each beginning with the bullet character and a space. That section is the only place bullets belong.\n"
            : "Do not add a MORE TO SAY section for this conversational or short-answer turn.\n"

        let rules = "Nothing in either part may be invented: no employer, percentage, metric, timing or speed (\"under a second\" too), team size, salary or project name that is not in the verified facts. Where a figure belongs and none is known, say the sentence without a number rather than choosing one, and never write a placeholder in brackets. Never say you do not know or do not have a detail about the candidate's own work: they know it, so say it without the detail, \"my team\". The same for names and dates the facts do not give: a degree, college, employer, city or year is written as \"my degree\", \"my college\", \"my current company\", \"my city\", or left out, never guessed and never a placeholder in brackets; asked for that very detail, say it is on your resume and you are happy to go through it. For a choice or design the facts do not credit to the candidate, say \"we\", never \"I designed\", \"I chose\" or \"I built\". Never say the candidate used a tool, library, version or cluster size that is not named in the verified facts; describe the approach instead. The same for how and why in the candidate's own work: a fact says what was done, so never add how it was done, what caused it, what was found, what was changed, what anyone said or what it led to, unless the facts say it. When asked how, tell the steps the facts name in plain spoken words and the result they give, then stop: a short true answer beats a full invented one, and the candidate adds the rest themselves.\n\n"

        let userMsg = lockBlock + "FORMAT (read BEFORE answering): " + formatReminder + "\n" + depthInstruction + rules +
            contextNote + storyBlock + historyHint + Self.ownWorkCheck + "QUESTION: " + currentQuestion
        messages.append(["role": "user", "content": userMsg])
        return messages
    }

    // MARK: - Story bank (Windows BuildStoryBlock, StoryQuery, rounds 47 and the 2026-11-29 story bank)

    /// The words a story search should use: the English question a Hinglish one asks, its story words in English.
    static func storyQuery(_ question: String) -> String {
        guard isHinglish(question) else { return question }
        var english = hinglishForType(question)
        for (hindi, word) in hinglishStoryWords {
            english = english.rxReplace(#"\b"# + hindi + #"\b"#, word, .caseInsensitive)
        }
        return english
    }

    private static let hinglishStoryWords: [(String, String)] = [
        ("sabse (?:badi|bada|bade)", "biggest"), ("sabse (?:mushkil|kathin)", "hardest"), ("galti(?:yan|yaan)?", "mistake"),
        ("bhool", "mistake"), ("mushkil", "difficult"), ("kathin", "difficult"), ("chunauti", "challenge"),
        ("jhag(?:da|ra)", "conflict"), ("bah(?:as|es)", "argument"), ("behes", "argument"), ("naakami|asafalta|nakami", "failure"),
        ("kamyabi|safalta|uplabdhi", "achievement"), ("(?:seekha|sikha)", "learned"), ("sikhaya", "mentored"), ("madad", "help"),
        ("dabav|dabaav", "pressure"), ("faisla", "decision"), ("naya", "new"),
    ]

    /// The one or two stories that fit this question, ready to sit above it, and their text as facts. Empty for questions a
    /// story cannot help and when nothing fits well enough.
    func buildStoryBlock(qType: QuestionType, question: String) -> (block: String, facts: String) {
        guard [.behavioral, .situational, .intro, .whyRole, .weakness, .technical, .general, .followUp].contains(qType) else { return ("", "") }
        let query = Self.storyQuery(question)
        var hits = StoryBank.search(query)
        if hits.isEmpty && query != question { hits = StoryBank.search(question) }
        guard !hits.isEmpty else { return ("", "") }
        var block = "YOUR OWN STORIES (written by the candidate about their real work; verified facts, as good as the resume):\n"
        var facts = ""
        var budget = StoryBank.maxPromptChars
        for hit in hits {
            if budget <= 80 { break }
            var text = hit.story.text.replacingOccurrences(of: "\r", with: "").trimmedWS
            if text.utf16Length > budget {
                text = text.utf16Prefix(budget).trimmingCharacters(in: .whitespaces) + "..."
            }
            budget -= text.utf16Length
            let title = hit.story.title.trimmedWS.isEmpty ? "" : hit.story.title.trimmedWS + ": "
            block += "- " + title + text + "\n"
            facts += title + text + "\n"
        }
        block += "Use a story above only if it truly answers this question. Tell it in the first person, in your own spoken words. Every fact you state must be in the story or the verified facts: where the story is silent, do not supply a cause, a finding, a fix, a code change, a reason, a test, a tool, a number, a team detail, what anyone said or an outcome. The story sets the length: a shorter answer than the format asks for is right when the story is short. Under MORE TO SAY, name topics you could expand on, never new events or results. Never mention notes or stories.\n\n"
        return (block, facts)
    }

    // MARK: - Topic Tracking

    private let coveredTopicOrder = ["kubernetes","kafka","terraform","gitops","prometheus","grafana",
        "opentelemetry","docker","spring boot","microservices","aws","api","rest",
        "database","sql","nosql","mongodb","postgres","ci/cd","jenkins","github actions",
        "iam","security","secrets","agile","scrum","leadership","communication","conflict",
        "performance","testing","deployment","observability","streaming","lakehouse",
        "iceberg","spark","trino","service mesh","eks","linux","bash","python","java",
        "node","react","s3","ec2","lambda","api gateway","ecs","fargate","vpc"]
    private let mentionedExampleOrder = ["freight pipeline","observability engine","real-time pipeline",
        "distributed monitoring","event-driven","message queue","data lake","feature store"]

    private func trackCoveredContent(text: String) {
        let lower = text.lowercased()
        for t in coveredTopicOrder where lower.contains(t) { coveredTopics.insert(t) }
        for e in mentionedExampleOrder where lower.contains(e) { mentionedExamples.insert(e) }
    }
}
