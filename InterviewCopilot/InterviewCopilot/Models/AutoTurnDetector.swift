import Foundation
import AppKit      // NSSpellChecker — the system dictionary

// ══════════════════════════════════════════════════════════════════════════
// AutoTurnDetector — decides whether what was just heard is worth answering,
// so the answer can appear with nothing pressed.
//
// WHY THIS EXISTS: pressing a key while the interviewer watches is the exact
// thing this product exists to avoid. Manual push-to-talk means the candidate
// looks down, finds a key, and is visibly operating something mid-conversation.
//
// WHEN the speaker stopped is no longer decided here. The recogniser has the
// waveform and reports real acoustic silence; MainViewModel acts on that. The
// only judgement left is about MEANING — is this a question, and have we
// already answered it? — which is genuinely a text problem.
//
// A second, text-timing copy of the turn logic used to live in this file:
// silence thresholds, a growth clock, a submitting latch. Nothing has called it
// since the acoustic signal took over, so tuning those numbers changed nothing
// while looking exactly like it should. It is gone. What is left is the part
// that actually runs.
// ══════════════════════════════════════════════════════════════════════════

struct AutoTurnDetector {
    /// One listening mode (Windows 1.0.45): the candidate's own words (microphone only) are never a question while an interviewer
    /// has been heard in the last ten minutes. Alone, practising, they are. Only with the microphone on.
    static func ignoreCandidateTurn(micOn: Bool, source: String, lastInterviewerAt: Date, now: Date = Date()) -> Bool {
        micOn && source == "candidate" && now.timeIntervalSince(lastInterviewerAt) < 600
    }


    /// A repeat of the same question inside this window is the tail of the one already
    /// answered, not the interviewer asking twice.
    static let duplicateWindow: TimeInterval = 12

    // MARK: - State
    private(set) var lastSubmitted = ""
    private(set) var lastSubmittedAt = Date.distantPast

    /// Accept an utterance unless it repeats the one just answered.
    mutating func acceptUtterance(_ question: String, now: Date = Date()) -> Bool {
        let normalized = Self.normalize(question)
        // Nothing said is nothing to answer. Accepting it would also overwrite the question
        // just answered, so the duplicate guard would stop recognising a real repeat of it.
        guard !normalized.isEmpty else { return false }
        if normalized.caseInsensitiveCompare(lastSubmitted) == .orderedSame,
           now.timeIntervalSince(lastSubmittedAt) < Self.duplicateWindow {
            return false
        }
        lastSubmitted = normalized
        lastSubmittedAt = now
        return true
    }

    /// Forget what was last answered.
    ///
    /// A duplicate is only a duplicate within one continuous stretch of listening. After a
    /// mode change or a new session, the same question asked again is a genuine question —
    /// not the tail of the one before it. Carrying the guard across made switching from
    /// Interview Auto to Practice Auto and re-asking silently do nothing for 12 seconds.
    mutating func forgetLastAnswered() {
        lastSubmitted = ""
        lastSubmittedAt = .distantPast
    }

    /// Speech that has been judged, is not a question, and never will become one — so the
    /// app must step PAST it instead of carrying it into the next turn.
    ///
    /// The transcript accumulates by design. Inside one turn that is right: a speaker who
    /// pauses mid-question must still get their whole question answered. Across turns it is
    /// fatal. In Practice Auto the candidate says the answer out loud — that is the entire
    /// point of the mode — and none of it is a question, so none of it is ever consumed. The
    /// pile grows, and the moment it carries two full stops with no interrogative in its
    /// opening six words, `isLikelyCompleteQuestion` rejects it and keeps rejecting it: every
    /// later question is glued on and thrown out with it. The app goes permanently deaf until
    /// New Session, which from the user's chair looks like a 7KB latest.txt holding their
    /// entire rehearsal and an app that stopped responding.
    ///
    /// Two ways to be sure the speech is spent, both deliberately conservative so half a
    /// question in flight is never discarded:
    static func isSpentSpeech(_ text: String) -> Bool {
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return false }
        let words = q.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted.subtracting(CharacterSet(charactersIn: "'")))
            .filter { !$0.isEmpty }
        // A question still being formed is SHORT. Speech this long has been running for a
        // while and is not the first half of something incoming — and this is the bound that
        // makes an unbounded pile impossible no matter what the recogniser does with its file.
        if words.count >= 25 { return true }
        // Otherwise only step past it once the speaker has plainly finished the sentence.
        guard let last = q.last, last == "." || last == "!" else { return false }
        return words.count >= 6
    }

    /// Is this transcript shredded into one- and two-word fragments — the shape the
    /// recogniser produces when what it is hearing is not the language it was told to
    /// expect, or is a conversation happening somewhere in the room?
    ///
    /// The engine is configured for English and will map ANY speech onto English words. Talk
    /// to it in Telugu, or let a phone call carry across the room, and it emits confident
    /// nonsense: "CST. Slot. Oh . evening on the . All 12 . Morning. Slot . All . 12 p m on .
    /// Okay." Nothing in the question heuristics rejects that — it is punctuated, it has
    /// plenty of words — so it was answered, and every one of those answers cost a credit.
    ///
    /// Real speech, however badly punctuated, still runs several words between full stops.
    /// Counting that ratio catches the noise without needing to know which language it was.
    /// Speech that is not English, transcribed as English anyway.
    ///
    /// The recogniser is configured for English and maps whatever it hears onto English
    /// words, so a Telugu conversation across the room arrives as confident nonsense with
    /// ordinary punctuation. Every structural test passes it: it has words, a verb-ish
    /// shape, a full stop. isFragmentedNoise only catches the confetti case — twelve words
    /// and five full stops — so a six-word burst went straight through and was answered,
    /// at a credit each time.
    ///
    /// This asks a different question: are these English WORDS at all? Foreign speech
    /// forced through an English recogniser produces tokens no dictionary contains, while a
    /// technical question is made of real words even when the jargon is unusual.
    ///
    /// Measured before choosing 0.40, on real phrasings rather than invented ones:
    ///
    ///     worst legitimate     0.22   "Tell me about your work at Zomato and Swiggy"
    ///                          0.11   "How does OAuth2 PKCE differ from the implicit flow"
    ///                          0.10   "Explain gRPC protobuf serialization ..."
    ///     best foreign         0.56   "cara na the me la vata cheppu ela unnav"
    ///                          1.00   "ela unnaru meeru cheppandi konchem"
    ///
    /// Proper nouns and jargon are what would make a dictionary test misfire, so they are
    /// what it was tuned against. An earlier attempt using function-word ratio was discarded
    /// because it could not separate them: "Explain TCP three way handshake" scored 0.20
    /// and the worst nonsense 0.22, so any threshold rejected real questions.
    ///
    /// Below five words this abstains. A short burst has too few tokens for a ratio to mean
    /// anything, and a wrongly discarded question mid-interview is worse than a wasted credit.
    static func looksLikeForeignSpeech(_ text: String) -> Bool {
        let words = text.components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count > 1 }
        guard words.count >= 5 else { return false }
        let checker = NSSpellChecker.shared
        var unknown = 0
        for w in words {
            let r = checker.checkSpelling(of: w, startingAt: 0, language: "en",
                                          wrap: false, inSpellDocumentWithTag: 0, wordCount: nil)
            if r.location != NSNotFound { unknown += 1 }
        }
        return Double(unknown) / Double(words.count) >= 0.40
    }

    /// The candidate reading the app's own answer aloud, rather than anyone asking something.
    ///
    /// With one listening mode the microphone is always open, so this is load-bearing: every
    /// answer the candidate reads comes straight back as a transcript, and without this the
    /// app answers its own answer, replaces the text they are half-way through reading, and
    /// charges for it.
    ///
    /// Judged by WORD ORDER, not vocabulary. Both earlier versions counted shared words, and
    /// a follow-up question shares words with the answer it follows by nature — "What
    /// blockers did you usually run into with the team" has five of its seven content words
    /// in the answer on screen and was discarded as an echo. Reading aloud reproduces
    /// sequence, even paraphrased and with recogniser errors; a follow-up borrows isolated
    /// words. A five-word phrase match was not safe either: "How do you make sure your
    /// changes don't break anything else" quotes a phrase straight out of the answer and is a
    /// real question.
    ///
    /// Share of adjacent word pairs that also occur in the previous question + answer,
    /// measured before choosing 0.66:
    ///
    ///     read-backs, incl. SESSION 62 and 66 verbatim     0.75 - 1.00
    ///     follow-ups and new questions                     0.00 - 0.57
    ///
    /// Filler words are dropped first, since the recogniser inserts them into read speech.
    /// Below five words it does not judge: too few pairs for a ratio to mean anything, and
    /// swallowing a real follow-up is worse than one repeated answer.
    ///
    /// - Parameter secondsSinceAnswer: how long ago the last question was submitted. The same
    ///   question again is an echo only while that echo can still be arriving (duplicateWindow).
    ///   After that it is the interviewer asking again, and it was being ignored for good:
    ///   "How would you design a rate limiter?", asked a second time a minute later, got no
    ///   answer at all (found by testing, 2026-10-01). Reading the ANSWER aloud is a different
    ///   test below and has no time limit.
    static func isEchoOfPrevious(_ text: String, lastQuestion: String, lastAnswer: String,
                                 secondsSinceAnswer: TimeInterval = 0) -> Bool {
        // The same question again, at any length, before the floor below. "So what is Java"
        // straight after "What is Java" has only four words and must still be caught.
        let a = strippedForRepeat(text), b = strippedForRepeat(lastQuestion)
        if !a.isEmpty, a == b, secondsSinceAnswer < duplicateWindow { return true }

        let spoken = readBackTokens(text)
        guard spoken.count >= 5 else { return false }
        // Past the window the QUESTION is no longer a thing to echo, only the answer is: the
        // interviewer asking it again must not look like it is being read back.
        let ref = readBackTokens((secondsSinceAnswer < duplicateWindow ? lastQuestion + " " : "") + lastAnswer)
        guard ref.count >= 2 else { return false }
        var refPairs = Set<String>()
        for i in 0..<(ref.count - 1) { refPairs.insert(ref[i] + " " + ref[i + 1]) }
        var shared = 0
        for i in 0..<(spoken.count - 1) where refPairs.contains(spoken[i] + " " + spoken[i + 1]) {
            shared += 1
        }
        return Double(shared) / Double(spoken.count - 1) >= 0.66
    }

    private static func readBackTokens(_ s: String) -> [String] {
        let fillers: Set<String> = ["um", "uh", "yeah", "so", "like", "okay", "ok", "hmm",
                                    "hey", "well", "actually"]
        return s.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty && !fillers.contains($0) }
    }

    /// Normalised for repeat-detection: every word kept, leading filler removed. Unlike
    /// normWords this keeps short words — "is" and "of" are exactly what distinguishes
    /// "what is java" from "what of java", and dropping them is how a repeat became invisible.
    /// Remove an opening pleasantry, keeping whatever real question follows it.
    ///
    /// From SESSION 64: "Hello How are you What is Java" was answered "Doing really well,
    /// thanks! Excited to be here" — the greeting was answered and the question thrown
    /// away. The owner then asked twice more, and those repeats look like the bug but are
    /// the symptom: he was reacting to an answer that ignored him.
    ///
    /// A greeting alone is still a greeting and still gets a warm reply — this only strips
    /// when something substantial remains after it, so "Hello, how are you?" is untouched
    /// while "Hello, how are you, what is Java?" becomes "what is Java".
    static func stripLeadingPleasantries(_ text: String) -> String {
        let withoutTakeBacks = strippingTakeBacks(text)
        if withoutTakeBacks != text { return stripLeadingPleasantries(withoutTakeBacks) }
        let greeted = stripGreetings(text)
        // "Can you hear me? Great. Tell me about yourself.": the call check and the acknowledgement in front go too, so the
        // question is what is judged (Windows AutoTurnRules.DropLeadingAcknowledgements, 2026-11-29).
        let dropped = InstantReplies.dropLeadingAcknowledgements(greeted)
        return dropped != greeted && dropped.split(separator: " ").count >= 2 ? dropped : greeted
    }

    /// Taking back what was said just before the question ("Actually, wait. Skip that. What is
    /// UDP?") is not part of what is asked, and it was being shown and sent as if it were.
    /// Punctuation between the words is ignored, because the recogniser puts it anywhere.
    /// Never strips down to less than a question: two words have to remain.
    static func strippingTakeBacks(_ text: String) -> String {
        let pattern = #"^(?:[\s,.!?-]*(?:actually|oh|um|uh|ok|okay)?[\s,.!?-]*(?:wait|hold on|never ?mind|scratch that|skip that|forget that|forget it|sorry(?: about that)?)(?![A-Za-z']))+[\s,.!?-]*"#
        guard let range = text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) else { return text }
        let rest = String(text[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        return rest.split(separator: " ").count >= 2 ? rest : text
    }

    private static func stripGreetings(_ text: String) -> String {
        // Longest first: "how are you doing" must be tried before "how are you".
        let openers = ["good morning", "good afternoon", "good evening",
                       "nice to meet you", "how are you doing today", "how are you today",
                       "how is your day going", "how's your day going", "how is your day",
                       "how's your day", "how are you doing", "how are you",
                       "how is it going", "hows it going", "thanks", "thank you",
                       "hello", "hi", "hey", "yeah", "okay", "ok", "so"]
        // The front is trimmed, never the end, and the words keep their own case. This used to
        // trim both ends of a lowercased copy and return THAT, so the question went to the
        // model as "today? tell me about yourself" — no capitals, and the question mark on
        // its last word gone. Measured live, 2026-09-15.
        let separators = CharacterSet(charactersIn: " .,!?-–—")
        func trimmingFront(_ s: Substring) -> Substring {
            s.drop(while: { $0.unicodeScalars.allSatisfy { separators.contains($0) } })
        }
        var out = trimmingFront(Substring(text))
        var changed = true
        while changed {
            changed = false
            let lead = out.lowercased()
            // Lowercasing can change the length of a few non-English letters, and the cut
            // below counts characters, so only strip when the two line up.
            guard lead.count == out.count else { break }
            for o in openers where lead.hasPrefix(o) {
                // Only a word boundary counts: "hi" must not eat the front of "history".
                let after = lead.dropFirst(o.count)
                guard after.isEmpty || after.first == " " || after.first == "," ||
                      after.first == "." || after.first == "?" || after.first == "!" else { continue }
                // A thanks followed by "for" or "to" is kept (Windows rounds 30 and 31): "Thank you for your time." is the
                // goodbye, "Thanks to garbage collection..." is the topic. A whole "Thank you for that." goes later, with the
                // other spoken lead-ins (PromptBuilder.dropSpokenLeadIn).
                if o.hasPrefix("thank"), after.range(of: #"^ (?:so much |very much |a lot )?(?:for|to)\b"#, options: .regularExpression) != nil { continue }
                out = trimmingFront(out.dropFirst(o.count))
                changed = true
                break
            }
        }
        // Never strip everything: a pure greeting is a real thing to answer. Judged on what
        // is left once EVERY opener is gone — testing each step instead kept "how are you?"
        // from "Hello, how are you?", which is still only a greeting, now cut in half.
        let result = out.trimmingCharacters(in: .whitespacesAndNewlines)
        return result.split(separator: " ").count >= 2 ? result : text
    }

    /// The candidate filling the silence while the answer loads — "good question", "let me
    /// think", "okay" — and nothing else.
    ///
    /// The microphone is open in the one mode, so this is heard, and it arrives in exactly
    /// the window where speech is now joined onto the question being answered. Joined, it
    /// re-asks the question with "let me think" glued on and spends a credit; judged on its
    /// own, "let me think about that" is a finished sentence and replaced the answer with a
    /// reply to itself. It is neither. Step past it.
    static func isStallPhrase(_ text: String) -> Bool {
        var s = " " + text.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted.subtracting(CharacterSet(charactersIn: "'")))
            .filter { !$0.isEmpty }
            .joined(separator: " ") + " "
        guard s.split(separator: " ").count <= 12 else { return false }
        // Longest first, so "that's a good question" is removed before "good question".
        let stalls = ["that's a really good question", "that's a great question", "that's a good question",
                      "thats a great question", "thats a good question", "really good question",
                      "great question", "good question", "interesting question",
                      "let me think about that", "let me think about it", "let me think",
                      "give me a second", "give me a moment", "give me a sec", "just a second",
                      "just a moment", "one second", "one sec", "one moment", "hold on",
                      "let me see", "let me recall", "thank you", "got it", "i see", "sure"]
        // Until nothing changes: one pass leaves the second of "sure sure" behind.
        for p in stalls { while s.contains(" \(p) ") { s = s.replacingOccurrences(of: " \(p) ", with: " ") } }
        let fillers: Set<String> = ["um", "uh", "hmm", "mhm", "okay", "ok", "yeah", "yes", "yep",
                                    "so", "well", "right", "alright", "sure", "thanks", "and",
                                    "oh", "ah", "like", "that", "that's", "it", "is", "a"]
        let left = s.split(separator: " ").map(String.init)
        if left.allSatisfy({ fillers.contains($0) }) { return true }
        // A stall cut in half by the recogniser. Measured: "Sure. Let me" went out with the
        // question it followed, and the "think." that finished it arrived alone — joined onto
        // the question and re-answered. Too short to be anything but the rest of a stall,
        // and only words a stall is made of.
        let stallWords: Set<String> = ["let", "me", "think", "thinking", "second", "sec", "moment",
                                       "see", "question", "good", "great", "really", "give", "just",
                                       "hold", "on", "recall", "one", "interesting", "about"]
        // Words that carry no meaning of their own and only join the stall together. Measured:
        // "Give me a second to think about it." was NOT read as a stall — it opens with "give",
        // the way an interviewer says "Give me an example" — so it was joined onto the question
        // and the whole thing re-answered. Every word has to be stall vocabulary, and at least
        // one of them a real stall word, so "Give me an example." (example) is untouched.
        let joiners: Set<String> = ["to", "for", "it", "that", "this", "the", "a", "an", "of", "my"]
        guard left.count <= 8, left.contains(where: { stallWords.contains($0) }) else {
            return left.count <= 3 && left.allSatisfy { fillers.contains($0) || stallWords.contains($0) }
        }
        return left.allSatisfy { fillers.contains($0) || stallWords.contains($0) || joiners.contains($0) }
    }

    // ── A very slow speaker ────────────────────────────────────────────────────
    //
    // "What" ... two seconds ... "is a" ... two seconds ... "deadlock?" was never answered. Each
    // piece was judged alone: "What?" is inside the question answered a moment before, so it was
    // dropped as that question heard a second time; "Is a" is made of filler words, so it was
    // dropped as a stall; and "deadlock" alone is not a question, so it was held and dropped. All
    // three guards are right about the thing they exist for. The loss was that a dropped piece was
    // gone for good. These pieces are now remembered for a few seconds and put back on the front of
    // the next speech, only when that speech is not a question by itself and the two together are.

    /// Words a question starts with, and the little words that follow them.
    private static let questionOpeningWords: Set<String> = [
        "what", "whats", "what's", "how", "why", "when", "where", "who", "which", "whom",
        "is", "are", "was", "were", "do", "does", "did", "can", "could", "would", "will", "should",
        "a", "an", "the", "of", "in", "on", "to", "for", "between", "about", "and", "so",
        "tell", "me", "explain", "describe", "walk", "through", "you", "your", "it", "that", "this",
        "there", "difference", "mean", "means", "give", "an", "example",
    ]

    /// A few words that could only be the start of a question: "What", "Is a", "How do you".
    /// Not a stall ("let me think") and not a sentence of its own.
    static func isQuestionOpening(_ fragment: String) -> Bool {
        let words = fragment.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted.subtracting(CharacterSet(charactersIn: "'")))
            .filter { !$0.isEmpty }
        guard (1...4).contains(words.count) else { return false }
        return words.allSatisfy { questionOpeningWords.contains($0) }
    }

    /// The remembered pieces as the start of one sentence: no full stops or question marks in the
    /// middle of it, and the capital a recogniser puts on each new piece taken off the little words.
    static func carriedPrefix(_ fragments: [String]) -> String {
        var parts: [String] = []
        for (i, raw) in fragments.enumerated() {
            var p = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            while let last = p.last, ".?!,;:".contains(last) { p.removeLast() }
            if i > 0 { p = lowercasingLittleWord(p) }
            if !p.isEmpty { parts.append(p) }
        }
        return parts.joined(separator: " ")
    }

    /// "Is a" to "is a" when the piece starts with a little word. A name ("Java") keeps its capital.
    private static func lowercasingLittleWord(_ piece: String) -> String {
        let first = piece.split(separator: " ").first.map(String.init) ?? ""
        guard questionOpeningWords.contains(first.lowercased()), first != "I" else { return piece }
        return first.lowercased() + piece.dropFirst(first.count)
    }

    /// Whether speech opens the way a question does: a question word, a verb that starts a yes/no
    /// question, or "tell me", "explain", "describe". "design a rate limiter..." does not, which is
    /// how it is told apart from a new question when it follows "How would you".
    static func opensLikeQuestion(_ text: String) -> Bool {
        let opening: Set<String> = [
            "what", "whats", "what's", "how", "why", "when", "where", "who", "whom", "which",
            "do", "does", "did", "can", "could", "would", "will", "should", "is", "are", "was", "were",
            "have", "has", "tell", "explain", "describe", "walk", "give", "compare", "define", "name", "list",
        ]
        let skipped: Set<String> = ["so", "okay", "ok", "and", "um", "uh", "well", "now", "alright", "right", "also"]
        let words = text.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted.subtracting(CharacterSet(charactersIn: "'")))
            .filter { !$0.isEmpty }
        guard let first = words.first(where: { !skipped.contains($0) }) else { return false }
        return opening.contains(first)
    }

    /// One or two words that only open a question ("What?", "Is a", "Tell me") and ask nothing yet:
    /// the rest is on its way. Not "Why?" or "How so?": from an interviewer, straight after an
    /// answer, those ARE the question, and are answered from the conversation so far.
    static func isBareOpening(_ text: String) -> Bool {
        if isBareQuestionOpener(text) { return true }   // "Why did you?", "How would you?" (three words), as on Windows
        let words = text.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted.subtracting(CharacterSet(charactersIn: "'")))
            .filter { !$0.isEmpty }
        guard (1...2).contains(words.count), isQuestionOpening(text) else { return false }
        let followUps: Set<String> = ["why", "how", "how so", "how come", "why not", "why is that", "who", "where", "when"]
        return !followUps.contains(words.joined(separator: " "))
    }

    // ── Ported from Windows AutoTurnRules (MAC_CATCHUP items 34, 44 to 46) ─────────────────────────────────

    private static func regexMatches(_ pattern: String, _ text: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// The text without the punctuation a recogniser puts on a pause, lower case.
    private static func bareForm(_ text: String) -> String {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while let last = t.last, "?.!,".contains(last) { t.removeLast() }
        return t.lowercased()
    }

    /// A recogniser may punctuate an opening clause as a complete question when the interviewer pauses: "What is?" or "Why did you?".
    /// Neither holds the subject an answer needs. These exact openers wait for the rest, and a finished short question such as
    /// "What is Java?" is not one of them, so it stays fast.
    static func isBareQuestionOpener(_ text: String) -> Bool {
        regexMatches(#"^(?:so |and |okay |ok |now |alright )?(?:what (?:is|are|was|were|do|does|did)|why (?:do|does|did|would|should|can|could) (?:you|we|they)|how (?:do|does|did|would|should|can|could) (?:you|we|they)|(?:can|could|would|will|should|do|did|have|are) you(?: please)?)$"#, bareForm(text))
    }

    /// "Can you tell me", "Walk me through", "Tell me about a time": the opening of a request with nothing asked yet.
    static func isBareRequestOpener(_ text: String) -> Bool {
        regexMatches(#"^(?:so |and |okay |ok |now |alright )?(?:(?:can|could|would|will) (?:you|u) (?:please )?)?(?:tell|walk|describe|explain|talk|share|give|go over|go through|take)(?: (?:me|us))?(?: (?:about|through|a bit about|more about|how|what|why))?(?: a time(?: when| where| that)?)?$"#, bareForm(text))
    }

    /// A short follow-up about the question just answered, whatever it starts with: "Give me an example of that", "Why did you choose it?",
    /// "Tell me more about that project", "Can you elaborate?". A new topic ("What work have you done before?") does not match.
    /// "What is it like working in a team?" points at "it" but is a new question, so it is excluded.
    static func isFollowUpOnPrevious(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let words = t.components(separatedBy: CharacterSet.alphanumerics.inverted.subtracting(CharacterSet(charactersIn: "'"))).filter { !$0.isEmpty }.count
        guard (2...14).contains(words) else { return false }
        if regexMatches(#"\bwhat(?:'s| is) it like\b"#, t) { return false }
        return regexMatches(#"\b(?:elaborate|expand on|more about (?:that|this|it|them)|more detail|go deeper|for example|an example|example of|tell me more)\b|\b(?:about|of|with|on|for|in|behind|use|used|using|choose|chose|like|prefer|explain|describe|do|did|does)\s+(?:that|this|it|those|these|them)\b|\b(?:that|this|those|these|the same)\s+(?:language|project|projects|tool|tools|framework|one|role|company|technology|approach|example|experience|part|feature|system|team|problem|code)\b"#, t)
    }

    /// A question mark, or a request ("Tell me about yourself."), and nothing hanging off the end.
    /// Only text like this is answered on the early end-of-speech signal; a statement may be
    /// context with the question still to come, and keeps waiting.
    /// Windows AutoTurnRules.RecognitionSettled + AutoTurnFinishedSilenceMs: when the speech service never says the turn
    /// ended (a noisy room keeps its end-of-speech detection open), a finished sentence is answered once the words have
    /// been still for 2.8 s and the service has sent no words for 2 s. Mac had only the service's signals and waited 21 s
    /// for the next words in a live test (2026-11-13). Never when a turn signal already came after the last change: then
    /// the ordinary path has it.
    static let quietFallbackAfter: TimeInterval = 2.8
    static let quietFallbackNoWordsFor: TimeInterval = 2.0
    /// Without the service's turn end there is no ">>> SOURCE" for these words either, so who said them is judged here:
    /// with an interviewer heard in the last 10 minutes, the words count only if the computer made sound up to 2 s
    /// before they stopped. Otherwise it is the candidate answering out loud, and their pause must not be answered.
    static func quietFallbackDue(text: String, now: Date, textChangedAt: Date, lastWordsAt: Date, lastTurnSignalAt: Date,
                                 interviewerPresent: Bool = false, secondsSinceComputerSound: TimeInterval = .greatestFiniteMagnitude) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, classifyTurnEnding(t) == .finished else { return false }
        guard lastTurnSignalAt < textChangedAt else { return false }
        if interviewerPresent, secondsSinceComputerSound > now.timeIntervalSince(textChangedAt) + 2 { return false }
        return now.timeIntervalSince(textChangedAt) >= quietFallbackAfter
            && now.timeIntervalSince(lastWordsAt) >= quietFallbackNoWordsFor
    }

    /// Windows AutoTurnRules.SpeechFinalConfirmMs / SpeechFinalConfirmAfterTailMs: after the recogniser's early "speaker
    /// stopped", a plainly finished question is answered 250 ms later, and 650 ms only once this interview has already had
    /// a question arrive in two parts (a slow speaker). The Mac waited 650 ms every time: 0.4 s slower than Windows on
    /// every answer (2026-11-13).
    static func speechFinalWaitNanos(tailMergesThisInterview: Int) -> UInt64 {
        tailMergesThisInterview > 0 ? 650_000_000 : 250_000_000
    }

    // ── Asking early, held by the server until go (Windows AutoTurnRules, MAC_CATCHUP 2026-11-29) ─────────────────────
    //
    // The confirmation above is the only wait that is ours, and the answer's own trip (about 0.4 s) used to start only after
    // it. Now the request goes out at the first end signal, or as soon as a finished question settles, with header
    // X-Answer-Hold. The server makes the answer and holds it, writing nothing, until POST /ask/go with the same id. It is
    // used only when the question then sent is byte for byte the request already made; anything else drops it, and a hold
    // with no go for 3 s ends with nothing written and the charge refunded. Only after the warm-up ping says the server holds.

    /// Windows PrefetchMaxConfirmMs: only a short confirmation asks early. A long one (a slow speaker, after a tail) would
    /// leave the early answer waiting until it is old.
    static let prefetchMaxConfirmMs = 450
    /// Windows PrefetchMaxAgeMs: an early request older than this is not used; the conversation may have moved on.
    nonisolated static let prefetchMaxAgeMs = 2_000
    /// Answers that must remain before an early request is made (it is charged until refunded, and could hold the last one).
    static let earlyAskMinAnswersLeft = 3
    /// Early requests a minute, under the server's 12 a minute for all answers together.
    static let earlyAsksPerMinute = 6
    /// How long a finished looking question must sit unchanged before it is asked ahead of the end signal.
    static let askBeforeSignalStableMs = 150
    /// A go answered 404 is tried twice more, this far apart: the go can overtake the early request on a slow line.
    nonisolated static let goRetries = 2
    nonisolated static let goRetryDelayMs = 150

    /// Windows CanAskEarly: enough answers left, and at most six a minute. No "one a second" rule (it blocked a second try
    /// after a 40 ms drop).
    static func canAskEarly(unlimited: Bool, answersLeft: Int, recentAsks: [Date], now: Date) -> Bool {
        if !unlimited && answersLeft < earlyAskMinAnswersLeft { return false }
        let lastMinute = recentAsks.filter { now.timeIntervalSince($0) < 60 }.count
        return lastMinute < earlyAsksPerMinute
    }

    /// Windows ShouldAskBeforeSignal: a question that plainly ended with a question mark, unchanged for 150 ms, and not the
    /// tail of the previous question, is asked before the speech service says the speaker stopped. Flux updates every
    /// 0.24 s, so 150 ms unchanged is the earliest honest "settled". Not once it is older than an early request may be.
    static func shouldAskBeforeSignal(finished: Bool, isContinuation: Bool, question: String, unchangedFor: TimeInterval) -> Bool {
        finished && !isContinuation
            && question.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("?")
            && unchangedFor >= Double(askBeforeSignalStableMs) / 1000
            && unchangedFor < Double(prefetchMaxAgeMs) / 1000
    }

    /// Windows ShouldAskEarly: at the end signal, for the quick path only (a plainly finished question whose confirmation
    /// is short), and not a continuation.
    static func shouldAskEarly(quickPath: Bool, isContinuation: Bool, confirmMs: Int) -> Bool {
        quickPath && !isContinuation && confirmMs <= prefetchMaxConfirmMs
    }

    /// Whether a go that came back with this status is tried again (404 only, twice, while the early request is still out).
    nonisolated static func retriesGo(status: Int, retriesDone: Int, earlyStillOut: Bool) -> Bool {
        status == 404 && retriesDone < goRetries && earlyStillOut
    }

    static func isPlainlyFinished(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, classifyTurnEnding(t) == .finished else { return false }
        return t.hasSuffix("?") || opensLikeQuestion(t)
    }

    /// The remembered pieces stop where no sentence can stop ("How would you", "What is a"), so
    /// the speaker is plainly mid-sentence and whatever comes next finishes it.
    static func carriedPrefixLeavesSentenceOpen(_ fragments: [String]) -> Bool {
        let prefix = carriedPrefix(fragments)
        return !prefix.isEmpty && classifyTurnEnding(prefix) == .unfinished
    }

    /// The remembered start and the speech that came after it, as one sentence, when that makes
    /// a question and the speech alone does not. nil otherwise, so a stale or unrelated piece is
    /// never glued onto a question that stands by itself.
    static func question(afterCarrying fragments: [String], then text: String) -> (prefix: String, question: String)? {
        guard !fragments.isEmpty else { return nil }
        let prefix = carriedPrefix(fragments)
        guard !prefix.isEmpty else { return nil }
        let joined = prefix + " " + lowercasingLittleWord(text.trimmingCharacters(in: .whitespacesAndNewlines))
        // Four words at least: "What is a deadlock" is a question, "What deadlock" is a stray word.
        guard joined.split(separator: " ").count >= 4,
              isLikelyCompleteQuestion(joined, requireInterrogative: true) else { return nil }
        return (prefix, joined)
    }

    /// The same words twice in a row, kept once.
    ///
    /// With one mode the microphone is always open, and on a laptop without headphones it
    /// hears the interviewer through the speakers while the system tap hears them directly.
    /// The engine takes whichever is louder every 100ms and the two copies do not arrive
    /// together, so the recogniser is given the question twice: measured on this Mac,
    /// "What is Java? What is Java?" and "What is Docker? Is Docker?". Sent like that, the
    /// model is asked a stutter. Only runs of two or more words collapse, so "very very"
    /// stays as spoken.
    static func collapseRepeats(_ text: String) -> String {
        var words = text.split(whereSeparator: { $0 == " " || $0 == "\n" }).map(String.init)
        func key(_ w: String) -> String { w.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "'" } }
        var i = 1
        while i < words.count {
            var collapsed = false
            var len = min(i, words.count - i)
            while len >= 1 {
                let first = (0..<len).map { key(words[i - len + $0]) }
                let second = (0..<len).map { key(words[i + $0]) }
                if len >= 2, first.contains(where: { !$0.isEmpty }), first == second {
                    // Keep the question mark if only the second copy had one.
                    let end = words[i + len - 1]
                    words.removeSubrange(i..<(i + len))
                    if let p = end.last, "?.!".contains(p),
                       let q = words[i - 1].last, !"?.!".contains(q) { words[i - 1].append(p) }
                    collapsed = true
                    break
                }
                // The recogniser seldom hears the same words identically twice: measured,
                // "used it in your project?" then "used it in your projects?". A long run whose
                // only difference is one word's ending is still one sentence said twice. Keep
                // the later copy, the fuller hearing. A different word is not an ending, so
                // "tell me about Java, tell me about Python" is left alone.
                // One long word said twice: "a production outage outage." A pair of short words
                // repeating is ordinary speech ("very very", "bye bye"), so only words of six
                // letters or more count, where a repeat is the recogniser and not the speaker.
                if len == 1, first[0] == second[0], first[0].count >= 6 {
                    let end = words[i]
                    words.removeSubrange(i..<(i + 1))
                    if let p = end.last, "?.!".contains(p),
                       let q = words[i - 1].last, !"?.!".contains(q) { words[i - 1].append(p) }
                    collapsed = true
                    break
                }
                if len >= 4, Self.differsByOneEnding(first, second) {
                    words.removeSubrange((i - len)..<i)
                    i = max(1, i - len)
                    collapsed = true
                    break
                }
                len -= 1
            }
            if !collapsed { i += 1 }
        }
        return words.joined(separator: " ")
    }

    /// Nothing but words from the question just asked, in the same order: the second copy of
    /// it arriving late (see collapseRepeats). Heard while its answer loads, it would now be
    /// joined on and the question re-answered with a stutter, for a second credit.
    static func repeatsQuestion(_ text: String, _ question: String) -> Bool {
        let t = readBackTokens(text), q = readBackTokens(question)
        guard !t.isEmpty, t.count <= q.count else { return false }
        for start in 0...(q.count - t.count) where Array(q[start..<(start + t.count)]) == t { return true }
        return false
    }

    /// Exactly one position differs, and only by an ending of up to two letters on a word of
    /// three or more: "project" / "projects", "use" / "used". Anything else is different words.
    private static func differsByOneEnding(_ a: [String], _ b: [String]) -> Bool {
        guard a.count == b.count else { return false }
        var diffs = 0
        for (x, y) in zip(a, b) where x != y {
            let (short, long) = x.count <= y.count ? (x, y) : (y, x)
            guard short.count >= 3, long.hasPrefix(short), long.count - short.count <= 2 else { return false }
            diffs += 1
        }
        return diffs == 1
    }

    /// The candidate's stall caught on the end of the question: "What is Kubernetes? Good
    /// question." Measured live — the stall began before the recogniser called the question
    /// finished, so it arrived inside the same turn and was sent to the model as part of it.
    /// Only whole trailing sentences go, and never the last one standing.
    static func stripTrailingStalls(_ text: String) -> String {
        var parts = sentences(text)
        let before = parts.count
        while parts.count > 1, let last = parts.last, isStallPhrase(last) { parts.removeLast() }
        return parts.count == before ? text : parts.joined(separator: " ")
    }

    /// The part of `full` that has NOT been answered yet, when the recogniser has rewritten
    /// text it already gave us.
    ///
    /// The engine appends to one transcript file and revises it as it hears better; the app
    /// remembers what it answered and subtracts that prefix. When a revision breaks the
    /// prefix, the old behaviour was to give up and treat the WHOLE file as new speech — so a
    /// question answered a minute earlier came back as fresh speech, was joined onto the
    /// question being asked, and the model was sent both plus the candidate's stall. Measured
    /// 2026-09-16 12:17: "Tell me about a time you handled a production outage. What is
    /// Kubernetes? That's a good question. Give me a second to think about it."
    ///
    /// Compared by WORDS, because a revision changes a word or two and not the whole turn.
    /// Whatever the two still share from the start is old; only what follows is new. With too
    /// little in common the engine has genuinely started a fresh file, and all of it is new.
    /// Never trims the end, so the caller can take the rest as an exact suffix.
    static func newSpeech(full: String, consumed: String) -> String {
        let fullWords = wordsWithRanges(full)
        let consumedWords = wordsWithRanges(consumed).map { normalisedWord(full: consumed, $0) }
        guard !consumedWords.isEmpty else { return full }
        var shared = 0
        while shared < fullWords.count, shared < consumedWords.count,
              normalisedWord(full: full, fullWords[shared]) == consumedWords[shared] { shared += 1 }
        // Half of what was answered has to still be there for this to be the same text revised.
        guard shared >= max(2, consumedWords.count / 2) else { return full }
        guard shared < fullWords.count else { return "" }
        return String(full[fullWords[shared].lowerBound...])
    }

    private static func wordsWithRanges(_ s: String) -> [Range<String.Index>] {
        var out: [Range<String.Index>] = []
        var start: String.Index? = nil
        var i = s.startIndex
        while i < s.endIndex {
            let isWord = s[i].isLetter || s[i].isNumber || s[i] == "'"
            if isWord, start == nil { start = i }
            if !isWord, let st = start { out.append(st..<i); start = nil }
            i = s.index(after: i)
        }
        if let st = start { out.append(st..<s.endIndex) }
        return out
    }

    private static func normalisedWord(full s: String, _ r: Range<String.Index>) -> String {
        s[r].lowercased()
    }

    /// The last sentence of what was heard.
    static func lastSentence(_ text: String) -> String { sentences(text).last ?? "" }

    /// Sentences, each with its own punctuation. A last one still being spoken is kept too.
    private static func sentences(_ text: String) -> [String] {
        var out: [String] = []
        var current = ""
        for ch in text {
            current.append(ch)
            if "?.!".contains(ch) {
                let s = current.trimmingCharacters(in: .whitespacesAndNewlines)
                if !s.isEmpty { out.append(s) }
                current = ""
            }
        }
        let tail = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if !tail.isEmpty { out.append(tail) }
        return out
    }

    /// The candidate talking, not the interviewer asking: about themselves, to nobody, and
    /// not in the shape of a question. "So in my last project I used Java", "We had a
    /// database failure", "What I usually do is check the dashboards".
    ///
    /// The microphone is always open in the one mode, and the candidate starts answering the
    /// moment a question ends — often before the app has. Heard as a question it replaced the
    /// answer with a reply to their own words; heard as more of the question it was glued on.
    /// An interviewer talks about the listener ("you", "your") or asks outright, and the
    /// first-person ways of asking ("I'd like to hear about...", "I want to know...") are
    /// named so they are never mistaken for the candidate.
    /// - Parameter includePlural: also count "we", "our", "us" as the candidate. Only true in
    ///   the window after an answer. Before a question is asked, "we" is the interviewer
    ///   describing the company ("We are building a payments platform"); after the answer is
    ///   up, "we had a database failure at night" is the candidate answering. The same words,
    ///   and only WHEN they are said tells them apart.
    static func soundsLikeCandidate(_ text: String, includePlural: Bool = false) -> Bool {
        let lower = text.lowercased()
        let words = lower
            .components(separatedBy: CharacterSet.alphanumerics.inverted.subtracting(CharacterSet(charactersIn: "'")))
            .filter { !$0.isEmpty }
        guard words.count >= 2, !text.contains("?") else { return false }
        let asking = ["i want to know", "i'd like to know", "i would like to know", "i want to hear",
                      "i'd like to hear", "i would like to hear", "i want to ask", "i wanted to ask",
                      "i'd like to ask", "i would like to ask", "i want to understand",
                      "i'd like to understand", "i'm curious", "i am curious", "i was wondering",
                      "i wonder", "let me ask", "i have a question", "i have one more question"]
        if asking.contains(where: { lower.contains($0) }) { return false }
        let listener: Set<String> = ["you", "your", "you're", "yours", "yourself", "you've", "you'd", "you'll"]
        if words.contains(where: { listener.contains($0) }) { return false }
        // Singular only. "We" and "our" are how an interviewer describes the company — measured:
        // "We are building a payments platform that handles 10,000 transactions per second" was
        // stepped past as the candidate, and only the question after it was answered.
        var speaker: Set<String> = ["i", "i'm", "im", "i've", "ive", "i'd", "id", "i'll", "my", "me",
                                    "mine", "myself"]
        if includePlural { speaker.formUnion(["we", "we're", "we've", "our", "us"]) }
        let fillers: Set<String> = ["so", "okay", "ok", "and", "um", "uh", "well", "yeah", "yes", "hmm",
                                    "like", "actually", "basically", "sure", "right", "alright"]
        var rest = words[...]
        while let f = rest.first, fillers.contains(f), rest.count > 1 { rest = rest.dropFirst() }
        let whWords: Set<String> = ["what", "why", "how", "when", "where", "who", "which"]
        let openers = whWords.union(["can", "could", "would", "will", "do", "does", "did", "are", "is",
            "was", "were", "have", "has", "should", "tell", "explain", "describe", "walk", "share",
            "discuss", "design", "implement", "compare", "define", "introduce", "summarize", "write",
            "create", "build", "code", "program", "solve", "develop", "generate", "show", "give"])
        if let first = rest.first, openers.contains(first) {
            // "What I usually do is..." opens like a question and is an answer.
            let second = rest.dropFirst().first
            return whWords.contains(first) && second.map { speaker.contains($0) } == true
        }
        return words.contains(where: { speaker.contains($0) })
    }

    /// Trailing sentences that are the candidate — a stall, or the start of their answer —
    /// taken off the end. Never the last one standing.
    static func withoutCandidateTail(_ text: String, includePlural: Bool = false) -> String {
        var parts = sentences(text)
        let before = parts.count
        while parts.count > 1, let last = parts.last,
              isStallPhrase(last) || soundsLikeCandidate(last, includePlural: includePlural) {
            parts.removeLast()
        }
        return parts.count == before ? text : parts.joined(separator: " ")
    }

    /// The finished question in front of the candidate starting to talk, or nil.
    ///
    /// The owner, 2026-09-15: "good question, let me think" after a question, and the answer
    /// came a long time later. The recogniser only reports the end of speech when the ROOM
    /// goes quiet, and the candidate talking keeps it from going quiet — so the answer waited
    /// for them to stop, which is exactly when they needed it. When a finished question is
    /// followed only by the candidate, the question is over and can be answered now.
    /// Demands a real question form, so a statement is never answered early on a guess.
    static func questionBeforeCandidateTail(_ text: String) -> String? {
        let question = withoutCandidateTail(text)
        // The last sentence counts too: context and then the question ("We use Kafka heavily.
        // How would you scale it?") opens with "we", which alone reads as no question at all.
        guard question != text,
              classifyTurnEnding(question) == .finished,
              isLikelyCompleteQuestion(question, requireInterrogative: true)
                || isLikelyCompleteQuestion(lastSentence(question), requireInterrogative: true) else { return nil }
        return question
    }

    private static func strippedForRepeat(_ s: String) -> String {
        var w = s.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
        let filler: Set<String> = ["so", "okay", "ok", "and", "um", "uh", "well", "now",
                                   "alright", "right", "yeah", "hmm", "like", "just", "then",
                                   "also", "actually", "again", "sorry"]
        while let f = w.first, filler.contains(f), w.count > 1 { w.removeFirst() }
        return w.joined(separator: " ")
    }

    /// A "continuation" that is really chopped-up room audio.
    ///
    /// From the owner's log, merged onto a real question and answered at full price:
    ///
    ///   "Big boss . Because . Why ? What's wrong? On. Season two."
    ///   "Now . Which was. Agni. Pariksha . Season two. REST . Elimination. NE ."
    ///
    /// A television, not a person asking anything. isFragmentedNoise refuses to judge below
    /// twelve words and five stops — deliberately, so a real "Okay. Sure." is never caught —
    /// and both of these are nine words. They passed every test and cost a credit each.
    ///
    /// The bar can be stricter on the merge path than on the answer path, because refusing a
    /// merge discards nothing: the fragment is still judged on its own as a possible
    /// question. That asymmetry is what makes a tighter rule safe here and unsafe there.
    static func isChoppyFragment(_ text: String) -> Bool {
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let words = q.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted.subtracting(CharacterSet(charactersIn: "'")))
            .filter { !$0.isEmpty }
        let stops = q.filter { $0 == "." || $0 == "!" || $0 == "?" }.count
        guard stops >= 3, words.count >= 4 else { return false }
        return Double(words.count) / Double(stops) < 2.5
    }

    static func isFragmentedNoise(_ text: String) -> Bool {
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let words = q.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted.subtracting(CharacterSet(charactersIn: "'")))
            .filter { !$0.isEmpty }
        // Too short to judge — a genuine "Okay. Sure." is not evidence of anything.
        guard words.count >= 12 else { return false }
        let stops = q.filter { $0 == "." || $0 == "!" || $0 == "?" }.count
        guard stops >= 5 else { return false }
        let wordsPerSentence = Double(words.count) / Double(stops)
        // Even a recogniser that sprinkles full stops mid-sentence leaves ~4+ words between
        // them. Below three, the transcript is confetti.
        return wordsPerSentence < 3.0
    }

    // MARK: - Heuristics

    static func normalize(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // ── How the transcript ends ───────────────────────────────────────────────
    //
    // One wait for every question cannot be right: too short and it answers while the
    // interviewer is still asking, too long and the candidate sits in silence after a
    // question that plainly ended. Both were reported on Windows, days apart, from the
    // same setting. So the endings are told apart rather than averaged.
    //
    // This REPLACES a guard that rejected any trailing joining word outright. That was the
    // same instinct pointed too far: it could never answer "What are you looking for?",
    // where the right behaviour is to answer it a little later, not never.

    enum TurnEnding {
        /// Ended on a word no sentence can end on. Never submit — their next word will.
        case unfinished
        /// Punctuated and landing on a real word. Answer quickly.
        case finished
        /// Could go either way. Give them room.
        case unclear
    }

    /// Words no English sentence can end on, whatever the punctuation. The recogniser
    /// punctuates the moment it hears "for", and the options arrive after — "What are you
    /// looking for?" is grammatical and was still followed by "C2C or W2 or full time".
    ///
    /// Conjunctions, prepositions and determiners only. Pronouns are deliberately absent:
    /// "How would you scale this?" and "Have you done that?" are finished questions, and
    /// slowing the ordinary case to guard against a rare one is what went wrong first time.
    private static let neverEndsSentence: Set<String> = [
        "or", "and", "but", "nor", "plus", "versus", "vs",
        "to", "of", "for", "with", "without", "from", "into", "onto",
        "in", "on", "at", "by", "about", "over", "under", "between",
        "the", "a", "an", "my", "our", "your", "their", "its",
        "than", "because", "while", "if", "such", "like", "per",
    ]

    /// Words that, with no punctuation after them, mean the sentence is still running.
    /// Wider than the list above, because without a full stop even "do you" or "have they"
    /// is plainly mid-air.
    private static let danglingTailWords: Set<String> = [
        "is", "are", "was", "were", "be", "been", "being", "am",
        "do", "does", "did", "have", "has", "had",
        "can", "could", "would", "should", "will", "shall", "may", "might", "must",
        "you", "we", "they", "he", "she", "it", "i", "that", "this",
        "any", "some", "more", "most", "very", "really", "so",
        "when", "then", "what", "which", "who", "how",
    ]

    static func classifyTurnEnding(_ question: String) -> TurnEnding {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let last = trimmed.last else { return .unclear }
        // An opening clause a recogniser punctuated on a pause ("Why did you?"), or the start of a request ("Tell me about a time"):
        // the question is still coming, whatever the punctuation says.
        if isBareQuestionOpener(trimmed) || isBareRequestOpener(trimmed) { return .unfinished }
        let punctuated = (last == "?" || last == "." || last == "!")

        let words = trimmed.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted.subtracting(CharacterSet(charactersIn: "'")))
            .filter { !$0.isEmpty }
        guard let tail = words.last else { return .unclear }

        // "What is a message queue used for?" is a finished question. Unlike "What are you looking for?", which is followed
        // by the options, nothing follows "used for?" that the answer would need. Measured 2026-10-08 on the live server:
        // treating it as unclear cost 1.1 s (an extra 974 ms of waiting) on one of the commonest questions in a technical
        // interview, and the recogniser had already put the question mark there itself.
        if last == "?", words.count >= 2, words[words.count - 2] == "used", tail == "for" { return .finished }

        // Nothing can follow these and still be a finished sentence, so the speaker is
        // mid-air no matter what the recogniser punctuated.
        if neverEndsSentence.contains(tail) { return punctuated ? .unclear : .unfinished }

        // "What is the difference between an abstract" — a comparison with only one side
        // named cannot be the whole question, whatever word it stopped on. Measured: the
        // 0.9s pause before "an abstract class and an interface?" got the half answered.
        let lowered = trimmed.lowercased()
        if let between = lowered.range(of: #"\b(?:differences?|difference) between\b"#, options: .regularExpression),
           lowered[between.upperBound...].range(of: #"\b(?:and|vs|versus|or)\b|&"#, options: .regularExpression) == nil {
            return punctuated ? .unclear : .unfinished
        }

        // No full stop yet, and hanging on an auxiliary or a pronoun: still going. Waiting
        // costs nothing, because their next word submits it.
        if !punctuated && danglingTailWords.contains(tail) { return .unfinished }

        // Punctuated and landing on a real word. The ordinary case, and it should feel
        // immediate.
        if punctuated { return .finished }
        return .unclear
    }

    /// Is this a real question worth spending a credit and an answer on, rather than
    /// backchannel ("okay", "yes sir") or half a sentence still being spoken?
    /// - Parameter requireInterrogative: demand a real question FORM, refusing statements
    ///   however finished they sound. Practice Auto sets this: the user is alone and phrases
    ///   questions as questions, so every statement it hears is them rehearsing the answer
    ///   out loud — the entire point of the mode — and answering that put the app in a loop
    ///   of answering its own answers, one credit at a time. An interviewer, by contrast,
    ///   really does ask in statements ("I'd like to hear about your Kafka work."), so
    ///   Interview Auto keeps the looser reading.
    /// When one turn carries several complete questions, the one to answer is the LAST.
    ///
    /// Measured with questions two seconds apart: the interviewer never pauses long enough
    /// for a turn to end, the transcript keeps growing, and what finally goes out is
    /// "What is a thread pool? What is garbage collection? What is a memory" — one answer
    /// covering three questions and properly answering none. An interviewer who has moved
    /// on wants the question they just asked, so that is the one that gets answered; the
    /// earlier ones are already behind them.
    ///
    /// Returns nil when the turn holds one question or none, which is the ordinary case:
    /// context plus a question ("Our team runs 40 services. How would you debug one?") has
    /// a single interrogative and must stay whole.
    static func latestQuestionIfMultiple(_ text: String) -> String? {
        var segments: [String] = []
        var current = ""
        for ch in text {
            current.append(ch)
            if ch == "?" || ch == "." || ch == "!" {
                segments.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
            }
        }
        let tail = current.trimmingCharacters(in: .whitespaces)
        if !tail.isEmpty { segments.append(tail) }

        let questions = segments.filter { isLikelyCompleteQuestion($0, requireInterrogative: true) }
        guard questions.count >= 2 else { return nil }
        // Prefer the last question the speaker actually FINISHED. The finished ones carry
        // their question mark; a trailing "What is a memory" is still being said, and
        // answering that half asks the model about nothing. It arrives on its own turn.
        let finished = questions.filter { $0.hasSuffix("?") || $0.hasSuffix("!") }
        guard let last = finished.last ?? questions.last else { return nil }
        // A second question that leans on the first is one question asked in two breaths: "What is
        // the difference between a stack and a queue? And where would you use a queue in a real
        // system?" Answering only the last threw the first away, and the recogniser decides where
        // the full stop goes, so the same sentence arrived either way. Both go together.
        if let at = questions.lastIndex(of: last), at > 0,
           leansOnEarlierQuestion(last, earlier: questions[at - 1]) {
            return questions[at - 1] + " " + last
        }
        return last
    }

    /// Words that carry no subject. What a question is ABOUT is whatever is left.
    private static let subjectlessWords: Set<String> = [
        "what", "whats", "is", "are", "was", "were", "a", "an", "the", "and", "or", "also", "plus", "but", "then",
        "where", "when", "why", "how", "who", "which", "do", "does", "did", "can", "could", "would", "will",
        "should", "you", "your", "i", "we", "it", "that", "this", "in", "on", "of", "to", "for", "with", "about",
        "use", "used", "real", "difference", "between", "me", "tell", "explain", "describe", "give", "example",
    ]

    /// The later question starts with a joining word and is about something the earlier one was
    /// about, or points back at it with "it", "that", "this", "them". "And what is a monitor?"
    /// after "What is a semaphore?" is a new question about something else, and stays alone.
    static func leansOnEarlierQuestion(_ later: String, earlier: String) -> Bool {
        let l = later.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if l.range(of: #"\b(it|that|this|them|those|these|there|the same|instead|again)\b"#, options: .regularExpression) != nil {
            return true
        }
        guard ["and ", "also ", "plus ", "or ", "but ", "then "].contains(where: { l.hasPrefix($0) }) else { return false }
        func subjects(_ s: String) -> Set<String> {
            Set(s.lowercased()
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { $0.count > 2 && !subjectlessWords.contains($0) })
        }
        return !subjects(l).isDisjoint(with: subjects(earlier))
    }

    /// Does this addition BELONG to the question just asked, or is it a new question?
    ///
    /// Measured with questions two seconds apart, the way an impatient interviewer asks:
    /// speech that began while the answer was still streaming was merged whatever it said,
    /// so "What is a memory leak?" arrived as "What is garbage collection? What is a memory
    /// leak?" and then "... What is a race condition?" on top — one answer for three
    /// questions, each merge spending a credit, and five of eight questions never answered
    /// on their own.
    ///
    /// A real addition is either not a question at all ("With an example from Spring") or a
    /// question that points BACK at what was just asked ("Where have you used it?"). A
    /// question that names its own new subject is a new question.
    static func isFollowUpAddition(_ addition: String) -> Bool {
        let a = addition.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !a.isEmpty else { return false }
        // "What is it like working in a team?" points at "it" and is still a new question (Windows IsFollowUpOnPrevious).
        if regexMatches(#"\bwhat(?:'s| is) it like\b"#, a) { return false }
        // "Can you elaborate?", "Tell me more about that project": one more thing about the same question.
        if isFollowUpOnPrevious(addition) { return true }
        // A clause still inside the sentence before it, after a long pause in the middle.
        if isEmbeddedClause(a) { return true }
        // Not a standalone question ASKED AS ONE: a tail, a fragment, or a statement such
        // as "With an example from Spring" — judged in interrogative form, because in an
        // interview a statement is usually the rest of the sentence, not a new question.
        if !isLikelyCompleteQuestion(addition, requireInterrogative: true) { return true }
        // A question that refers back to the thing just asked about.
        return a.range(of: #"\b(it|that|this|them|those|these|there|the same|instead|again)\b"#,
                       options: .regularExpression) != nil
    }

    /// A tail that is the second half of one sentence rather than a question of its own.
    ///
    /// "Can you tell me how you would monitor a service ... [2 s] ... and what alerts you would set up?":
    /// the second half opens with "and what", which reads as a new question (that rule exists so "And what
    /// is Python?" is not glued onto "What is Java?"). The grammar tells them apart: a new question puts the
    /// verb before its subject ("what alerts WOULD YOU set up?"), and only a clause inside a sentence can put
    /// the subject first ("what alerts YOU WOULD set up"). Same rule as the Windows AsksItsOwnQuestion.
    private static let embeddedClause = try! NSRegularExpression(
        pattern: #"^(?:what|how|why|when|where|which|who)\s+"# +
                 #"(?:(?!(?:am|is|are|was|were|do|does|did|have|has|had|can|could|will|would|shall|should|may|might|must)\b)[a-z'\-]+\s+){0,3}"# +
                 #"(?:(?:i|you|we|they|he|she)(?:'d|'ll|'ve|'re)?|your team|the team|your company|the company)\s+[a-z']{2,}"#)

    static func isEmbeddedClause(_ tail: String) -> Bool {
        var q = tail.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\u{2019}", with: "'")
        q = q.replacingOccurrences(of: #"^(?:and|or|but|also|plus|so|then|okay|ok)\s+"#, with: "", options: .regularExpression)
        guard !q.isEmpty else { return false }
        // Pointing back means the subject is the question before, which merges anyway.
        if q.range(of: #"\b(it|that|this|them|those|these|there|the same)\b"#, options: .regularExpression) != nil { return false }
        return embeddedClause.firstMatch(in: q, range: NSRange(q.startIndex..., in: q)) != nil
    }

    static func isLikelyCompleteQuestion(_ question: String, requireInterrogative: Bool = false) -> Bool {
        let q = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return false }

        let allWords = q.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted.subtracting(CharacterSet(charactersIn: "'")))
            .filter { !$0.isEmpty }
        guard !allWords.isEmpty else { return false }

        // Drop leading filler before deciding what kind of sentence this is. People open
        // with "so", "okay", "and", "um" constantly — "So, can you tell me..." is a
        // question, but testing only the literal first word saw "so", matched nothing, and
        // fell through to the multi-sentence rule below, which threw the question away.
        let leadingFiller: Set<String> = ["so", "okay", "ok", "and", "um", "uh", "well",
                                          "now", "alright", "right", "yeah", "hmm", "like",
                                          "just", "then", "also", "actually"]
        var words = allWords
        while let f = words.first, leadingFiller.contains(f), words.count > 1 {
            words.removeFirst()
        }
        guard var first = words.first else { return false }

        // Pure acknowledgement — never worth answering.
        let normalized = words.joined(separator: " ")
        let backchannel: Set<String> = ["okay", "okay sir", "yes", "yes sir", "no", "no sir",
                                        "thanks", "thank you", "hello", "hi", "yeah", "right",
                                        "mhm", "uh huh", "got it", "sure", "correct"]
        if backchannel.contains(normalized) { return false }

        // Windows rounds 46, 19 and 37 (AutoTurnRules.IsLikelyCompleteQuestion): "Any example", "And the downside" heard
        // without a question mark, and Hinglish questions ("Apna introduction do", "Java mein polymorphism kya hai"), waited
        // for Space. Never "For example, ...": the candidate's own answers say it.
        let core = PromptBuilder.stripLeadingDiscourse(q)
        let coreWords = Self.hinglishWords(core)
        if coreWords.count >= 2 && PromptBuilder.isShortFollowUp(core) && !core.rxHas(#"^\W*for example\b"#, .caseInsensitive) { return true }
        if Self.isHinglishQuestionToCandidate(coreWords) { return true }
        if Self.isHinglishInterviewQuestion(core) { return true }

        // A self-correction is only a REJECTION when it is all the speaker has said. The
        // transcript accumulates across a turn, so "no, no, I'm asking . you're looking
        // for C2C or W2 . are you there?" begins with a correction and then contains the
        // real question — rejecting on the prefix threw the whole question away and the
        // user sat waiting while nothing happened. Strip the correction, judge what is
        // left, and only reject when nothing substantial remains.
        let restarts = ["no no", "no i am asking", "no i'm asking", "sorry", "wait",
                        "let me rephrase", "i mean", "actually no", "hold on", "one sec",
                        "what i meant", "let me ask", "i want to ask", "i wanted to ask"]
        var remainder = normalized
        var strippedSomething = true
        while strippedSomething {
            strippedSomething = false
            for r in restarts {
                if remainder == r { return false }              // nothing but a correction
                if remainder.hasPrefix(r + " ") {
                    remainder = String(remainder.dropFirst(r.count + 1))
                    strippedSomething = true
                }
            }
        }
        // Re-derive the words from what actually remains after the correction.
        if remainder != normalized {
            var rest = remainder.components(separatedBy: " ").filter { !$0.isEmpty }
            while let f = rest.first, leadingFiller.contains(f), rest.count > 1 { rest.removeFirst() }
            guard rest.count >= 3, let lead = rest.first else { return false }   // only a fragment left
            words = rest
            // And the first word with them. It was taken before the correction was stripped,
            // so "I want to ask what is Kafka" was still judged by "I" — the candidate
            // talking — and refused as a question in strict mode, even though what remains is
            // plainly one. Caught by the regression harness.
            first = lead
        }

        let hasQuestionMark = q.contains("?")

        // Wh-words and commands mean "question" wherever they appear. Auxiliaries do NOT:
        // they invert only when they LEAD. "Was it hard?" is a question; "I was on an
        // offshore team" is the candidate answering, and counting `was` anywhere in the
        // opening made almost every first-person sentence read as an interrogative — which
        // is precisely how Practice Auto ended up answering the user's own delivery.
        let whWords: Set<String> = ["what", "why", "how", "when", "where", "who", "which"]
        let auxiliaries: Set<String> = ["can", "could", "would", "will", "do", "does", "did",
            "are", "is", "was", "were", "have", "has", "should"]
        let questionStarters = whWords.union(auxiliaries).union(["tell"])
        let commands: Set<String> = ["explain", "describe", "walk", "share", "discuss",
            "design", "implement", "compare", "define", "introduce", "summarize", "write",
            "create", "build", "code", "program", "solve", "develop", "generate", "show"]

        if questionStarters.contains(first) {
            // "tell me" alone is the start of "tell me about..." — still incoming.
            if first == "tell" && words.count <= 2 { return false }
            // "what I do" is not a question, "what is" and "what do you" are. In Practice
            // Auto the same wh-word opens both the question and the rehearsal of its answer,
            // so the word AFTER it is what separates them: a question is about the listener
            // or a subject, a rehearsal is about the speaker.
            if requireInterrogative, words.count >= 2,
               ["i", "we", "my", "our", "id", "ive", "im"].contains(words[1]) {
                return false
            }
            return words.count >= 2
        }

        if commands.contains(first) { return words.count >= 2 }

        if hasQuestionMark { return words.count >= 2 }

        // A question starter or command ANYWHERE in the opening still counts. Recognisers
        // punctuate mid-sentence ("So . Can you tell me what is difference between . C two")
        // so the interrogative often is not at index 0 even after filler is stripped.
        // The user answering, not asking. In Practice Auto they speak BOTH sides — they ask,
        // read the answer, then rehearse it in their own words — and a rehearsal that happens
        // to contain "what" or "how" in its first six words was being answered as a question.
        // "So what I usually do is check the dashboards" is not a question, and answering it
        // costs a credit and replaces the answer the user was in the middle of practising.
        //
        // First person after the filler is the tell. Real questions are about the listener
        // ("what do YOU do") or about a subject ("what is Spring Boot"); a rehearsal is about
        // the speaker. "I want to ask..." opens first-person and IS a question, which is why
        // those phrasings are stripped as restarts before this point.
        if requireInterrogative {
            let selfReferential: Set<String> = ["i", "my", "we", "our", "me", "mine",
                                                "basically", "usually", "generally"]
            if selfReferential.contains(first) { return false }
        }

        let opening = Set(words.prefix(6))
        let interrogative = whWords.union(commands).union(["difference", "between"])
        // In Practice Auto an interrogative buried mid-sentence is not enough — that is the
        // rule that let rehearsals through. Demand it at the front, where a question puts it.
        if !opening.isDisjoint(with: interrogative) {
            if requireInterrogative {
                let front = Set(words.prefix(2))
                return !front.isDisjoint(with: interrogative) && words.count >= 4
            }
            return words.count >= 4
        }

        // Only NOW treat several finished sentences as background talk. This rule exists to
        // skip the interviewer introducing themselves, but recognisers sprinkle periods, so
        // running it before the check above rejected genuine questions for being punctuated.
        if q.filter({ $0 == "." }).count >= 2 { return false }

        // Anything else needs to at least look like a finished, substantial statement —
        // and in a mode where every statement is the user rehearsing, not even that.
        if requireInterrogative { return false }
        guard let last = q.last, last == "." || last == "!" else { return false }
        return words.count >= 5 && q.count >= 20
    }

    // ── Hinglish questions in Auto (Windows AutoTurnRules, rounds 19 and 37) ──────────────────────────────────────────

    static func hinglishWords(_ s: String) -> [String] { s.lowercased().rxMatches(#"[\p{L}\p{N}']+"#).map { $0.value } }

    /// A Hinglish question or request to the candidate: all three of a Hindi "you", a Hindi question or request word, and a
    /// topic word that is not everyday Hindi, so side talk ("Tum kya kar rahe ho yaar") stays unanswered (Windows round 19).
    static func isHinglishQuestionToCandidate(_ words: [String]) -> Bool {
        guard words.count >= 3 else { return false }
        let you = words.contains { hinglishYou.contains($0) }
        let asks = words.contains { hinglishAsk.contains($0) }
        let topic = words.contains { $0.count >= 4 && !hinglishYou.contains($0) && !hinglishAsk.contains($0) && !everydayHindi.contains($0) }
        return you && asks && topic
    }

    /// A Hinglish interview question with no Hindi "you" (Windows round 37): only the shapes PromptBuilder.hinglishForType
    /// knows, and a "what is X" / "explain X" needs a topic that is not everyday talk ("Time kya hai" is left alone).
    static func isHinglishInterviewQuestion(_ text: String) -> Bool {
        let english = PromptBuilder.hinglishForType(text)
        if english == text || english == "Are you able to do this?" { return false }
        guard let topic = english.rxMatch(#"^(?:What is the difference between |What is |How does |Explain |Write |Tell me about (?!yourself|a time))(.+?)(?: work)?[?.]$"#) else { return true }
        return hinglishWords(topic.g(1)).contains { w in
            w.count >= 3 && !commonWords.contains(w) && !everydayHindi.contains(w) && !hinglishYou.contains(w) && !hinglishAsk.contains(w) && !sideTalkTopics.contains(w)
        }
    }

    private static let sideTalkTopics: Set<String> = [
        "time", "date", "din", "plan", "scene", "problem", "issue", "matter", "baat", "naam", "status", "update", "news",
        "score", "match", "weather", "mausam", "price", "rate", "kimat", "keemat", "address", "khabar", "haal", "game",
        "movie", "film", "song", "gaana", "khana", "chai", "coffee", "paani", "pani", "yeh", "woh", "isme", "usme", "iska",
        "uska", "inka", "unka", "mummy", "papa", "bhaiya", "didi", "ghar", "office", "bhai", "and", "the",
    ]
    private static let hinglishYou: Set<String> = [
        "aap", "aapka", "aapke", "aapki", "aapko", "aapne", "apna", "apne", "apni", "apko", "apka", "apke", "apki",
        "tum", "tumhara", "tumhare", "tumhari", "tumne", "tumko", "tera", "tere", "teri",
    ]
    private static let hinglishAsk: Set<String> = [
        "kya", "kyun", "kyon", "kaise", "kitna", "kitne", "kitni", "kab", "kaun", "kahan", "kaunsa", "konsa",
        "batao", "bataiye", "bataye", "bataen", "samjhao", "samjhaiye", "samjhaye", "do", "dijiye", "dijie",
        "kijiye", "karo", "likho", "likhiye", "dikhao", "dikhaiye", "bolo", "boliye",
    ]
    private static let everydayHindi: Set<String> = [
        "kar", "rahe", "raha", "rahi", "mein", "main", "baare", "yaar", "bhai", "abhi", "accha", "acha", "theek", "thik",
        "nahi", "nahin", "haan", "toh", "bhi", "aur", "wala", "wali", "wale", "chahiye", "pani", "khana", "ghar", "kuch",
        "sab", "kaam", "hain", "hota", "hoti", "hote", "tha", "thi", "the", "gaya", "gayi", "liye", "saath", "pehle",
        "baad", "aaj", "kal", "bahut", "zyada", "thoda", "sirf", "matlab", "waise", "ekdum", "bilkul", "sahi", "galat",
        "kaha", "suno", "dekho", "chalo", "jaldi", "hello",
    ]
    private static let commonWords: Set<String> = [
        "a", "an", "the", "and", "or", "but", "if", "so", "to", "of", "in", "on", "at", "by", "for", "with",
        "from", "into", "about", "as", "is", "are", "was", "were", "be", "been", "am", "do", "does", "did",
        "have", "has", "had", "can", "could", "would", "will", "should", "may", "might", "must",
        "i", "i'm", "i've", "me", "my", "we", "our", "us", "you", "your", "you're", "they", "them", "their",
        "it", "it's", "its", "this", "that", "these", "those", "what", "which", "who", "how", "when", "where",
        "why", "there", "here", "not", "no", "yes", "all", "any", "some", "more", "most", "also", "just",
        "than", "then", "very", "really", "work", "use", "used", "using", "like", "make", "get", "need",
    ]
}
