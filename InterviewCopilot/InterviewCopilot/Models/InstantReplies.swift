import Foundation

// ══════════════════════════════════════════════════════════════════════════
// Turns with nothing to answer, and the short replies the app gives to them itself, with no request and no charge.
// Ported from Windows (MAC_CATCHUP 2026-11-29 "Can you hear me?" and other call checks are never answered; 2026-11-30 rounds
// 23, 24 and 25): AutoTurnRules.IsCallCheck / DropLeadingAcknowledgements, PromptBuilder.IsAcknowledgement,
// TryGetHoldResponse, GetGreetingResponse(said), GetSmallTalkResponse(said) and the "that's all from my side" closings.
// Same phrases and the same order as Windows; tests in tools/regression.
// ══════════════════════════════════════════════════════════════════════════
enum InstantReplies {

    private static func matches(_ pattern: String, _ text: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func collapsed(_ s: String) -> String {
        s.replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// "So", "okay", "next question", "let me ask you" off the front (Windows PromptBuilder.StripLeadingDiscourse).
    static func stripLeadingDiscourse(_ text: String) -> String {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let pattern = #"^(?:so|now|and|okay|ok|alright|all right|um|uh|well|then|right|next question|next one|moving on|my next question is|the next question is|let me ask you|i want to ask you)\b[\s,.:]*"#
        while true {
            guard let r = t.range(of: pattern, options: [.regularExpression, .caseInsensitive]) else { break }
            let next = String(t[r.upperBound...]).trimmingCharacters(in: .whitespaces)
            if next == t || next.isEmpty { t = next; break }
            t = next
        }
        return t
    }

    // MARK: - Call checks

    private static let callCheck =
        #"^(?:"#
        + #"(?:can|could|do) (?:you|everyone|everybody)(?: all| guys)? (?:hear|see) me|"#
        + #"(?:are|is) (?:you|everyone|everybody) able to (?:hear|see) me|"#
        + #"am i (?:audible|visible|clear|loud enough|on mute|muted|coming through)|"#
        + #"(?:is|was) my (?:audio|voice|mic|microphone|video|camera|screen|sound|connection|internet) (?:okay|ok|fine|clear|working|visible|audible|coming through|good|on)|"#
        + #"(?:is|are) (?:the|my) (?:audio|sound|voice|video) (?:okay|ok|fine|clear|good|working)|"#
        + #"(?:can|could|are) you (?:able to )?(?:see|view) my screen|"#
        + #"is my screen (?:visible|showing|shared|coming through)|"#
        + #"(?:i think )?you(?:'re| are) (?:on mute|muted|breaking up|frozen|cutting out|not audible)|"#
        // A bare "testing" is not a call check: "And testing?" is a follow-up question (review 2026-12-02).
        + #"is this (?:working|on)|testing(?:[\s,]+testing)+|testing[\s,]+one[\s,]+two(?:[\s,]+three)?|mic(?:rophone)? (?:check|test)"#
        + #")(?:[\s,]+(?:now|okay|ok|clearly|properly|well|fine|alright|all right|sir|madam|ma'am|guys|everyone))*[\s,.!?]*$"#

    /// Checking the call works: "Can you hear me?", "Am I audible?", "Can you see my screen?", "You're on mute". Not an
    /// interview question, whoever says it. At the start of a call the candidate's own "Can you hear me?" was answered as
    /// the first question (Windows, owner 2026-11-29). Real questions that look alike ("Can you see yourself in this role?",
    /// "Do you see any risk in that design?") are not matched.
    static func isCallCheck(_ text: String) -> Bool {
        var t = stripLeadingDiscourse(collapsed(text)).lowercased()
        t = t.replacingOccurrences(of: #"^(?:(?:hello|hi|hey|okay|ok|sorry)\b[\s,.!?]*)+"#, with: "", options: .regularExpression)
        guard !t.isEmpty else { return false }
        return matches(callCheck, t)
    }

    // MARK: - Acknowledgements

    private static let acknowledgement =
        #"^(?:(?:ok(?:ay)?|alright|all right|great|perfect|awesome|cool|nice|good|very good|excellent|wonderful|"#
        + #"sure|right|got it|understood|interesting|fair enough|i see|sounds good|that sounds good|makes sense|"#
        + #"that makes sense|thanks|thank you|thanks so much|thank you so much|wow|yeah|yes|mm hmm|uh huh|hmm|"#
        + #"(?:that's|that is) (?:great|good|helpful|really helpful|very helpful|really good|interesting|"#
        + #"really interesting|fair|perfect|awesome|clear)|"#
        + #"(?:that was|that's been) (?:great|helpful|really helpful|very helpful|a great answer|a good answer))"#
        + #"(?: for (?:that|sharing(?: that)?|explaining(?: that)?|the answer|your answer))?(?: |$))+$"#

    /// "Got it.", "Okay, interesting.", "Great, thanks for that." and nothing else (Windows PromptBuilder.IsAcknowledgement).
    static func isAcknowledgement(_ segment: String) -> Bool {
        var t = segment.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
        t = t.replacingOccurrences(of: #"[^\p{L}\p{N}' ]+"#, with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return false }
        return matches(acknowledgement, t)
    }

    /// Acknowledgements and call checks off the front, so "Can you hear me? Great. Tell me about yourself." is judged as
    /// "Tell me about yourself." The last sentence always stays.
    static func dropLeadingAcknowledgements(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let sentences = sentences(trimmed)
        var i = 0
        while i < sentences.count - 1, isAcknowledgement(sentences[i]) || isCallCheck(sentences[i]) { i += 1 }
        return i == 0 ? trimmed : sentences[i...].joined(separator: " ")
    }

    private static func sentences(_ text: String) -> [String] {
        var out: [String] = []
        var current = ""
        for c in text {
            current.append(c)
            if c == "?" || c == "." || c == "!" { out.append(current); current = "" }
        }
        out.append(current)
        return out.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    /// The whole turn only checks the call, with acknowledgements around it at most ("Can you hear me? Great."). Auto
    /// never answers it.
    static func isWholeCallCheck(_ text: String) -> Bool {
        let parts = sentences(text)
        guard parts.contains(where: isCallCheck) else { return false }
        return parts.allSatisfy { isCallCheck($0) || isAcknowledgement($0) }
    }

    // MARK: - Holds (round 24)

    private static let holdTurn =
        #"^(?:(?:okay|ok|alright|sure|so|yeah|right|sorry)[,.!]?\s+)*(?:"#
        + #"(?:give me|just|wait|one|hold on)\s*(?:a|one)?\s*(?:moment|second|sec|minute|min)|hold on|bear with me|"#
        // Only "let me" + a look-something-up verb and an object, never an action asked of the candidate: "Let me get a sense
        // of your background" and "Let me see you reverse a linked list" are prompts, not holds (review 2026-12-02; Windows
        // PromptBuilder.cs:497 has the wider rule).
        + #"let me (?:quickly |just )?(?:see|think|check|look|pull|find|share|open|note|write|bring)(?: (?:up|at|into|over|down|through))?"#
        // An object only from a fixed list of things one looks up (review 2026-12-02: "any short object" took "Let me see
        // your approach to this" and "Let me check your knowledge of SQL" for holds and never asked the model).
        + #"(?: (?:something|that|this|it|them|one thing|a few things|(?:the|my|our|a|some) (?:notes?|questions?|link|links|screen|doc|docs|document|editor|code|problem|details|file|files|calendar|time|jd|job description|chat|slides?|sheet|spreadsheet|board|whiteboard|page|tab|window|recording|feedback form|rubric|list)|your (?:resume|cv|profile|application|portfolio|linkedin)))?"#
        + #"(?: (?:in|on|from|for) (?:the )?(?:chat|screen|zoom|teams|meet|doc|editor|system|portal))?(?: (?:up|down|out|over|real quick|quickly))?|"#
        + #"(?:i'm|im|i am) (?:just )?(?:taking|making|writing) (?:a few |some )?notes)"#
        + #"(?:\s+(?:please|quickly|here|there|now|real quick|a second|a moment))?[,.!]*$"#

    /// The reply to a turn with nothing to answer: the interviewer holding ("Give me a moment", "Let me check something"),
    /// acknowledging ("Got it", "Okay, interesting") or checking the call ("Can you see my screen now?"). Sent to the model,
    /// 3 of 10 came back empty or with only MORE TO SAY, shown as "No answer was returned" and charged, and "Can you see my
    /// screen now?" got "No, I can't see your screen" (Windows round 24). nil when anything else is in the turn.
    static func holdResponse(_ question: String) -> String? {
        let t = collapsed(question).lowercased()
        guard !t.isEmpty else { return nil }
        if matches(holdTurn, t) { return "Sure, take your time." }
        let callCheck = isCallCheck(t)
        if t.contains("?") && !callCheck { return nil }
        if callCheck && t.split(whereSeparator: { !($0.isLetter || $0.isNumber || $0 == "'") }).count <= 9 {
            if matches(#"\b(?:see|screen|share)\b"#, t) { return "Yes, I can see your screen." }
            if matches(#"\b(?:hear|audible|voice|sound|audio|mute)\b"#, t) { return "Yes, I can hear you clearly." }
            return "Yes, all good on my side."
        }
        if isAcknowledgement(t) { return matches(#"\bthank"#, t) ? "Thank you." : "Sure." }
        return nil
    }

    // MARK: - Greetings and small talk (round 25)

    /// "Hi, thank you for having me.", or "Good morning, thank you for having me." when they said good morning. Calm: no
    /// exclamation marks, no "excited", no "Hey".
    static func greetingResponse(said: String) -> String {
        let t = said.lowercased()
        for part in ["morning", "afternoon", "evening"] where matches(#"\bgood "# + part + #"\b"#, t) {
            return "Good \(part), thank you for having me."
        }
        return "Hi, thank you for having me."
    }

    /// The reply that fits the pleasantry: "Nice to meet you." is answered "Nice to meet you too.", never "Doing really well".
    static func smallTalkResponse(said: String) -> String {
        let t = said.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
        if matches(#"\b(?:nice|pleasure|good|great) to meet\b"#, t) { return "Nice to meet you too." }
        if matches(#"\b(?:good|nice|great) to see you\b"#, t) { return "Good to see you too." }
        if matches(#"\bthanks? (?:you )?for (?:coming|joining|having)"#, t) { return "Thank you for having me." }
        if matches(#"\bhope you(?:'re| are) doing well\b"#, t) { return "I am, thank you. I hope you are too." }
        if matches(#"\bhow (?:is|was|'s) your (?:day|evening|night|morning|week)\b"#, t) { return "It's been good, thank you. How about yours?" }
        return "I'm doing well, thank you. How are you?"
    }

    // MARK: - "That's all from my side" (round 23)

    private static let mySideDone =
        #"\b(?:(?:that'?s|thats|that is) all(?: (?:from|on) my (?:side|end))?|(?:that'?s|thats|that is) it (?:from|on) my (?:side|end)|"#
        + #"nothing (?:more|else) from my (?:side|end)|(?:those|these) (?:were|are) all (?:my|the) questions|that'?s all i (?:had|have)|"#
        + #"we(?:'re| are) done for (?:today|now))\b"#

    /// Where "That's all from my side", "Nothing more from my side", "Those were all my questions" ends in the turn
    /// (a character offset into the lowercased, collapsed turn), or nil when there is none or the turn moves on after it.
    /// A bare "that's it" is a confirmation ("Yes, that's it, exactly") and counts only with "from my side/end". The
    /// caller still checks that no question or task follows (PromptBuilder.requestFollows).
    static func mySideDoneEnd(_ normalizedTurn: String) -> Int? {
        let t = normalizedTurn.replacingOccurrences(of: "\u{2019}", with: "'")
        guard let r = t.range(of: mySideDone, options: .regularExpression) else { return nil }
        let after = String(t[r.upperBound...])
        let movesOn = ["?", "now", "next", "move on", "let's", "lets", "coding", "tell me", "can you", "could you", "so ", "but "]
        if movesOn.contains(where: { after.contains($0) }) { return nil }
        return t.distance(from: t.startIndex, to: r.upperBound)
    }
}
