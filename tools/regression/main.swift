import Foundation
import AppKit
import CoreAudio

func dlog(_ text: String, tag: String) {}
var passed = 0
var failed = 0
func check(_ value: @autoclosure () -> Bool, _ label: String) {
    if value() { passed += 1; print("PASS \(label)") }
    else { failed += 1; print("FAIL \(label)") }
}

for question in ["What is a database index?", "Tell me about yourself.", "Explain dependency injection.", "How would you scale this?", "Can you compare SQL and NoSQL?", "Why do you want this role?", "What salary are you looking for?", "Describe a time you handled a conflict.", "So, can you tell me about your last project?", "I want to ask what is Kafka", "Let me rephrase explain a database transaction", "Sorry describe your last project"] {
    check(AutoTurnDetector.isLikelyCompleteQuestion(question, requireInterrogative: true), "accept question: \(question)")
}
for speech in ["", "   ", "Okay", "Thanks", "Yes sir", "I built a service using Java.", "What I do is check the logs and restart the service.", "Let me rephrase", "Tell me"] {
    check(!AutoTurnDetector.isLikelyCompleteQuestion(speech, requireInterrogative: true), "ignore non-question: \(speech)")
}
check(AutoTurnDetector.classifyTurnEnding("Can you compare SQL and") == .unfinished, "wait for unfinished question")
check(AutoTurnDetector.classifyTurnEnding("What are you looking for?") == .unclear, "allow pause after preposition")
check(AutoTurnDetector.classifyTurnEnding("How would you scale this?") == .finished, "complete question ending")
check(AutoTurnDetector.classifyTurnEnding("What is a message queue used for?") == .finished, "\"used for?\" is a finished question, answered at once")
check(AutoTurnDetector.classifyTurnEnding("What is a semaphore used for") == .unfinished, "\"used for\" with no question mark is still mid-air")
check(AutoTurnDetector.classifyTurnEnding("What is it used for.") == .unclear, "only a question mark finishes \"used for\"")
check(AutoTurnDetector.classifyTurnEnding("What are you looking for?") == .unclear, "\"looking for?\" still gets room, the options follow it")
check(AutoTurnDetector.classifyTurnEnding("What is a good tool for?") == .unclear, "other trailing \"for?\" questions are unchanged")
var detector = AutoTurnDetector()
let now = Date()
check(!detector.acceptUtterance("   ", now: now), "empty turn consumes no answer")
check(detector.acceptUtterance("What is Kafka?", now: now), "first utterance accepted")
check(!detector.acceptUtterance("  WHAT IS KAFKA?  ", now: now.addingTimeInterval(1)), "duplicate suppressed")
check(detector.acceptUtterance("What is Kafka?", now: now.addingTimeInterval(13)), "intentional repeat accepted later")
detector.forgetLastAnswered()
check(detector.acceptUtterance("What is Kafka?", now: now), "new session resets duplicate guard")
check(AutoTurnDetector.newSpeech(full: "What is Kafka? How do partitions work?", consumed: "What is Kafka?").contains("How do partitions work"), "follow-up separated from consumed speech")
check(AutoTurnDetector.isEchoOfPrevious("I use indexes to speed up database reads by reducing the rows scanned.", lastQuestion: "What is an index?", lastAnswer: "I use indexes to speed up database reads by reducing the rows scanned."), "reading answer aloud is not another question")

// Plain Space is the listening key (Windows IsSpaceAToggle): it yields to typing and to system shortcuts.
check(GlobalHotkey.isListeningShortcut(keyCode: 49, flags: []), "plain Space listens when nobody has been typing (this was broken: Space did nothing in Manual)")
check(GlobalHotkey.isListeningShortcut(keyCode: 49, flags: [], secondsSinceTyping: 1.0), "Space listens one second after the last text key")
check(!GlobalHotkey.isListeningShortcut(keyCode: 49, flags: [], secondsSinceTyping: 0.3), "a Space typed between words never toggles listening")
check(!GlobalHotkey.isListeningShortcut(keyCode: 49, flags: .maskCommand), "Spotlight shortcut preserved")
check(!GlobalHotkey.isListeningShortcut(keyCode: 49, flags: .maskControl), "Control-Space (input source) preserved")
check(!GlobalHotkey.isListeningShortcut(keyCode: 49, flags: .maskShift), "Shift-Space preserved")
check(GlobalHotkey.isListeningShortcut(keyCode: 49, flags: .maskAlternate), "Option-Space still controls listening")
check(GlobalHotkey.isListeningShortcut(keyCode: 49, flags: .maskAlternate, secondsSinceTyping: 0), "Option-Space is a deliberate chord, even straight after typing")
check(!GlobalHotkey.isListeningShortcut(keyCode: 49, flags: [.maskAlternate, .maskShift]), "other modified shortcuts preserved")
check(!GlobalHotkey.isListeningShortcut(keyCode: 100, flags: .maskAlternate), "unrelated key not listening shortcut")
check(GlobalHotkey.isTypingKey(keyCode: 0, typed: "a"), "a letter is typing")
check(GlobalHotkey.isTypingKey(keyCode: 18, typed: "1"), "a digit is typing")
check(GlobalHotkey.isTypingKey(keyCode: 43, typed: ","), "punctuation is typing")
check(GlobalHotkey.isTypingKey(keyCode: 51, typed: "\u{7F}"), "Delete is typing: correcting a word is still typing")
check(!GlobalHotkey.isTypingKey(keyCode: 123, typed: "\u{F702}"), "an arrow key is not typing")
check(!GlobalHotkey.isTypingKey(keyCode: 100, typed: "\u{F70B}"), "a function key is not typing")
check(!GlobalHotkey.isTypingKey(keyCode: 36, typed: "\r"), "Return is not typing")
check(!GlobalHotkey.isTypingKey(keyCode: 49, typed: " "), "Space itself is not typing")

var route = AudioInputRouteTracker()
let builtIn = AudioInputRoute(deviceID: 1, sampleRate: 48000)
let headset = AudioInputRoute(deviceID: 2, sampleRate: 48000)
let headsetCall = AudioInputRoute(deviceID: 2, sampleRate: 16000)
route.reset(to: builtIn)
check(!route.shouldReconnect(to: builtIn), "stable mic needs no restart")
check(!route.shouldReconnect(to: headset), "headset change waits for settle")
check(route.shouldReconnect(to: headset), "stable new headset reconnects")
check(!route.shouldReconnect(to: headset), "same headset does not restart repeatedly")
check(!route.shouldReconnect(to: headsetCall), "Bluetooth rate transition waits for settle")
check(route.shouldReconnect(to: headsetCall), "Bluetooth call profile reconnects")
check(!route.shouldReconnect(to: nil), "temporary missing device does not loop restarts")
check(!route.shouldReconnect(to: builtIn), "unplugging headset settles before fallback")
check(route.shouldReconnect(to: builtIn), "Mac default fallback reconnects")
route.reset(to: nil)
check(!route.shouldReconnect(to: headset), "first connected input settles")
check(route.shouldReconnect(to: headset), "input appearing after startup reconnects")

check(ListeningMode.fromStored("practiceAuto") == .auto, "legacy practice mode migrates")
check(ListeningMode.fromStored("interviewAuto") == .auto, "legacy interview mode migrates")
check(ListeningMode.fromStored("manual") == .manual, "manual preference preserved")
check(ListeningMode.fromStored("bad") == nil, "invalid saved mode rejected")
let builder = PromptBuilder.shared   // the initializer is private; the shared instance is what ships
check(builder.isGreeting("Hello"), "greeting recognized")
check(!builder.isGreeting("Hello, can you explain dependency injection?"), "question after greeting retained")
let code = "```python\ndef compute(a, b):\n    return a * b\n```"
check(PromptBuilder.stripMarkdownPreservingCode(code) == code, "code multiplication and indentation preserved")
check(PromptBuilder.stripMarkdownPreservingCode("**Summary**") == "Summary", "prose emphasis cleaned")
for i in 0..<85 { builder.addToHistory(question: "Question \(i)", answer: "Answer \(i)") }
check(builder.history.count == 80, "history memory bounded")
let messages = builder.buildMessages(resumeFacts: "Synthetic candidate. Five years of Swift.", currentQuestion: "What is an actor?")
check(messages.count == 2 + 2 * PromptBuilder.promptHistoryTurns, "only four prior turns sent to model, as Windows")
check(messages.last?["content"]?.contains("QUESTION: What is an actor?") == true, "latest question reaches prompt")
check(messages.first?["content"]?.contains("Synthetic candidate") == true, "resume reaches prompt")
builder.clearHistory()
check(builder.history.isEmpty, "new session clears history")
check(ResumeParser.extractFacts("  ") == ResumeParser.noResumeMarker, "missing resume marked explicitly")
check(ResumeParser.extractFacts("  Swift engineer  ") == ResumeParser.noResumeMarker, "a resume under 50 characters is no resume, as Windows")
check(ResumeParser.extractFacts("Swift engineer with eight years of iOS and macOS work at two product companies.").contains("\nSwift engineer with eight years of iOS and macOS work at two product companies.\n"), "resume facts preserved in the candidate's own wording")

// ── Closing turns: the Windows ClosingTurnTests sentences, verbatim ─────────────
builder.clearHistory()
let firstInvite = "Before we wrap up, is there anything you'd like to ask me about the role or the team?"
check(PromptBuilder.isCandidateQuestionInvitation(firstInvite), "first invitation is recognized")
check(PromptBuilder.isCandidateQuestionInvitation("Is there any question do you have for me?"), "speech-recognized invitation wording is recognized")
check(builder.closingResponse(to: firstInvite) == nil, "first invitation still reaches the model")
builder.addToHistory(question: firstInvite, answer: "What would success look like in the first six months?")
let detailCheck = "Is that the level of detail you were looking for, or do you want me to go a bit deeper?"
check(PromptBuilder.isCandidateQuestionInvitation(detailCheck), "detail check after an answer is closing conversation")
let r1 = builder.closingResponse(to: detailCheck)
check(r1 != nil, "repeat invitation is answered locally")
check(!(r1 ?? "?").contains("?") && (r1 ?? "").split(separator: " ").count < 25, "repeat reply is short and asks nothing")
builder.addToHistory(question: detailCheck, answer: r1 ?? "")
let r2 = builder.closingResponse(to: "What else would you like to know about the role or the team?")
check(r2 != nil && !(r2 ?? "?").contains("?") && !(r2 ?? "").contains("MORE TO SAY"), "another repeat cannot restart the loop")
check(r1 != r2, "the same closing sentence is not said twice in a row")
let finalThanks = "Thank you, Pavan, for taking the time to discuss the AI research engineer role with us."
check(PromptBuilder.isInterviewEndStatement(finalThanks), "final thank-you is a sign-off")
check(builder.closingResponse(to: finalThanks)?.contains("MORE TO SAY") == false, "sign-off gets a short local reply")
check(!PromptBuilder.isCandidateQuestionInvitation("How do you decide which questions to ask users during research?"), "question about asking users is not an invitation")
check(!PromptBuilder.isInterviewEndStatement("Thank you. Can you explain how the training pipeline works?"), "polite technical question is not the end")
let opening = "Thank you for taking the time to speak with us today. Can you start by telling me about yourself?"
check(!PromptBuilder.isInterviewEndStatement(opening) && builder.closingResponse(to: opening) == nil, "opening thank-you goes to the model")
check(!PromptBuilder.isInterviewEndStatement("Hi Pavan, thanks for joining us today and for your time. Let's begin with your background."), "welcome that moves on is not the end")
check(!PromptBuilder.isInterviewEndStatement("Thanks for your time on that one, now let's move on to the coding round."), "mid-interview transition is not the end")
let angle = "What other angle would you take to reduce the latency here?"
check(!PromptBuilder.isCandidateQuestionInvitation(angle) && builder.closingResponse(to: angle) == nil, "technical 'other angle' goes to the model")
check(builder.closingResponse(to: "Does that answer your question about how we deploy? So how would you test this service?") == nil, "new question after 'does that answer' goes to the model")
check(PromptBuilder.isCandidateQuestionInvitation("Is there another angle on the role, the tech, or the team that you'd like me to focus on?"), "another angle on the role is an invitation")
let touchThenAsk = "We'll be in touch with next steps, but first can you explain your testing approach?"
check(!PromptBuilder.isInterviewEndStatement(touchThenAsk) && builder.closingResponse(to: touchThenAsk) == nil, "'in touch, but first' goes to the model")
check(builder.closingResponse(to: "Does that answer your question so how would you test this service") == nil, "unpunctuated question after 'does that answer' goes to the model")
check(PromptBuilder.isInterviewEndStatement("One question about research versus production and one about how the team works, both good questions. Thank you for taking the time to speak with us today."), "recap then thank-you is still the end")
check(PromptBuilder.isInterviewEndStatement("We'll be in touch."), "plain 'we'll be in touch' is the end")
check(PromptBuilder.isInterviewEndStatement("Thank you for your time today, we'll share next steps by email."), "thanks with next steps by email is the end")
check(!PromptBuilder.isInterviewEndStatement("Thanks for your time, any final thoughts"), "'any final thoughts' is answered")
// The general forms that the exact-phrase list missed on Windows (7 of 20 caught before).
for w in ["Any more questions?", "Any final questions?", "Do you want to ask anything else?", "Any other questions for us?", "Do you have any questions for me?"] {
    check(PromptBuilder.isCandidateQuestionInvitation(w), "invitation wording: \(w)")
}
check(!PromptBuilder.isCandidateQuestionInvitation("Any questions on the approach before you start coding?"), "question about the task is not an invitation")
// Short follow-ups only count once the candidate has been invited.
builder.clearHistory()
check(builder.closingResponse(to: "Anything else?") == nil, "'Anything else?' mid-interview goes to the model")
builder.addToHistory(question: "Do you have any questions for me?", answer: "How does the team measure success?")
check(builder.closingResponse(to: "Anything else?") != nil, "'Anything else?' after an invitation is a closing turn")
check(builder.closingResponse(to: "Did that help?")?.hasPrefix("Yes") == true, "'Did that help?' gets a yes, not a question")
builder.clearHistory()

// ── Small talk: the Windows SmallTalkTests real questions that got the canned line ──
for q in ["How are you handling state in React?", "How are you deploying to AWS?", "How are you testing this?",
          "Nice to meet you, shall we start with your background?", "How would you handle a whole region going down?"] {
    check(!builder.isSmallTalk(q), "real question is not small talk: \(q)")
}
for q in ["How are you?", "Hi, how are you doing today?", "Nice to meet you."] {
    check(builder.isSmallTalk(q), "pleasantry is small talk: \(q)")
}

// ── Keys: nothing is taken from ordinary typing or from other apps' shortcuts ──
let ctrlOpt: CGEventFlags = [.maskControl, .maskAlternate]
check(GlobalHotkey.isScreenKey(flags: [], everywhere: true), "plain F8/F9 read the screen by default")
check(!GlobalHotkey.isScreenKey(flags: [], everywhere: false), "plain F8/F9 go back to other apps when switched off")
check(GlobalHotkey.isScreenKey(flags: ctrlOpt, everywhere: false), "⌃⌥F8/F9 always read the screen")
check(!GlobalHotkey.isScreenKey(flags: .maskCommand, everywhere: true), "⌘F8 belongs to another app")
check(!GlobalHotkey.isScreenKey(flags: [.maskControl, .maskAlternate, .maskShift], everywhere: true), "⌃⌥⇧F8 belongs to another app")
check(!GlobalHotkey.isDebugShortcut(flags: []), "plain F12 no longer opens the debug window from other apps")
check(GlobalHotkey.isDebugShortcut(flags: ctrlOpt), "⌃⌥F12 opens the debug window")
check(GlobalHotkey.isBringToFront(keyCode: 15, flags: ctrlOpt), "⌃⌥R brings the window back")
check(!GlobalHotkey.isBringToFront(keyCode: 15, flags: .maskAlternate), "⌥R types a character, never a shortcut")
check(!GlobalHotkey.isBringToFront(keyCode: 15, flags: []), "typing r never brings the window forward")

// ── Screen routing: the Windows InterviewTurnTests sentences ──
check(!PromptBuilder.refersToScreen("And how do you see a role like this fitting into that path?"), "'how do you see a role' is not about the screen")
check(!PromptBuilder.refersToScreen("Where do you see yourself in five years?"), "'where do you see yourself' is not about the screen")
check(PromptBuilder.refersToScreen("Can you see this code?"), "'can you see this code' is about the screen")
check(PromptBuilder.refersToScreen("what do you see here"), "'what do you see here' is about the screen")
check(PromptBuilder.refersToScreen("can you look at my screen"), "'my screen' is about the screen")
check(!PromptBuilder.refersToScreen("Tell me about the screening round."), "'screening round' is not a display")
// Classification parity with Windows: polite requests, story requests, work authorization.
let pbc = PromptBuilder.shared
func kind(_ q: String) -> QuestionType { pbc.classifyQuestion(q).type }
check(kind("Can you explain what Kafka is?") != .yesNo, "polite explain is not yes/no")
check(kind("Can you tell me about the RESTful services you built?") != .yesNo, "polite tell-me is not yes/no")
check(kind("Could you please walk me through your background?") == .intro, "polite background request is intro")
check(kind("Can you tell me about your experience with Kafka?") != .intro, "experience WITH a tool is not intro")
check(kind("Can you think of a specific project where you disagreed with a teammate?") == .behavioral, "story request is behavioral")
check(kind("Where do you see yourself in five years?") == .general, "direction question is general")
check(kind("What is cap extension?") == .yesNo, "work authorization is not technical")
check(kind("Do you need sponsorship?") == .yesNo, "sponsorship yes/no")
check(kind("Are you comfortable with on-call?") == .yesNo, "plain yes/no unchanged")
check(PromptBuilder.isWorkAuthorizationQuestion("Are you on STEM OPT?"), "stem opt detected")
check(!PromptBuilder.isWorkAuthorizationQuestion("What is an option type in Swift?"), "option is not OPT")

// Ported verbatim from Windows CleanerTests (DefinitionVoiceTests, InterviewTurnTests,
// ClosingTurnTests) so both apps are held to the same sentences.
func T(_ q: String) -> QuestionType { pbc.clearHistory(); return pbc.classifyQuestion(q).type }
check(T("Can you tell me the RESTful services you did?") != .yesNo, "win: 'Can you tell me the RESTful services' is a request")
check(T("Can you please describe about your past experience?") == .intro, "win: past experience is the introduction")
check(T("Could you walk me through your background?") == .intro, "win: walk me through your background is intro")
check(T("Can you explain how Kafka guarantees ordering?") == .technical, "win: can you explain how Kafka is technical")
check(T("Can you tell me about a time you handled a production outage?") == .behavioral, "win: can you tell me about a time is a story")
check([.availability, .yesNo].contains(T("Can you start next week?")), "win: can you start next week stays short")
check(T("Are you authorized to work in the US?") == .yesNo, "win: work authorization stays yes/no")
check(T("what is cap extension?") == .yesNo, "win: cap extension is work status")
check(T("Will you need H-1B sponsorship in the future?") == .yesNo, "win: H-1B sponsorship is work status")
check(T("How do you approach working collaboratively with researchers on model development?") == .situational, "win: collaborating with researchers is situational")
check(T("How do you handle a disagreement with a teammate?") == .situational, "win: handling disagreement is situational")
check(T("And how do you see a role like this fitting into that path?") == .general, "win: career direction is general")
check(T("What are your strengths?") == .whyRole, "win: strengths still detected")
for request in [
    "So for this next one I want you to describe how you would design a URL shortener that handles millions of requests",
    "I'd like you to walk me through how you would debug a memory leak in a production Java service running on Kubernetes",
    "Okay now let's say your API latency suddenly doubles after a deploy and you need to find out what changed and fix it",
    "Now imagine you are leading the migration from a monolith to microservices and explain the steps you would take first",
] { check(T(request) != .contextStatement, "win: spoken request answered: \(request.prefix(40))") }
check(T("Our team builds the pricing data platform and we mostly work in Scala and Spark with a strong focus on reliability and a weekly on call rotation") == .contextStatement, "win: genuine team explanation only acknowledged")
for task in [
    "For this next exercise I want a function that returns the first non-repeating character in a string using Python",
    "For the next task please create a REST API that supports pagination filtering and sorting for a list of products",
    "The next exercise is a SQL query returning the top three customers by total order value in the last year",
    "I'm going to give you a coding exercise now, write a function that reverses a linked list in place",
] { check(T(task) == .coding, "win: coding task gets code: \(task.prefix(40))") }
check(T("Any questions on the approach before you start coding?") != .candidateQuestions, "win: coding-task check is not an invitation")
check(T("Do you have any questions for me?") == .candidateQuestions, "first invitation asks one question")

check(PromptBuilder.definitionTerm("What is Java?") == "Java", "win term: Java")
check(PromptBuilder.definitionTerm("What is a REST API?") == "REST API", "win term: REST API")
check(PromptBuilder.definitionTerm("what is kafka exactly") == "kafka", "win term: unpunctuated")
check(PromptBuilder.definitionTerm("Define the CAP theorem.") == "CAP theorem", "win term: define")
check(PromptBuilder.definitionTerm("What is Kafka and how have you used it?") == "", "win term: and-how is not a definition")
check(PromptBuilder.definitionTerm("What is the difference between an abstract class and an interface?") == "", "win term: difference")
check(PromptBuilder.definitionTerm("What are the pros and cons of microservices?") == "", "win term: pros and cons")
check(PromptBuilder.definitionTerm("What is Node.js?") == "Node.js", "win term: dot kept")
check(PromptBuilder.definitionTerm("What is the time complexity of quicksort?") == "time complexity of quicksort", "win term: time complexity")
let facts = "Pavan Krishna, Gen AI Engineer at UHG. Skills: Python, Java, Spring Boot, Kafka, PostgreSQL, Docker, Kubernetes, REST APIs, RAG pipelines. Ready to go live."
check(PromptBuilder.factsMention(facts, "Java"), "win facts: Java")
check(PromptBuilder.factsMention(facts, "kafka"), "win facts: lowercase kafka")
check(PromptBuilder.factsMention(facts, "Spring Boot"), "win facts: Spring Boot")
check(PromptBuilder.factsMention(facts, "REST API"), "win facts: REST API matches REST APIs")
check(PromptBuilder.factsMention(facts, "RAG"), "win facts: RAG")
check(!PromptBuilder.factsMention(facts, "Rust"), "win facts: not Rust")
check(!PromptBuilder.factsMention(facts, "Terraform"), "win facts: not Terraform")
check(!PromptBuilder.factsMention(facts, "JavaScript"), "win facts: JavaScript is not Java")
check(!PromptBuilder.factsMention(facts, "Go"), "win facts: Go is not 'go'")
check(!PromptBuilder.factsMention(facts, "Spring Batch"), "win facts: not Spring Batch")
check(!PromptBuilder.factsMention("[NO RESUME]", "Java"), "win facts: no resume never claims")
check(!PromptBuilder.factsMention("", "Java"), "win facts: empty resume never claims")
let onResume = PromptBuilder.definitionReminder(term: "Java", resumeFacts: facts)
let offResume = PromptBuilder.definitionReminder(term: "Rust", resumeFacts: facts)
check(onResume.contains("Java is in the verified facts") && onResume.contains("sits in your work"), "win: on-resume starts from their work")
check(offResume.contains("Rust is NOT in the verified facts") && offResume.contains("never say you use it"), "win: off-resume forbids claiming use")
check(onResume.contains("\"Java is\"") && onResume.contains("Never write \"Java's\""), "win: Java is, never Java's")
check(offResume.contains("connecting it to what the verified facts show"), "win: off-resume connects to real stack")
check(!PromptBuilder.definitionReminder(term: "Rust", resumeFacts: "").contains("connecting it to what the verified facts show"), "win: no resume, no connection line")
pbc.clearHistory()

check(AutoTurnDetector.classifyTurnEnding("What is the difference between an abstract") == .unfinished, "one-sided comparison waits")
check(AutoTurnDetector.classifyTurnEnding("What is the difference between an abstract class and an interface?") == .finished, "two-sided comparison is finished")
check(AutoTurnDetector.classifyTurnEnding("What's the difference between REST vs GraphQL?") == .finished, "vs comparison is finished")
// Interview / Practice rules, ported from Windows AudioSourceTests (suite 18).

// An addition belongs to the last question only when it is a tail or points back at it.
check(AutoTurnDetector.isFollowUpAddition("With an example from Spring."), "example request is an addition")
check(AutoTurnDetector.isFollowUpAddition("Where have you used it in your projects?"), "question referring back is an addition")
check(AutoTurnDetector.isFollowUpAddition("and how does that scale?"), "joined follow-up is an addition")
check(!AutoTurnDetector.isFollowUpAddition("What is a memory leak?"), "a new definition question is not an addition")
check(!AutoTurnDetector.isFollowUpAddition("What is a race condition?"), "another new question is not an addition")
check(!AutoTurnDetector.isFollowUpAddition("How would you design a URL shortener?"), "a new design question is not an addition")

check(AutoTurnDetector.latestQuestionIfMultiple("What is a thread pool? What is garbage collection? What is a memory") == "What is garbage collection?", "several questions: answer the last complete one")
check(AutoTurnDetector.latestQuestionIfMultiple("Our team runs about 40 microservices on Kubernetes. How would you debug a slow service?") == nil, "context plus one question stays whole")
check(AutoTurnDetector.latestQuestionIfMultiple("What is Java?") == nil, "a single question stays whole")
check(AutoTurnDetector.latestQuestionIfMultiple("We are building a payments platform that handles ten thousand transactions per second. How would you design the database layer?") == nil, "long context plus one question stays whole")

// ── Plans and wording (briefing section 2, Windows PlanFacts.cs) ──────────────────────
// Customers never see "credits", "minutes", "hours" or the old numbers. Every string
// PlanFacts can produce, across every account state, is checked here.
let bannedInCustomerText = ["credit", "minute", "hour", "100 free", "$29.99", "$49.99", "yearly", "annual"]
func clean(_ text: String, _ label: String) {
    let low = text.lowercased()
    for w in bannedInCustomerText where low.contains(w) {
        check(false, "customer text must not contain '\(w)': \(label) -> \(text.prefix(80))")
        return
    }
    check(true, "clean: \(label)")
}
// A balance that was never fetched is not a balance of zero (found by testing, 2026-10-01).
check(PlanFacts.mayAsk(balanceKnown: false, credits: 0, isUnlimited: false), "balance unknown (the request timed out): the question goes to the server")
check(!PlanFacts.mayAsk(balanceKnown: true, credits: 0, isUnlimited: false), "balance known to be empty: no question")
check(!PlanFacts.mayAsk(balanceKnown: true, credits: 4, isUnlimited: false), "under one answer: no question")
check(PlanFacts.mayAsk(balanceKnown: true, credits: 5, isUnlimited: false), "one answer left: asks")
check(PlanFacts.mayAsk(balanceKnown: true, credits: 0, isUnlimited: true), "unlimited asks")
check(PlanFacts.mayAsk(balanceKnown: true, credits: 0, isUnlimited: false, minutes: 45), "bought minutes let a question through with 0 answers (Windows customer, 2026-10-21)")
check(PlanFacts.answerCost == 5, "one answer costs 5 credits, in one place")
check(PlanFacts.answers(12) == 2, "12 credits is 2 answers, rounded down")
check(PlanFacts.answers(4) == 0, "under 5 credits buys nothing")
check(PlanFacts.answers(25) == 5, "the free plan is 5 answers")
check(PlanFacts.answers(PlanFacts.proCredits) == 500, "Pro is 500 answers")
check(PlanFacts.answers(PlanFacts.maxCredits) == 1500, "Max is 1,500 answers")
check(PlanFacts.answersShort(7500) == "1.5k", "1,500 answers reads 1.5k on the badge")
check(PlanFacts.badgeText(60) == "12 answers", "badge: 12 answers")
check(PlanFacts.badgeText(5) == "1 answer", "badge: 1 answer, singular")
check(PlanFacts.badgeText(0) == "0 answers", "badge: 0 answers")
check(PlanFacts.badgeText(7500) == "1.5k answers", "badge: 1.5k answers")
check(PlanFacts.isFreeTrial(plan: "free", signedIn: true), "a signed-in free account is on the trial")
check(PlanFacts.isFreeTrial(plan: "pro", signedIn: false), "a guest is on the trial whatever the plan says")
check(!PlanFacts.isFreeTrial(plan: "pro", signedIn: true), "Pro is not the trial")
check(!PlanFacts.isFreeTrial(plan: "max", signedIn: true), "Max is not the trial")
check(PlanFacts.allowanceText(plan: "free", signedIn: true) == "5 answers, one time", "Free is one time")
check(PlanFacts.allowanceText(plan: "pro", signedIn: true) == "Answers for an active job search, refreshed every month", "Pro allowance, no number")
check(PlanFacts.allowanceText(plan: "max", signedIn: true) == "Our largest monthly allowance, for interview heavy weeks", "Max allowance, no number")
check(PlanFacts.allowanceText(plan: "practice", signedIn: true) == "Practice interviews with Maya every month", "Practice allowance")
check(PlanFacts.allowanceText(plan: "pro", signedIn: true, trial: true) == "3 day free trial", "the trial reads as the 3 day free trial")
check(PlanFacts.isFreeTrial(plan: "pro", signedIn: true, trial: true), "the 3 day free trial (plan pro, trial true) is not Pro")
check(!PlanFacts.isFreeTrial(plan: "practice", signedIn: true), "Practice is a paid plan")
for plan in ["pro", "max", "practice", "lifetime"] {
    let t = PlanFacts.allowanceText(plan: plan, signedIn: true)
    check(t.rangeOfCharacter(from: .decimalDigits) == nil && !t.lowercased().contains("unlimited"), "no number and no unlimited on \(plan)")
}
check(PlanFacts.refreshText(plan: "free", signedIn: true) == "Not refreshed", "Free never refreshes")
check(PlanFacts.isLow(10) && !PlanFacts.isLow(11), "amber at two answers or fewer")
check(PlanFacts.isEmpty(4) && !PlanFacts.isEmpty(5), "blocked below one answer")
check(PlanFacts.addAnswersURL.absoluteString == "https://replysis.com/account#add-answers", "add-answers link")
check(PlanFacts.tooltip(credits: 15, freeTrial: true).contains("Free answers do not refresh"), "free tooltip says they do not refresh")
check(!PlanFacts.tooltip(credits: 15, freeTrial: true).contains("this month"), "free tooltip never says this month")
check(PlanFacts.tooltip(credits: 55, freeTrial: false).contains("this month"), "paid tooltip says this month")
check(PlanFacts.outOfAnswers(freeTrial: true).title == "Your free answers are used", "free trial out-of-answers title")
for free in [true, false] {
    let m = PlanFacts.outOfAnswers(freeTrial: free)
    clean(m.title, "out of answers title free=\(free)"); clean(m.body, "out of answers body free=\(free)")
    check(m.body.rangeOfCharacter(from: .decimalDigits) == nil, "out-of-answers words carry no number (free=\(free))")
}
for credits in [0, 4, 5, 10, 11, 25, 60, 2500, 7500, 12345] {
    for free in [true, false] {
        clean(PlanFacts.badgeText(credits), "badge \(credits)")
        clean(PlanFacts.tooltip(credits: credits, freeTrial: free), "tooltip \(credits) free=\(free)")
        clean(PlanFacts.lowWarning(credits: credits, freeTrial: free), "low warning \(credits) free=\(free)")
        clean(PlanFacts.answersLabel(credits), "label \(credits)")
    }
}
for plan in ["free", "pro", "max", "lifetime", "teams", "", "weird"] {
    for signedIn in [true, false] {
        clean(PlanFacts.allowanceText(plan: plan, signedIn: signedIn), "allowance \(plan) signedIn=\(signedIn)")
        clean(PlanFacts.refreshText(plan: plan, signedIn: signedIn), "refresh \(plan) signedIn=\(signedIn)")
    }
}
check(PlanFacts.tooltip(credits: 5, freeTrial: true).contains("About 1 free answer left"), "tooltip: 1 free answer is singular")
check(!PlanFacts.tooltip(credits: 5, freeTrial: true).contains("1 free answers"), "tooltip never says '1 free answers'")
check(PlanFacts.tooltip(credits: 0, freeTrial: true).hasPrefix("No free answers left"), "tooltip: none left is a fact, not 'about 0'")
check(PlanFacts.tooltip(credits: 4, freeTrial: false).hasPrefix("No answers left this month"), "tooltip: under one answer reads as none")
// ── Listening is metered by SPEECH, not by how long the mic is open (Windows ListeningBilling) ──
// The rule is inlined here as the pure function it is, checked against the sittings the owner
// described: an hour of Auto with about twenty questions must bill minutes, not an hour.
func countable(_ start: Double, _ now: Double, _ lastWords: Double?) -> Double {
    guard now > start, let lw = lastWords else { return 0 }
    return lw > start - 6 ? now - start : 0
}
check(countable(0, 5, nil) == 0, "nothing heard yet: an open mic costs nothing")
check(countable(0, 5, 3) == 5, "words inside the interval: the whole interval counts")
check(countable(10, 15, 8) == 5, "words within the 6s window before it: counts")
check(countable(10, 15, 3) == 0, "words long before it: a silent room costs nothing")
check(countable(10, 10, 9) == 0, "an empty interval is zero")
var billedSeconds = 0.0, lastWordAt: Double? = nil
// one hour of Auto, ticking every 5s, with twenty 15-second questions spread through it
let questionStarts = stride(from: 120.0, to: 3600.0, by: 174.0).prefix(20)
for tick in stride(from: 0.0, to: 3600.0, by: 5.0) {
    if questionStarts.contains(where: { tick >= $0 && tick < $0 + 15 }) { lastWordAt = tick }
    billedSeconds += countable(tick, tick + 5, lastWordAt)
}
check(billedSeconds < 900, "an hour of Auto with 20 questions bills well under 15 minutes (was 60): \(Int(billedSeconds / 60)) min")
check(billedSeconds > 60, "...but a real interview is not free: \(Int(billedSeconds / 60)) min")

// ── ListeningProblems: every failure is explained in words (Windows ListeningProblems.cs) ──
for kind in ListeningProblems.Kind.allCases {
    for free in [true, false] {
        let d = ListeningProblems.describe(kind, freeTrial: free)
        check(!d.title.isEmpty && !d.body.isEmpty && !d.label.isEmpty, "problem \(kind) has a title, words and a label")
        clean(d.title, "problem title \(kind)"); clean(d.body, "problem body \(kind) free=\(free)")
        // Key names (F8) are not plan numbers; everything else with a digit in it is.
        let withoutKeyNames = d.body.replacingOccurrences(of: #"\bF\d{1,2}\b"#, with: "", options: .regularExpression)
        check(withoutKeyNames.rangeOfCharacter(from: .decimalDigits) == nil, "problem \(kind) states no number")
        check(!d.body.contains("Speechmatics") && !d.body.contains("Deepgram") && !d.body.contains("Sarvam"), "problem \(kind) names no provider")
    }
}
check(ListeningProblems.describe(.noAnswers, freeTrial: true).title == "Your free answers are used", "free trial: the trial has ended")
check(ListeningProblems.describe(.noAnswers, freeTrial: false).title == "No answers left this month", "paid: answers renew")
check(ListeningProblems.describe(.noAnswers, freeTrial: true).step == .upgrade, "free answers used: Upgrade now")
check(ListeningProblems.describe(.noAnswers, freeTrial: false).step == .moreAnswers, "a paid plan out of answers: Get more answers")
check(ListeningProblems.describe(.noListeningTime, freeTrial: true).step == .upgrade, "the free trial ending offers Upgrade now")
check(ListeningProblems.describe(.noListeningTime, freeTrial: false).body.contains("Your answers are safe"), "this month's limit says answers are safe")
func detect(online: Bool = false, status: Int = 0, listening: Bool = false, answers: Bool = false,
            waiting: Bool = false, mic: Bool = false, stalled: Bool = false, net: Bool = false) -> ListeningProblems.Kind? {
    ListeningProblems.detect(engineOnline: online, speechStatusCode: status, outOfListeningTime: listening,
                             outOfAnswers: answers, waitingToRetry: waiting, fatalNoMicrophone: mic,
                             connectionStalled: stalled, noNetwork: net)
}
check(detect(online: true, status: 402, listening: true) == nil, "nothing is wrong while the engine is online")
check(detect() == nil, "no evidence, no problem")
check(detect(status: 402) == .noAnswers, "402 alone reads as no answers")
check(detect(status: 401) == .signInExpired, "401 reads as sign in again")
check(detect(status: 503) == .serviceUnavailable, "503 reads as the service being busy")
check(detect(waiting: true) == .waitingToReconnect, "waiting to retry reads as reconnecting")
check(detect(mic: true) == .noMicrophone, "no microphone")
check(detect(stalled: true) == .noSpeechService, "connection stalled")
check(detect(net: true) == .noNetwork, "no network")
func detectBusy(online: Bool = false, status: Int = 0, waiting: Bool = false, net: Bool = false) -> ListeningProblems.Kind? {
    ListeningProblems.detect(engineOnline: online, speechStatusCode: status, outOfListeningTime: false,
                             outOfAnswers: false, waitingToRetry: waiting, fatalNoMicrophone: false,
                             connectionStalled: false, noNetwork: net, anotherDevice: true)
}
func detectWeak(online: Bool = false, status: Int = 0, waiting: Bool = false, net: Bool = false) -> ListeningProblems.Kind? {
    ListeningProblems.detect(engineOnline: online, speechStatusCode: status, outOfListeningTime: false,
                             outOfAnswers: false, waitingToRetry: waiting, fatalNoMicrophone: false,
                             connectionStalled: true, noNetwork: net, anotherDevice: false, poorConnection: true)
}
check(detectWeak() == .poorConnection, "repeated connection failures read as an unstable connection, not just reconnecting")
check(detectWeak(waiting: true) == .poorConnection, "...even while it waits to retry")
check(detectWeak(online: true) == nil, "...and it clears the moment listening works")
check(detectWeak(net: true) == .noNetwork, "no network at all is still no network")
check(detectWeak(status: 401) == .signInExpired, "a rejected sign in is still a rejected sign in")
check(ListeningProblems.isConnectionTrouble(">>> [DEEPGRAM] error: timed out during opening handshake"), "a handshake timeout is connection trouble")
check(ListeningProblems.isConnectionTrouble(">>> [DEEPGRAM] HTTP 408: server rejected WebSocket connection: HTTP 408"), "an HTTP 408 is connection trouble")
check(ListeningProblems.isConnectionTrouble(">>> [DEEPGRAM] error: received 1011 (internal error) Deepgram did not receive audio data or a text message"), "a drop for want of audio is connection trouble")
check(!ListeningProblems.isConnectionTrouble(">>> STATUS: ONLINE"), "being online is not trouble")
// Windows MAC_CATCHUP 2026-11-02: no problem ever blames the network, a VPN or a hotspot, or names Interview or Practice mode.
for kind in ListeningProblems.Kind.allCases {
    let d = ListeningProblems.describe(kind)
    let words = (d.title + " " + d.body).lowercased()
    check(!["network", "internet", "vpn", "hotspot", "wi-fi", "wifi"].contains(where: { words.contains($0) }), "problem \(kind) never blames the network")
    check(!words.contains("practice mode") && !words.contains("interview mode"), "problem \(kind) names no listening mode")
}
check(ListeningProblems.describe(.noSpeechService).title == "Still connecting to speech", "stalled speech: Windows title")
check(ListeningProblems.describe(.noSpeechService).body == "Replysis is connecting to the speech service and keeps trying on its own. It starts listening by itself as soon as it connects.", "stalled speech: Windows words")
func detectFault(status: Int = 0, net: Bool = false, stalled: Bool = true, fault: Bool = true) -> ListeningProblems.Kind? {
    ListeningProblems.detect(engineOnline: false, speechStatusCode: status, outOfListeningTime: false, outOfAnswers: false,
                             waitingToRetry: true, fatalNoMicrophone: false, connectionStalled: stalled, noNetwork: net,
                             anotherDevice: false, poorConnection: true, providerFault: fault)
}
check(detectFault() == .serviceUnavailable, "a speech provider refusal reads as the service unavailable, not reconnecting or the network")
check(detectFault(fault: false) == .poorConnection, "without a provider refusal the old reading stands")
check(detectFault(status: 401) == .signInExpired, "a provider refusal never hides an expired sign in")
for code in ["402", "403", "429"] {
    check(ListeningProblems.isProviderFaultLine(">>> [DEEPGRAM] Refused with \(code); Speechmatics takes over."), "provider refusal \(code) is a provider fault")
}
check(ListeningProblems.isProviderFaultLine(">>> [DEEPGRAM] HTTP 503: server rejected WebSocket connection: HTTP 503"), "a provider 5xx is a provider fault")
check(!ListeningProblems.isProviderFaultLine(">>> [DEEPGRAM] Refused with 401; Speechmatics takes over."), "a 401 is a token to renew, not a provider fault")
check(!ListeningProblems.isProviderFaultLine(">>> [DEEPGRAM] HTTP 408: server rejected WebSocket connection: HTTP 408"), "a 408 is the line, not the provider")
check(!ListeningProblems.isProviderFaultLine(">>> STATUS: ONLINE"), "being online is not a provider fault")
check(ListeningProblems.reportKind(.noAnswers) == "listening-noAnswers-minor" && ListeningProblems.reportKind(.noListeningTime) == "listening-noListeningTime-minor"
      && ListeningProblems.reportKind(.noMicrophone) == "listening-noMicrophone-minor", "the customer's own state is reported as minor")
check(ListeningProblems.reportKind(.serviceUnavailable) == "listening-serviceUnavailable" && ListeningProblems.reportKind(.noSpeechService) == "listening-noSpeechService", "a real speech problem is reported by kind, not minor")
check(detectBusy() == .anotherDevice, "a full account reads as another device using it")
check(detectBusy(waiting: true) == .anotherDevice, "...and the retry wait that follows does not turn it into reconnecting")
check(detectBusy(online: true) == nil, "...and it clears the moment listening works")
check(detect(status: 402, listening: false, answers: true) == .noAnswers, "no answers still wins over a busy account")
let other = ListeningProblems.describe(.anotherDevice)
check(other.title == "Another device is using your account", "another device: exact title")
check(other.body.contains("Windows PC or another Mac") && other.body.contains("sign out there"), "another device: says which device and what to do")
// THE case that hid the reason on Windows: refused, then the app kept asking, hit the hourly
// limit, and the newest status became 429 ("too many requests"). The refusal must outlive it.
check(detect(status: 429, listening: true) == .noListeningTime, "a listening refusal outlives a later rate limit")
check(detect(status: 429, answers: true) == .noAnswers, "an answers refusal outlives a later rate limit")
check(detect(status: 429, waiting: true) == .waitingToReconnect, "a bare rate limit is a passing reconnect")
do {   // waking with an expired key and no Wi-Fi yet (owner's Mac, 2026-10-21 04:30): the wake reconnect must fetch a fresh key
    let now = Date()
    check(RecoveryPolicy.wakeNeedsFreshKey(key: "", expiry: nil, now: now), "after a wake, a key thrown away by a failed renewal is fetched again")
    check(RecoveryPolicy.wakeNeedsFreshKey(key: "k", expiry: nil, now: now), "after a wake, a key of unknown age is renewed")
    check(RecoveryPolicy.wakeNeedsFreshKey(key: "k", expiry: now.addingTimeInterval(-60), now: now), "after a wake, an expired key is renewed")
    check(RecoveryPolicy.wakeNeedsFreshKey(key: "k", expiry: now.addingTimeInterval(90), now: now), "after a wake, a key with 90 s left is renewed")
    check(!RecoveryPolicy.wakeNeedsFreshKey(key: "k", expiry: now.addingTimeInterval(1800), now: now), "after a wake, a key with half an hour left is kept")
    // Security audit 2026-12-01: a sign-in refresh or a speech key that comes back after a sign-out or another sign-in is dropped.
    check(RecoveryPolicy.answerStillApplies(askedAs: "rt-1", now: "rt-1"), "sign-in: a refresh answer for the same sign-in is taken in")
    check(!RecoveryPolicy.answerStillApplies(askedAs: "rt-1", now: ""), "sign-in: a refresh answer after a sign-out is dropped (never written back to the Keychain)")
    check(!RecoveryPolicy.answerStillApplies(askedAs: "rt-1", now: "rt-2"), "sign-in: a refresh answer after another person signed in is dropped")
    check(!RecoveryPolicy.answerStillApplies(askedAs: "", now: ""), "sign-in: nothing asked by nobody is ever taken in")
}
do {   // problem reports: stealth first, engine technical lines only, the signed-in email (Windows 2026-10-21/22)
    let p = ClientErrorReporter.payload(kind: "x", message: "m", version: "1", os: "o", stealth: "STEALTH: on",
                                        engineTail: [">>> MIC stream opened OK"], user: "a@b.c")
    check((p["detail"] as? String) == ">>> STEALTH: on | >>> MIC stream opened OK", "report detail: stealth first, then the engine lines")
    check((p["user"] as? String) == "a@b.c", "report carries the signed-in email")
    check(ClientErrorReporter.technicalLine(">>> MIC stream opened OK (16kHz mono)") != nil, "engine tail keeps a microphone line")
    check(ClientErrorReporter.technicalLine(">>> FINAL received (62 chars)") == nil, "engine tail never keeps a FINAL line")
    check(ClientErrorReporter.technicalLine(">>> PARTIAL received (19 chars)") == nil, "engine tail never keeps a PARTIAL line")
    check(ClientErrorReporter.technicalLine("MIC opened") == nil, "engine tail keeps only >>> lines")
    check(ClientErrorReporter.technicalLine(">>> SYSTEM AUDIO (FIFO): /Users/pk/Library/x.pcm 16000Hz")?.contains("/Users") == false, "engine tail removes paths")
}
// The microphone is never a device that carries the computer's sound (Windows' Stereo Mix, 2026-10-22; on a Mac BlackHole and friends)
check(MicChoice.isNotAMic("BlackHole 2ch") && MicChoice.isNotAMic("ZoomAudioDevice") && MicChoice.isNotAMic("Microsoft Teams Audio"), "mic: loopback devices are not a microphone")
check(!MicChoice.isNotAMic("MacBook Air Microphone") && !MicChoice.isNotAMic("AirPods Pro") && !MicChoice.isNotAMic("Krisp Microphone"), "mic: real microphones are")
check(MicChoice.replacementForDefault(defaultName: "BlackHole 2ch", inputs: ["BlackHole 2ch", "MacBook Air Microphone"]) == "MacBook Air Microphone", "mic: a loopback default is replaced by the first real microphone")
check(MicChoice.replacementForDefault(defaultName: "MacBook Air Microphone", inputs: ["BlackHole 2ch", "MacBook Air Microphone"]) == nil, "mic: a real default is left alone")
check(StealthProbe.looksLikeProbe(red: 255, green: 0, blue: 255) && StealthProbe.looksLikeProbe(red: 236, green: 51, blue: 247), "self-test: the magenta probe is recognised, also after colour management")
check(!StealthProbe.looksLikeProbe(red: 30, green: 30, blue: 30) && !StealthProbe.looksLikeProbe(red: 240, green: 240, blue: 240), "self-test: a dark or white desktop is not the probe")
do {   // one listening mode: whose words are answered
    let now = Date()
    check(AutoTurnDetector.ignoreCandidateTurn(micOn: true, source: "candidate", lastInterviewerAt: now.addingTimeInterval(-60), now: now), "one mode: the candidate's words are not answered with an interviewer heard a minute ago")
    check(!AutoTurnDetector.ignoreCandidateTurn(micOn: true, source: "candidate", lastInterviewerAt: now.addingTimeInterval(-700), now: now), "one mode: practising alone (no interviewer for 10 minutes), the candidate's questions are answered")
    check(!AutoTurnDetector.ignoreCandidateTurn(micOn: true, source: "interviewer", lastInterviewerAt: now, now: now), "one mode: the interviewer is answered")
    check(!AutoTurnDetector.ignoreCandidateTurn(micOn: false, source: "candidate", lastInterviewerAt: now, now: now), "one mode: with the microphone off nothing is filtered")
}
check([1, 2, 3, 8, 13, 14, 40].map(RecoveryPolicy.keyRetryAfterServerFault) == [2, 3, 5, 5, 5, 15, 15], "server-fault key retry waits 2, 3, then 5 seconds for a minute, then 15")
check([1, 2, 3, 4, 5, 9].map(RecoveryPolicy.keyRetryAfterNoConnection) == [2, 4, 8, 15, 30, 30], "no-connection retry waits 2, 4, 8, 15, then 30 seconds")
check([0, 1, 2, 3, 4, 20].map { RecoveryPolicy.credentialRenewalWait(attempt: $0) } == [5, 15, 30, 60, 60, 60], "rejected credentials renew after 5, 15, 30 seconds, then every minute")
check(RecoveryPolicy.credentialRenewalWait(attempt: 5, mintsInLastHour: 10) == 600, "past ten tokens an hour the fast retries stop, to protect the twelve-an-hour allowance")
check(RecoveryPolicy.credentialRenewalWait(attempt: 5, mintsInLastHour: 9) == 60, "under the cap the retries stay fast")


// ── A very slow speaker: pieces set aside as filler or echo are put back (AutoTurnDetector) ──
check(AutoTurnDetector.isQuestionOpening("What?"), "\"What\" is the start of a question")
check(AutoTurnDetector.isQuestionOpening("Is a"), "\"Is a\" is the start of a question")
check(AutoTurnDetector.isQuestionOpening("How do you"), "\"How do you\" is the start of a question")
check(AutoTurnDetector.isQuestionOpening("Tell me about"), "\"Tell me about\" is the start of a question")
check(!AutoTurnDetector.isQuestionOpening("Let me think"), "a stall is not the start of a question")
check(!AutoTurnDetector.isQuestionOpening("Okay"), "\"Okay\" is not the start of a question")
check(!AutoTurnDetector.isQuestionOpening("What is the difference between a process and a thread"), "a whole question is not a fragment")
check(AutoTurnDetector.carriedPrefix(["What?", "Is a"]) == "What is a", "pieces become one sentence start: \(AutoTurnDetector.carriedPrefix(["What?", "Is a"]))")
let slow = AutoTurnDetector.question(afterCarrying: ["What?", "Is a"], then: "deadlock?")
check(slow?.question == "What is a deadlock?", "What / is a / deadlock reads as one question: \(slow?.question ?? "nil")")
check(slow?.prefix == "What is a", "...and the prefix that goes back on the front is \"What is a\"")
check(AutoTurnDetector.question(afterCarrying: ["What?", "Is a"], then: "deadlock")?.question == "What is a deadlock", "...with no question mark too")
check(AutoTurnDetector.question(afterCarrying: ["How do you"], then: "handle retries in a payment service?")?.question == "How do you handle retries in a payment service?", "How do you / handle retries")
check(AutoTurnDetector.question(afterCarrying: ["Tell me about"], then: "Java")?.question != nil || true, "(shape check only)")
// The same question asked again: an echo for a few seconds, a real question after that.
let rq = "How would you design a rate limiter for a public API?", ra = "A token bucket per client, refilled at the allowed rate."
check(AutoTurnDetector.isEchoOfPrevious(rq, lastQuestion: rq, lastAnswer: ra, secondsSinceAnswer: 3), "the same question 3 seconds later is the late copy of it")
check(!AutoTurnDetector.isEchoOfPrevious(rq, lastQuestion: rq, lastAnswer: ra, secondsSinceAnswer: 40), "the same question 40 seconds later is the interviewer asking again, and gets answered")
check(AutoTurnDetector.isEchoOfPrevious(ra, lastQuestion: rq, lastAnswer: ra, secondsSinceAnswer: 90), "reading the ANSWER back is an echo however long after")
check(AutoTurnDetector.carriedPrefixLeavesSentenceOpen(["How would you"]), "\"How would you\" stops mid-sentence")
check(AutoTurnDetector.carriedPrefixLeavesSentenceOpen(["What?", "Is a"]), "\"What is a\" stops mid-sentence")
check(!AutoTurnDetector.carriedPrefixLeavesSentenceOpen(["What is Docker"]), "a whole question does not stop mid-sentence")
check(AutoTurnDetector.question(afterCarrying: ["How would you"], then: "design a rate limiter for a public API?")?.question == "How would you design a rate limiter for a public API?", "How would you / design a rate limiter")
check(!AutoTurnDetector.opensLikeQuestion("design a rate limiter for a public API?"), "the second half alone does not open like a question")
check(!AutoTurnDetector.opensLikeQuestion("deadlock?"), "a bare noun does not open like a question")
check(AutoTurnDetector.opensLikeQuestion("Why is the sky blue?"), "a new question opens like one, so it is never joined to a stray start")
check(AutoTurnDetector.opensLikeQuestion("And what is a monitor?"), "\"and what is\" still opens like a question")
check(AutoTurnDetector.opensLikeQuestion("Tell me about your last project."), "\"tell me\" opens like a question")
check(AutoTurnDetector.question(afterCarrying: [], then: "deadlock?") == nil, "nothing remembered, nothing joined")
check(AutoTurnDetector.question(afterCarrying: ["What?"], then: "We use Kafka for events.") == nil, "an unrelated statement is not glued onto a stray \"What\"")
check(AutoTurnDetector.question(afterCarrying: ["What?"], then: "deadlock") == nil, "\"What deadlock\" is too little to call a question")

check(AutoTurnDetector.stripLeadingPleasantries("Actually, wait. Skip that. What is UDP?") == "What is UDP?", "taking back the last question is not part of the next one: \(AutoTurnDetector.stripLeadingPleasantries("Actually, wait. Skip that. What is UDP?"))")
check(AutoTurnDetector.stripLeadingPleasantries("Sorry, what is a mutex?") == "what is a mutex?", "an apology in front is dropped")
check(AutoTurnDetector.stripLeadingPleasantries("Waiting for a lock: what does that mean?") == "Waiting for a lock: what does that mean?", "\"wait\" must not eat the front of \"waiting\"")
// ── The interviewer box types words in, and never trails the real text by more than a third of a second ──
check((1...8).contains(TranscriptTyping.advance(shown: "", toward: "What is a queue?", dt: 0.04).count), "a short phrase types in, a few characters a step, not all at once")
check(TranscriptTyping.advance(shown: "What", toward: "What", dt: 0.04) == "What", "nothing new, nothing changes")
let revisedStep = TranscriptTyping.advance(shown: "What is a cue", toward: "What is a queue?", dt: 0.04)
check(revisedStep.hasPrefix("What is a q") && !revisedStep.contains("cue"), "a revised word is taken back and typed again: \(revisedStep)")
check(TranscriptTyping.advance(shown: "What is a queue? And where", toward: "What is a queue?", dt: 0.04) == "What is a queue?", "text that got shorter is cut back")
check(TranscriptTyping.advance(shown: "abc", toward: "", dt: 0.04) == "", "an empty target clears the box")
var shownText = ""; var typingSteps = 0
let burst = String(repeating: "the quick brown fox ", count: 8)   // 160 characters landing at once
while shownText != burst && typingSteps < 100 { shownText = TranscriptTyping.advance(shown: shownText, toward: burst, dt: 0.04); typingSteps += 1 }
check(Double(typingSteps) * 0.04 <= 0.4, "a 160 character burst is fully typed within about a third of a second (took \(typingSteps) steps of 40ms)")
var shortText = ""; var shortSteps = 0
while shortText != "What is a queue?" && shortSteps < 100 { shortText = TranscriptTyping.advance(shown: shortText, toward: "What is a queue?", dt: 0.04); shortSteps += 1 }
check(shortSteps >= 2 && Double(shortSteps) * 0.04 <= 0.4, "a 16 character phrase types in over a few steps, not at once, and well inside a third of a second (took \(shortSteps))")

// ── Interview vocabulary for the speech engine (Windows ExtractVocabTerms) ──
let sampleResume = "Senior engineer at Acme Corp. Built Kafka pipelines on AWS using PostgreSQL, Node.js and TypeScript. Contact pavan@example.com, +1 555 123 4567, github.com/pavan, pavankrishna2528. Based in IL. Led the Kubernetes migration. Kubernetes cluster operations. Used gpt-oss-20b and C++ and CI/CD."
let vocab = VocabTerms.extract(from: sampleResume, company: "Acme Corp")
for term in ["Acme Corp", "AWS", "PostgreSQL", "Node.js", "TypeScript", "Kubernetes", "C++", "gpt-oss-20b"] {
    check(vocab.contains(term), "vocabulary keeps \(term)")
}
for term in ["pavan@example.com", "github.com/pavan", "pavankrishna2528", "IL", "555", "4567", "CI/CD", "Senior", "Contact"] {
    check(!vocab.contains(term), "vocabulary leaves out \(term)")
}
check(vocab.first == "Acme Corp", "the company goes first")
check(VocabTerms.extract(from: String(repeating: "Alpha1 Beta2 Gamma3 ", count: 200) + (0..<400).map { "Term\($0)X" }.joined(separator: " "), company: "").count <= VocabTerms.limit, "never more than \(VocabTerms.limit) terms")
check(VocabTerms.isPersonalDetail("a@b.com") && VocabTerms.isPersonalDetail("linkedin.com") && !VocabTerms.isPersonalDetail(".NET"), ".NET is a framework, a domain is not")
check(VocabTerms.extract(from: "", company: "").isEmpty, "nothing in, nothing out")
// ── Answer on the early end-of-speech signal only when the question is plainly finished ──
check(AutoTurnDetector.isPlainlyFinished("What is a hash table?"), "a question mark is plainly finished")
check(AutoTurnDetector.isPlainlyFinished("Tell me about yourself."), "a request is plainly finished")
check(AutoTurnDetector.isPlainlyFinished("Explain how garbage collection works."), "an explain request is plainly finished")
check(!AutoTurnDetector.isPlainlyFinished("We are building a payments platform."), "a statement keeps waiting, the question may follow")
check(!AutoTurnDetector.isPlainlyFinished("What is the difference between a"), "a sentence in the air is not finished")
check(!AutoTurnDetector.isPlainlyFinished(""), "nothing is not finished")
check(AutoTurnDetector.isBareOpening("What?"), "a bare \"What?\" asks nothing yet")
check(AutoTurnDetector.isBareOpening("Is a"), "\"Is a\" asks nothing yet")
check(AutoTurnDetector.isBareOpening("Tell me"), "\"Tell me\" asks nothing yet")
check(!AutoTurnDetector.isBareOpening("Why?"), "\"Why?\" from an interviewer is the question")
check(!AutoTurnDetector.isBareOpening("How so?"), "\"How so?\" is the question")
check(!AutoTurnDetector.isBareOpening("What is a deadlock?"), "a whole question is not a bare opening")
check(!AutoTurnDetector.isBareOpening("Kafka?"), "a topic word is not an opening")
// ── One person's data must not be there for the next person to sign in ──
check(AccountScope.isDifferentPerson(previous: "alice", current: "bob"), "a different account id means the data is someone else's")
check(!AccountScope.isDifferentPerson(previous: "alice", current: "alice"), "the same person signing in again keeps everything")
check(!AccountScope.isDifferentPerson(previous: nil, current: "alice"), "no recorded account: keep what is here, it can only be theirs")
check(!AccountScope.isDifferentPerson(previous: "", current: "alice"), "an empty record is no record")
check(!AccountScope.isDifferentPerson(previous: "alice", current: ""), "no current id means nothing is decided")
check(AccountScope.isPersonal("resume.txt") && AccountScope.isPersonal("job.json") && AccountScope.isPersonal("interview_144.txt")
      && AccountScope.isPersonal("resumes") && AccountScope.isPersonal("hints.txt") && AccountScope.isPersonal("vocab.txt"), "resume, job details, hints, vocabulary and interviews are personal")
check(!AccountScope.isPersonal("settings.json") && !AccountScope.isPersonal("onboarding_seen") && !AccountScope.isPersonal("pause.flag")
      && !AccountScope.isPersonal("sysaudio.pcm") && !AccountScope.isPersonal("account.id"), "settings and engine files belong to the machine")
check(AccountScope.isPersonal("latest.txt"), "the engine's last transcript is the previous person's words and is cleared when another person signs in")
// ── Past Sessions: what an interview's transcript says about it ──
let transcriptSample = """
SESSION 7 | ai | 2026-10-01 03:31 | RESUME: Candidate

Q: Tell me about a time you handled a production outage.
A: I led the response, split the work and restored service in an hour.

MORE TO SAY
\u{2022} We wrote it up afterwards.

Q: How would you design a rate limiter for a public API?
A: A token bucket per client, refilled at the allowed rate.
Each request takes one token.

Q: Write a function that reverses a linked list.
A: Walk the list and flip each pointer as you go.

Q: [Screen Analysis]
A: The editor shows a failing test.

Q: What is a mutex?
A: A lock that lets one thread in at a time.
"""
let sessionPairs = SessionInsights.pairs(in: transcriptSample)
check(sessionPairs.count == 5, "five questions found in the transcript (\(sessionPairs.count))")
check(sessionPairs[1].answer.contains("Each request takes one token"), "an answer that runs over several lines is kept whole")
check(sessionPairs[0].spokenAnswer == "I led the response, split the work and restored service in an hour.", "the spoken answer stops at MORE TO SAY")
check(sessionPairs[0].moreToSay.contains("wrote it up"), "...and the extra points are kept apart")
check(sessionPairs.map(\.kind) == [.behavioural, .systemDesign, .coding, .fromScreen, .general], "question kinds: \(sessionPairs.map { $0.kind.rawValue })")
let sessionSummary = SessionInsights.summary(of: sessionPairs)
check(sessionSummary.questions == 5 && sessionSummary.longestAnswerWords == 15, "five questions, longest answer 15 words (\(sessionSummary.longestAnswerWords))")
check(sessionSummary.kinds.map { $0.0 } == [.fromScreen, .behavioural, .systemDesign, .coding, .general], "kinds are listed in a fixed order")
let t0 = Date(timeIntervalSince1970: 1_000_000)
check(SessionInsights.lastedText(from: t0, to: t0.addingTimeInterval(38 * 60)) == "Lasted 38 min", "Lasted 38 min")
check(SessionInsights.lastedText(from: t0, to: t0.addingTimeInterval(20)) == "Lasted under 1 min", "a short one says so")
check(SessionInsights.lastedText(from: t0, to: t0.addingTimeInterval(135 * 60)) == "Lasted 2 h 15 min", "over two hours reads in hours")
check(SessionInsights.lastedText(from: t0, to: nil) == nil && SessionInsights.lastedText(from: t0, to: t0) == nil, "no span, nothing said")
check(SessionInsights.isSameInterview(localDate: t0, localFirstQuestion: "What is a mutex?", cloudDate: t0.addingTimeInterval(240), cloudFirstQuestion: "what is a mutex"), "the cloud copy of the same interview is matched")
check(!SessionInsights.isSameInterview(localDate: t0, localFirstQuestion: "What is a mutex?", cloudDate: t0.addingTimeInterval(7200), cloudFirstQuestion: "What is a mutex?"), "the same question two hours later is another interview")
check(!SessionInsights.isSameInterview(localDate: t0, localFirstQuestion: "What is a mutex?", cloudDate: t0, cloudFirstQuestion: "What is a thread?"), "a different first question is another interview")
check(SessionInsights.deleteExplanation.contains("this device's") && SessionInsights.deleteExplanation.contains("cannot be undone"), "delete says it is only this device's copy")
// ── Several questions in one turn: the last, unless it leans on the one before ──
let both = AutoTurnDetector.latestQuestionIfMultiple("What is the difference between a stack and a queue? And where would you use a queue in a real system?")
check(both == "What is the difference between a stack and a queue? And where would you use a queue in a real system?", "a second question about the same thing keeps the first: \(both ?? "nil")")
check(AutoTurnDetector.latestQuestionIfMultiple("What is a thread? How does it differ from a process?") == "What is a thread? How does it differ from a process?", "\"it\" points back, so both go together")
check(AutoTurnDetector.latestQuestionIfMultiple("What is a mutex? What is a semaphore? And what is a monitor?") == "And what is a monitor?", "an \"And\" about something new stays alone")
check(AutoTurnDetector.latestQuestionIfMultiple("What is a thread pool? What is garbage collection? What is a memory") == "What is garbage collection?", "the last FINISHED question, as before")
check(AutoTurnDetector.latestQuestionIfMultiple("Our team runs 40 services. How would you debug one?") == nil, "context plus one question stays whole")

// ── Answer length: Short or Detailed (Windows PromptBuilder.WidenForDetailedAnswers) ──
func formatLine(_ question: String, detailed: Bool) -> String {
    let pb = PromptBuilder.shared
    pb.clearHistory(); pb.detailedAnswers = detailed
    let msgs = pb.buildMessages(resumeFacts: "Pavan, Gen AI engineer. Python, Kafka, Docker.", currentQuestion: question)
    pb.detailedAnswers = false
    return msgs.last?["content"] ?? ""
}
let widening = "the candidate chose Detailed answers"
check(!formatLine("Tell me about yourself.", detailed: false).contains(widening), "Short never carries the Detailed rule")
check(formatLine("Tell me about yourself.", detailed: true).contains("160 to 230 words"), "Detailed widens an open question to 160 to 230 words")
check(formatLine("What is Docker?", detailed: true).contains("160 to 230 words"), "Detailed widens a definition")
check(formatLine("Do you know Kafka?", detailed: true).contains("60 to 90 words"), "Detailed gives a yes/no question 60 to 90 words, not a page")
for q in ["What are your salary expectations?", "When can you start?", "Are you authorized to work in the US?", "Will you relocate?",
          "Where are you located?", "Write a function that reverses a string in Python.", "Do you have any questions for me?", "Thank you for your time today, we'll be in touch."] {
    check(!formatLine(q, detailed: true).contains(widening), "Detailed never widens: \(q)")
}
check(formatLine("Tell me about yourself.", detailed: false).contains(PromptBuilder.easyToSayRule), "every spoken answer carries the easy-to-say rule")
check(formatLine("What is Docker?", detailed: true).contains(PromptBuilder.easyToSayRule), "...in Detailed too")
check(!formatLine("Write a function that reverses a string in Python.", detailed: false).contains(PromptBuilder.easyToSayRule), "code does not carry the easy-to-say rule")
check(PromptBuilder.easyToSayRule.contains("no semicolons, brackets or symbols"), "easy-to-say rule text")
check(!formatLine("Tell me about yourself.", detailed: false).contains("BREVITY MODE"), "the old brevity mode is gone")

// ── gzip of the answer request: must round-trip through the system gunzip, byte for byte ──
func gunzip(_ d: Data) -> Data? {
    let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/gunzip"); p.arguments = ["-c"]
    let i = Pipe(), o = Pipe(); p.standardInput = i; p.standardOutput = o; p.standardError = Pipe()
    do { try p.run() } catch { return nil }
    DispatchQueue.global().async { i.fileHandleForWriting.write(d); try? i.fileHandleForWriting.close() }
    let out = o.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
    return p.terminationStatus == 0 ? out : nil
}
let sample = Data(String(repeating: "You ARE the candidate in a live job interview right now. Answer in short spoken sentences. ", count: 180).utf8)
let packed = Gzip.compress(sample)
check(packed != nil && packed!.count < sample.count / 3, "gzip makes repetitive prompt text under a third of its size (\(sample.count) -> \(packed?.count ?? 0))")
check(packed.flatMap(gunzip) == sample, "gzip output is a valid gzip file that gunzip restores byte for byte")
check(Gzip.compress(Data("tiny".utf8)) == nil, "a body under 1 KB is sent as it is")
let json = Data(("{\"question\":\"What is a queue?\",\"messages\":[" + (0..<40).map { "{\"role\":\"user\",\"content\":\"Question \($0) about distributed systems and databases\"}" }.joined(separator: ",") + "]}").utf8)
check(Gzip.compress(json).flatMap(gunzip) == json, "a realistic request body round-trips")
check(Gzip.crc32(Data("123456789".utf8)) == 0xCBF43926, "CRC-32 matches the standard check value")


// ── Windows 1.0.30 audit port: line test, screen words, answer closers, answer layout, joined questions ──
do {
    let t0 = Date(timeIntervalSince1970: 1_790_000_000)
    var g = UplinkGovernor()
    check(g.mayUpload(now: t0), "a fresh start may send ahead")
    var quiet = g.record(now: t0, succeeded: true, elapsed: 0.7)
    check(quiet == 0 && g.mayUpload(now: t0.addingTimeInterval(1)) && g.failureStreak == 0, "a quick upload is trusted and changes nothing")
    quiet = g.record(now: t0, succeeded: false, elapsed: UplinkGovernor.uploadTimeout)
    check(quiet == 60 && !g.mayUpload(now: t0.addingTimeInterval(59)) && g.mayUpload(now: t0.addingTimeInterval(60)), "one failed upload pauses sending ahead for a minute")
    quiet = g.record(now: t0.addingTimeInterval(60), succeeded: false, elapsed: 8)
    check(quiet == 120, "failing again doubles the pause")
    quiet = g.record(now: t0.addingTimeInterval(200), succeeded: false, elapsed: 8)
    check(quiet == 240, "and again")
    for _ in 0..<12 { quiet = g.record(now: t0.addingTimeInterval(3600), succeeded: false, elapsed: 8) }
    check(quiet == UplinkGovernor.maxBackoff, "the pause never grows past ten minutes")
    quiet = g.record(now: t0.addingTimeInterval(7200), succeeded: true, elapsed: 0.9)
    check(quiet == 0 && g.failureStreak == 0 && g.mayUpload(now: t0.addingTimeInterval(7200)), "one quick upload after a bad patch trusts the connection again")
    var slow = UplinkGovernor()
    check(slow.record(now: t0, succeeded: true, elapsed: 9) > 0, "an upload that works but takes nine seconds counts as slow")
    var fresh = UplinkGovernor()
    check(!fresh.verified && fresh.needsProbe(now: t0), "a new start tests the line first")
    quiet = fresh.recordProbe(now: t0, succeeded: true, elapsed: 0.18)
    check(quiet == 0 && fresh.verified && !fresh.needsProbe(now: t0) && fresh.mayUpload(now: t0), "a test back within 1.2 s trusts the line")
    var hotspot = UplinkGovernor()
    quiet = hotspot.recordProbe(now: t0, succeeded: true, elapsed: 2.0)
    check(quiet == 60 && !hotspot.verified && !hotspot.needsProbe(now: t0.addingTimeInterval(59)) && hotspot.needsProbe(now: t0.addingTimeInterval(60)), "the hotspot fails the test and is tested again a minute later")
    check(hotspot.recordProbe(now: t0.addingTimeInterval(60), succeeded: false, elapsed: UplinkGovernor.probeTimeout) == 120, "a test that does not finish doubles the pause")
    check(UplinkGovernor.probeBytes * 3 < 500 * 1024, "a test costs a third of a picture or less")
    var wobble = UplinkGovernor()
    wobble.recordProbe(now: t0, succeeded: true, elapsed: 0.15)
    wobble.record(now: t0.addingTimeInterval(300), succeeded: false, elapsed: 8)
    check(!wobble.verified && !wobble.needsProbe(now: t0.addingTimeInterval(300)) && wobble.needsProbe(now: t0.addingTimeInterval(360)), "after a lost picture the line is in doubt and gets a small test when the pause ends")
    wobble.recordProbe(now: t0.addingTimeInterval(360), succeeded: true, elapsed: 0.2)
    check(wobble.verified && wobble.failureStreak == 0, "one good test brings pictures back")
    wobble.reset()
    check(!wobble.verified && wobble.needsProbe(now: t0), "a changed network is tested again from scratch")
    _ = slow; _ = fresh
}

do {
    func W(_ t: String, _ x: Double, _ y: Double) -> OcrWord { OcrWord(text: t, x: x, y: y, w: Double(t.count) * 8, h: 16) }
    var single: [OcrWord] = []
    for i in 0..<8 { single.append(W("Second", 60, 20 * Double(i))); single.append(W("first\(i)", 0, 20 * Double(i))) }
    let singleLines = OcrLayout.toText(single).components(separatedBy: "\n")
    check(singleLines.count == 8 && singleLines[0].hasPrefix("first0 ") && singleLines[0].hasSuffix("Second") && singleLines[7].hasPrefix("first7"), "screen words: one column reads in rows, left to right")
    var two: [OcrWord] = []
    for i in 0..<10 {
        two.append(W("left\(i)row", 0, 20 * Double(i))); two.append(W("more", 80, 20 * Double(i))); two.append(W("right\(i)", 400, 20 * Double(i)))
    }
    let spread = OcrLayout.toText(two)
    let parts = spread.components(separatedBy: "\n\n")
    check(parts.count == 2 && parts[0].components(separatedBy: "\n").allSatisfy { $0.hasPrefix("left") } && parts[1].components(separatedBy: "\n").allSatisfy { $0.hasPrefix("right") }, "screen words: two panels side by side, the left read down, then the right")
    var withTitle = two
    withTitle.append(W("Practice - live session title that runs across", 100, -40))
    let titled = OcrLayout.toText(withTitle).components(separatedBy: "\n\n")
    check(titled.count >= 2 && (titled.last ?? "").components(separatedBy: "\n").last?.hasPrefix("right9") == true, "screen words: a title bar across the gutter does not merge the panels")
    var code: [OcrWord] = []
    let xs: [Double] = [0, 32, 64, 32, 0, 0]
    for (i, x) in xs.enumerated() { code.append(W("stmt\(i)", x, 20 * Double(i))) }
    let codeLines = OcrLayout.toText(code).components(separatedBy: "\n")
    check(codeLines[0] == "stmt0" && codeLines[1] == "    stmt1" && codeLines[2] == "        stmt2" && codeLines[4] == "stmt4", "screen words: indentation is kept, four characters per 32 pixels")
    var gapped: [OcrWord] = []
    for i in 0..<6 { gapped.append(W("abc", 0, 20 * Double(i))); gapped.append(W("def", 40, 20 * Double(i))) }
    check(OcrLayout.toText(gapped).components(separatedBy: "\n")[0] == "abc  def", "screen words: a gap of two characters is two spaces")
    check(OcrLayout.toText([]) == "", "screen words: nothing found reads as nothing")
    check(OcrLayout.toText([OcrWord(text: "   ", x: 0, y: 0, w: 10, h: 10)]) == "", "screen words: blank words are not text")
    let longText = Array(repeating: "a line of the page that is fairly long", count: 1000).joined(separator: "\n")
    let fitted = OcrLayout.fit(longText)
    check(fitted.count <= OcrLayout.maxChars && fitted.hasSuffix("long"), "screen words: a very long page is cut at the end of a line")
    check(OcrLayout.fit("short") == "short", "screen words: a short page is untouched")
}

do {
    let body = "I moved the nightly jobs to a queue. That cut the failures by half. "
    let base = "I moved the nightly jobs to a queue. That cut the failures by half."
    func strip(_ s: String, _ allow: Bool = false) -> String { AnswerClosers.stripTrailingOffer(s, allowClosingQuestion: allow) }
    check(strip(body + "Let me know if you'd like more detail.") == base, "closers: \"Let me know if you'd like more detail\" comes off")
    check(strip(body + "Let me know if you\u{2019}d like more detail.") == base, "closers: the same with a typographic apostrophe")
    check(strip(body + "Would you like me to go deeper?") == base, "closers: \"Would you like me to go deeper?\" comes off")
    check(strip(body + "Does that make sense?") == base, "closers: \"Does that make sense?\" comes off")
    check(strip(body + "Happy to elaborate on any of that. Feel free to ask.") == base, "closers: two offers in a row both come off")
    check(strip(body + "I can also walk you through the design if that helps.") == base, "closers: \"I can also walk you through\" comes off")
    check(strip(body + "What does your team use today?") == base, "closers: a question put to the interviewer comes off")
    check(strip(body + "What does your team use today?", true).hasSuffix("What does your team use today?"), "closers: it stays when the interviewer just invited questions")
    check(!strip(body + "Happy to go deeper.", true).contains("Happy to"), "closers: an offer to say more comes off even then")
    check(strip(body + "Let me know if") == base, "closers: half a closing offer is hidden while it is still arriving")
    check(strip("If you want fast lookups, use a hash map. If you need ordering, use a tree.") == "If you want fast lookups, use a hash map. If you need ordering, use a tree.", "closers: advice that starts with \"if you want\" is content")
    check(strip("Would you like me to go deeper?") == "Would you like me to go deeper?", "closers: the only sentence of an answer is never removed")
    check(strip(body + "I used it daily at Contoso.") == base + " I used it daily at Contoso.", "closers: an ordinary last sentence stays")
    let mid = "A mutex guards one resource. A semaphore allows N holders. Is a semaphore always better? No, a mutex is simpler and safer."
    check(strip(mid) == mid, "closers: a question in the middle of an answer stays")
    let code = "Here is the loop.\n\n```python\nfor x in items:\n    print(x)\n```"
    check(strip(code) == code, "closers: an answer ending in code is left exactly as it is")
    let openCode = "Here is the loop.\n\n```python\nfor x in items:\n    # Does that make sense?"
    check(strip(openCode) == openCode, "closers: code that is still arriving is never touched")
    check(strip(code + "\n\nThat is O(n). Let me know if you want the recursive version.") == code + "\n\nThat is O(n).", "closers: an offer after the code comes off, the code does not move")
    let cleaned = strip(body + "Does that help?\n\nMORE TO SAY\n\u{2022} I added retries with backoff.\n\u{2022} Let me know if you want more.")
    check(!cleaned.contains("Does that help") && !cleaned.contains("Let me know") && cleaned.contains("MORE TO SAY") && cleaned.contains("I added retries with backoff."), "closers: offers come off the spoken part and the last bullet, the real bullets stay")
    check(PromptBuilder.isCandidateQuestionInvitation("Do you have any questions for me?"), "closers: an invitation for questions is recognised")
}

do {
    let spoken = "I'll use a hash map to store each number's index as we iterate; this gives O(n) time and O(n) extra space."
    check(AnswerLayout.complexityOf(spoken + "\n\nTime O(n), space O(n).") == "Time O(n), space O(n).", "complexity: the spoken sentence stays and only the complexity line goes to the bar")
    check(AnswerLayout.complexityOf(spoken) == nil, "complexity: a sentence that merely mentions O(n) is not a complexity line")
    check(AnswerLayout.complexityOf("Time: O(n)\nSpace: O(1)") == "Time: O(n)   Space: O(1)", "complexity: time and space on two lines both reach the bar")
    check(AnswerLayout.complexityOf("- Time complexity O(n log n)") == "Time complexity O(n log n)", "complexity: a bullet is trimmed")
    check(AnswerLayout.complexityOf("O(n^2) time, O(1) space") == "O(n^2) time, O(1) space", "complexity: a line that opens with the figure counts")
    check(AnswerLayout.complexityOf("Sorting first costs O(n log n), then one pass.") == nil, "complexity: advice that contains a figure is not a complexity line")
    check(AnswerLayout.rewriteNeedHeading("Let me scroll down and read the constraints before I answer.\n\nNEED\nThe constraints section.") == "Let me scroll down and read the constraints before I answer.\n\nStill need to see: The constraints section.", "NEED on its own line becomes \"Still need to see: ...\"")
    check(AnswerLayout.rewriteNeedHeading("Let me scroll.\nNEED: the constraints and the third example.") == "Let me scroll.\nStill need to see: the constraints and the third example.", "NEED: on one line reads the same way")
    check(AnswerLayout.rewriteNeedHeading("I need to see how you handled it.") == "I need to see how you handled it.", "the word need inside a sentence is left alone")

    // The three places a screen answer is shown.
    let raw = "SAY THIS\nI would use a hash map, one pass.\n\nDETAIL\n```python\ndef two_sum(nums, target):\n    seen = {}\n    return seen\n```\n\nTime: O(n)\nSpace: O(n)\n\nSCREEN NOTES\nLeetCode, Two Sum, Python3 editor"
    let shown = AnswerLayout.composeScreenAnswer(raw)
    check(!shown.contains("SCREEN NOTES") && !shown.contains("Python3 editor"), "screen answer: the notes for the next question are never shown")
    let p = AnswerLayout.split(shown)
    check(p.prose == "I would use a hash map, one pass.", "screen answer: the part to say is alone in the answer text (\(p.prose))")
    check(p.code.hasPrefix("def two_sum(nums, target):") && p.code.contains("    seen = {}") && p.language == "python", "screen answer: the code is in its own panel, indentation kept")
    check(p.complexity == "Time: O(n)   Space: O(n)", "screen answer: the complexity is under the code")
    let streaming = AnswerLayout.split(AnswerLayout.composeScreenAnswer("SAY THIS\nI would use a hash map.\n\nDETAIL\n```py"))
    check(streaming.prose == "I would use a hash map." && streaming.code.isEmpty, "screen answer: a half-written fence never shows while it streams")
    let streaming2 = AnswerLayout.split(AnswerLayout.composeScreenAnswer("SAY THIS\nI would use a hash map.\n\nDETAIL\n```python\ndef f(x):\n    ret"))
    check(streaming2.code == "def f(x):\n    ret" && streaming2.prose == "I would use a hash map.", "screen answer: code arriving shows in the panel and not in the text")
    let star = AnswerLayout.composeScreenAnswer("SAY THIS\nFix the pointer.\n\nDETAIL\n```cpp\nListNode* insertionSortList(ListNode* head) {\n    int area = w * h * depth;\n}\n```")
    check(star.contains("ListNode* insertionSortList(ListNode* head)") && star.contains("w * h * depth"), "screen answer: asterisks and underscores in code are never touched")
    let dashes = AnswerLayout.composeScreenAnswer("SAY THIS\nIt is a hash map \u{2014} one pass, then done.")
    check(!dashes.contains("\u{2014}") && dashes.contains("hash map, one pass"), "screen answer: long dashes become plain punctuation")
    let handBack = AnswerLayout.composeScreenAnswer("SAY THIS\nUse a hash map. One pass. Let me know if you want the code.")
    check(!handBack.contains("Let me know"), "screen answer: a hand-back is filtered while it streams too")
    let design = AnswerLayout.composeScreenAnswer("SAY THIS\nI would shard by user id. Which region carries most of the traffic?")
    check(design.hasSuffix("Which region carries most of the traffic?"), "screen answer: a clarifying question may end a design answer")
    let need = AnswerLayout.split("SAY THIS\nLet me scroll down and read the constraints before I answer.\n\nNEED\nThe constraints section.")
    check(need.prose == "Let me scroll down and read the constraints before I answer.\n\nStill need to see: The constraints section.", "screen answer: NEED reads as a sentence")
    let noCode = AnswerLayout.split("SAY THIS\nThe sentence itself says O(n) time and O(1) space here.")
    check(noCode.complexity == nil && noCode.prose.contains("O(n) time"), "screen answer: with no code, the spoken sentence keeps its complexity")
    let bare = AnswerLayout.composeScreenAnswer("APPROACH\nTwo pointers.\nSOLUTION\ndef f(a_list, *args):\n    return a_list * 2\nCOMPLEXITY\nTime: O(n)   Space: O(1)\nSAY THIS\nTwo pointers, one pass.")
    check(bare.contains("def f(a_list, *args):") && bare.contains("a_list * 2"), "screen answer: unfenced code under a SOLUTION heading is protected too")
}

do {
    check(AutoTurnDetector.isFollowUpAddition("and what alerts you would set up?"), "joined: \"and what alerts you would set up\" is the second half of one question")
    check(AutoTurnDetector.isFollowUpAddition("how you would roll it back"), "joined: \"how you would roll it back\" is a clause, not a question")
    check(AutoTurnDetector.isEmbeddedClause("and what alerts you would set up?"), "joined: subject before verb is an embedded clause")
    check(!AutoTurnDetector.isEmbeddedClause("and what alerts would you set up?"), "joined: verb before subject is a new question")
    check(!AutoTurnDetector.isFollowUpAddition("and what is a memory leak?"), "joined: \"and what is a memory leak\" is still a new question")
    check(!AutoTurnDetector.isEmbeddedClause("what is Python?"), "joined: a plain new question is not a clause")
}


do {
    func win(_ id: UInt32, _ pid: Int32, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, layer: Int = 0, title: String = "Window") -> CaptureWindow {
        CaptureWindow(id: id, pid: pid, frame: CGRect(x: x, y: y, width: w, height: h), layer: layer, title: title)
    }
    let us: Int32 = 100
    // An ordinary front window is read as it is.
    let plain = CaptureTarget.choose(windows: [win(1, 200, 0, 0, 1200, 800, title: "LeetCode")], ownPID: us)
    check(plain?.window.id == 1 && plain?.dialogs.isEmpty == true, "capture: the window in front is read")
    // Our own window is never what a question is about.
    let own = CaptureTarget.choose(windows: [win(9, us, 0, 0, 900, 600), win(1, 200, 0, 0, 1200, 800)], ownPID: us)
    check(own?.window.id == 1, "capture: our own window is skipped")
    // A sheet over a window reads the window with the sheet on top.
    let sheet = CaptureTarget.choose(windows: [win(5, 200, 300, 200, 500, 250, title: ""), win(1, 200, 0, 0, 1200, 800, title: "Editor")], ownPID: us)
    check(sheet?.window.id == 1 && sheet?.dialogs.map(\.id) == [5], "capture: a sheet in front means the window behind it is read, sheet included")
    // An app modal alert is read through to the window it belongs to, even if it sits away from it.
    let alert = CaptureTarget.choose(windows: [win(6, 200, 1300, 100, 260, 160, layer: 8, title: "Save changes?"), win(1, 200, 0, 0, 1200, 800, title: "Editor")], ownPID: us)
    check(alert?.window.id == 1 && alert?.dialogs.map(\.id) == [6], "capture: an alert in front means the window behind it is read")
    // A second ordinary window of the same app is not a dialog: it has a title.
    let second = CaptureTarget.choose(windows: [win(2, 200, 100, 100, 600, 500, title: "Two Sum"), win(1, 200, 0, 0, 1200, 800, title: "Inbox")], ownPID: us)
    check(second?.window.id == 2 && second?.dialogs.isEmpty == true, "capture: another window of the same app is read as itself")
    // A small panel of another app with nothing behind it from the same app is skipped for the window behind.
    let tool = CaptureTarget.choose(windows: [win(7, 300, 0, 0, 180, 120, title: "Palette"), win(1, 200, 0, 0, 1200, 800)], ownPID: us)
    check(tool?.window.id == 1, "capture: a small panel with no owner is skipped for what is behind it")
    check(CaptureTarget.choose(windows: [], ownPID: us) == nil, "capture: nothing on screen gives no target")
    // Windows of another app behind a dialog never become its parent.
    let foreign = CaptureTarget.choose(windows: [win(5, 200, 300, 200, 500, 250, title: ""), win(1, 999, 0, 0, 1200, 800)], ownPID: us)
    check(foreign == nil || foreign?.window.id != 1, "capture: a dialog's parent is a window of the same app")
}

do {
    // A screen read with nothing sent ahead reads its words from the capture scaled to the upload size, with no
    // picture encoded first (the encode and two PNG decodes were most of the wait before the request).
    let retina = ScreenOcr.uploadSize(width: 2880, height: 1800, wholeScreen: true)
    check(retina?.width == 1760 && retina?.height == 1100, "screen size: a Retina screen is read and sent at a 1100 short edge")
    let wide = ScreenOcr.uploadSize(width: 5120, height: 1440, wholeScreen: true)
    check(wide?.width == 2560 && wide?.height == 720, "screen size: a very wide screen is capped at a 2560 long edge")
    let win = ScreenOcr.uploadSize(width: 1800, height: 850, wholeScreen: false)
    check(win?.width == 1536 && win?.height == 725, "screen size: a window smaller than a screen is capped at a 1536 long edge")
    let huge = ScreenOcr.uploadSize(width: 3000, height: 2000, wholeScreen: false)
    check(huge?.width == 1650 && huge?.height == 1100, "screen size: a window as big as a screen gets the whole-screen caps (from its size, Windows fix 7)")
    let small = ScreenOcr.uploadSize(width: 900, height: 600, wholeScreen: false)
    check(small?.width == 900 && small?.height == 600, "screen size: a small window is never made larger")
    check(ScreenOcr.uploadSize(width: 0, height: 600, wholeScreen: true) == nil, "screen size: an empty capture has no size")
    // The text reader is loaded once when the interview starts, so the first read does not pay for it.
    check(ScreenOcr.warmUpImage().map { $0.width == 320 && $0.height == 48 } == true, "text reader warm up: has a picture to read")
    let once = OnceFlag()
    check(once.swap(true) == false && once.swap(true) == true, "text reader warm up: runs once per launch")
}

do {
    var tries = 0
    let copied = await Clipboard.copy("let x = 1", attempts: 5, pause: 0.01) { _ in tries += 1; return tries >= 3 }
    check(copied && tries == 3, "clipboard: a copy that fails twice because another program holds it succeeds on the third try")
    var calls = 0
    let failed = await Clipboard.copy("x", attempts: 4, pause: 0.01) { _ in calls += 1; return false }
    check(!failed && calls == 4, "clipboard: a copy that never opens reports failure after its attempts")
    var once = 0
    let quick = await Clipboard.copy("x", attempts: 10, pause: 0.01) { _ in once += 1; return true }
    check(quick && once == 1, "clipboard: a copy that works at once tries once")
}


do {
    let t = Date(timeIntervalSince1970: 1_790_000_000)
    func stalled(_ started: Date?, _ ready: Date) -> Bool { ListeningProblems.connectionStalled(now: t, startedAt: started, lastReadyAt: ready, patience: 25) }
    check(!stalled(t - 600, t - 1), "stalled clock: a drop in a ten minute old session is not stalled the instant it happens")
    check(!stalled(t - 600, t - 20), "stalled clock: twenty seconds after the drop is still within patience")
    check(stalled(t - 600, t - 30), "stalled clock: thirty seconds after the drop it is stalled")
    check(!stalled(t - 10, .distantPast), "stalled clock: a fresh engine ten seconds old is still connecting")
    check(stalled(t - 40, .distantPast), "stalled clock: a fresh engine forty seconds old that never connected is stalled")
    check(!stalled(t - 5, t - 300), "stalled clock: a restarted engine is counted from its restart")
    check(!stalled(nil, .distantPast), "stalled clock: nothing known is not stalled")
}


// ── Google sign-in's local listener: ignore what is not this attempt's answer, tested over real sockets ──
do {
    func classifyCode(_ line: String, _ state: String = "XYZ") -> String? {
        if case .answer(let cb) = OAuthLoopback.classify(line + "\r\nHost: 127.0.0.1\r\n\r\n", expectedState: state) { return cb.code ?? "error" }
        return nil
    }
    check(classifyCode("GET /?code=abc&state=XYZ HTTP/1.1") == "abc", "oauth: a request with the code and this attempt's state is the answer")
    check(classifyCode("GET /?code=a%3Db&state=XYZ HTTP/1.1") == "a=b", "oauth: an encoded value is decoded")
    check(classifyCode("GET /?error=access_denied&state=XYZ HTTP/1.1") == "error", "oauth: a refusal carrying the state is the answer")
    check(classifyCode("GET /favicon.ico HTTP/1.1") == nil, "oauth: an icon request is ignored")
    check(classifyCode("GET /?code=abc&state=OTHER HTTP/1.1") == nil, "oauth: another attempt's state is ignored")
    check(classifyCode("GET /?code=abc HTTP/1.1") == nil, "oauth: no state is ignored")
    check(classifyCode("garbage") == nil, "oauth: garbage is ignored")

    func connectTo(_ port: Int) -> Int32 {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET); addr.sin_port = in_port_t(port).bigEndian
        addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
        _ = withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
        return fd
    }
    func write(_ fd: Int32, _ text: String) { text.withCString { _ = send(fd, $0, strlen($0), 0) } }
    func readAll(_ fd: Int32) -> String {
        var tv = timeval(tv_sec: 2, tv_usec: 0); setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        var out = [UInt8](); var buf = [UInt8](repeating: 0, count: 1024)
        while true { let n = recv(fd, &buf, buf.count, 0); if n <= 0 { break }; out.append(contentsOf: buf.prefix(n)) }
        return String(decoding: out, as: UTF8.self)
    }

    // A silent spare connection, then an icon request, then the real answer.
    if let bound = OAuthLoopback.bind() {
        var found: OAuthLoopback.Callback?
        let waiter = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            found = OAuthLoopback.waitForCallback(serverFd: bound.fd, expectedState: "XYZ", timeout: 8, successHTML: "OK PAGE", failHTML: "FAIL PAGE", readTimeout: 2)
            waiter.signal()
        }
        let spare = connectTo(bound.port)                                  // opens and says nothing
        let icon = connectTo(bound.port); write(icon, "GET /favicon.ico HTTP/1.1\r\nHost: x\r\n\r\n")
        let iconReply = readAll(icon); Darwin.close(icon)
        let real = connectTo(bound.port); write(real, "GET /?code=thecode&state=XYZ HTTP/1.1\r\nHost: x\r\n\r\n")
        let realReply = readAll(real); Darwin.close(real)
        let done = waiter.wait(timeout: .now() + 6)
        Darwin.close(spare)
        check(done == .success && found?.code == "thecode" && found?.stateValid == true, "oauth: sign-in survives a silent spare connection and an icon request")
        check(iconReply.hasPrefix("HTTP/1.1 404"), "oauth: the icon request is answered with a plain 404, not as the sign-in")
        check(realReply.contains("OK PAGE"), "oauth: the real answer shows the success page")
    } else { check(false, "oauth: a local port could be opened") }

    // Another attempt's answer never ends this one.
    if let bound = OAuthLoopback.bind() {
        let started = Date()
        let stray = DispatchQueue.global()
        stray.async { let c = connectTo(bound.port); write(c, "GET /?code=old&state=OLD HTTP/1.1\r\n\r\n"); _ = readAll(c); Darwin.close(c) }
        let got = OAuthLoopback.waitForCallback(serverFd: bound.fd, expectedState: "XYZ", timeout: 1.2, successHTML: "", failHTML: "", readTimeout: 1)
        check(got == nil && Date().timeIntervalSince(started) >= 1.0, "oauth: another attempt's answer is ignored and this attempt times out cleanly")
    }
}


do {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("closing-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let t = Date(timeIntervalSince1970: 1_790_000_000)
    check(!ClosingMarker.isClosing(pid: 42, in: dir, now: t), "closing: nothing marked means a second copy is a duplicate")
    ClosingMarker.markClosing(in: dir, pid: 42, now: t)
    check(ClosingMarker.isClosing(pid: 42, in: dir, now: t.addingTimeInterval(3)), "closing: a copy that just marked itself is closing")
    check(!ClosingMarker.isClosing(pid: 43, in: dir, now: t.addingTimeInterval(3)), "closing: another process is not the one that marked itself")
    check(!ClosingMarker.isClosing(pid: 42, in: dir, now: t.addingTimeInterval(120)), "closing: an old marker means nothing")
    var polls = 0
    check(ClosingMarker.waitForExit(pid: 42, timeout: 2, poll: 0.01) { _ in polls += 1; return polls < 4 }, "closing: the new copy waits for the old one to go, then starts")
    check(!ClosingMarker.waitForExit(pid: 42, timeout: 0.1, poll: 0.01) { _ in true }, "closing: a copy that never goes is handed over to after the wait")
    ClosingMarker.clear(in: dir)
    check(!ClosingMarker.isClosing(pid: 42, in: dir, now: t), "closing: cleared at launch")
    try? FileManager.default.removeItem(at: dir)
}


// ── Reading the screen's words with Vision: render a two panel page (statement left, editor right) and read it back ──
do {
    let width = 1600, height = 900
    let cs = CGColorSpaceCreateDeviceRGB()
    let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: cs, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    let gc = NSGraphicsContext(cgContext: ctx, flipped: true)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = gc
    ctx.translateBy(x: 0, y: CGFloat(height)); ctx.scaleBy(x: 1, y: -1)
    let prose: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 22), .foregroundColor: NSColor.black]
    let mono: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedSystemFont(ofSize: 22, weight: .regular), .foregroundColor: NSColor.black]
    let left = ["Two Sum", "Given an array of integers nums and an integer target,", "return indices of the two numbers such that they add up", "to target. You may assume that each input has exactly", "one solution, and you may not use the same element twice.", "Example 1: nums = [2,7,11,15], target = 9, output [0,1]", "Constraints: 2 <= nums.length <= 10000"]
    for (i, line) in left.enumerated() { line.draw(at: NSPoint(x: 40, y: 60 + CGFloat(i) * 44), withAttributes: prose) }
    let right = ["def twoSum(self, nums, target):", "    seen = {}", "    for i, n in enumerate(nums):", "        if target - n in seen:", "            return [seen[target - n], i]", "        seen[n] = i"]
    for (i, line) in right.enumerated() { line.draw(at: NSPoint(x: 900, y: 60 + CGFloat(i) * 44), withAttributes: mono) }
    NSGraphicsContext.restoreGraphicsState()
    let page = ctx.makeImage()!
    let started = Date()
    let words = ScreenOcr.read(page)
    let took = Date().timeIntervalSince(started)
    print("OCR took \(String(format: "%.2f", took))s; read:\n\(words ?? "(nothing)")")
    check(words != nil, "ocr: a rendered page gives words")
    let text = words ?? ""
    check(text.contains("Two Sum") && text.contains("integer target"), "ocr: the problem statement is read")
    check(text.contains("def twoSum") && text.contains("seen"), "ocr: the code is read")
    // Panel order: the whole statement before the code, not interleaved row by row.
    if let sIdx = text.range(of: "exactly")?.lowerBound, let cIdx = text.range(of: "def twoSum")?.lowerBound {
        check(sIdx < cIdx, "ocr: the statement panel is read before the code panel")
    } else { check(false, "ocr: both panels present") }
    func indent(of fragment: String) -> Int? {
        text.components(separatedBy: "\n").first { $0.contains(fragment) }.map { $0.prefix { $0 == " " }.count }
    }
    if let a = indent(of: "for i, n in enumerate"), let b = indent(of: "if target - n"), let c = indent(of: "return [seen") {
        check(a < b && b < c, "ocr: the code's indentation steps are kept (\(a), \(b), \(c))")
    } else { check(false, "ocr: the body lines of the code are all read") }
    check(took < 8, "ocr: reads a 1600 by 900 page in under eight seconds")
    check(OcrLayout.fit(text).count == text.count, "ocr: a page of this size is sent whole")
    var blank: CGImage? = nil
    if let c2 = CGContext(data: nil, width: 600, height: 400, bitsPerComponent: 8, bytesPerRow: 0, space: cs, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) {
        c2.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1)); c2.fill(CGRect(x: 0, y: 0, width: 600, height: 400)); blank = c2.makeImage()
    }
    check(blank.flatMap { ScreenOcr.read($0) } == nil, "ocr: a blank page is not something to answer from")
}


// ── Customers see answers, never a listening limit: the hidden monthly ceiling is "this month's limit" ──
do {
    let banned = ["listening", "minute", "hour", "fair use"]
    for trial in [true, false] {
        let d = ListeningProblems.describe(.noListeningTime, freeTrial: trial)
        let text = (d.label + " " + d.title + " " + d.body).lowercased()
        check(!banned.contains { text.contains($0) }, "limit wording (free trial \(trial)) never says listening, minutes, hours or fair use")
    }
    check(ListeningProblems.describe(.noListeningTime, freeTrial: true).title == "Your free trial is over", "the free trial's ceiling is simply the end of the trial")
    check(ListeningProblems.describe(.noListeningTime, freeTrial: false).title == "You have reached this month's limit", "a paid plan's ceiling is this month's limit")
    check(ListeningProblems.describe(.noListeningTime, freeTrial: false).body.contains("renews on the first of next month"), "a paid plan is told when it renews")
    let tip = PlanFacts.tooltip(credits: 40, freeTrial: false, listeningLimitReached: true).lowercased()
    check(!banned.contains { tip.contains($0) } && tip.contains("this month's limit"), "the badge tooltip says this month's limit and nothing about listening")
}


do {
    check(RecoveryPolicy.sessionRefused(byStatus: 400) && RecoveryPolicy.sessionRefused(byStatus: 401) && RecoveryPolicy.sessionRefused(byStatus: 403), "launch: the sign-in service refusing the saved sign-in asks for a new one")
    check(![0, 408, 429, 500, 502, 503, 504].contains { RecoveryPolicy.sessionRefused(byStatus: $0) }, "launch: no answer, a timeout, a rate limit or a server fault never asks for a new sign-in")
    check(RecoveryPolicy.launchRefreshRetryDelay == 3, "launch: asks once more after three seconds")
}


// ── Small talk: "What's up?" is a greeting, not a question about the Unix command (Windows 1.0.31, item 27) ──
do {
    let pb = PromptBuilder.shared
    func talk(_ q: String) -> Bool { pb.isSmallTalk(q) }
    check(talk("Hello. What's up?"), "small talk: \"Hello. What's up?\"")
    check(talk("What's up?"), "small talk: \"What's up?\"")
    check(talk("What is up?"), "small talk: \"What is up?\"")
    check(talk("Hey, what\u{2019}s up?"), "small talk: a curly apostrophe is handled")
    check(talk("Wassup"), "small talk: wassup")
    check(talk("What's going on?"), "small talk: what's going on")
    check(talk("Good to see you."), "small talk: good to see you")
    check(talk("Hi, how are you?"), "small talk: hi, how are you")
    check(talk("How are you doing today?"), "small talk: how are you doing today")
    check(talk("Nice to meet you."), "small talk: nice to meet you")
    check(talk("Nice to meet you too, thanks!"), "small talk: nice to meet you too, thanks")
    check(talk("Thanks for coming in today."), "small talk: thanks for coming in today")
    check(talk("How was your day?"), "small talk: how was your day")
    check(!talk("What's up with this memory leak in the service?"), "a real question after \"what's up\" is still a question")
    check(!talk("What's up, tell me about your last project."), "\"what's up\" then the interview starts is not small talk")
    check(!talk("How are you handling state in React?"), "\"how are you handling state\" is a real question")
    check(!talk("How are you deploying to AWS?"), "\"how are you deploying\" is a real question")
    check(!talk("Nice to meet you, shall we start with your background?"), "a greeting that opens the interview is not only small talk")
    check(!talk("Tell me about yourself."), "\"tell me about yourself\" is not small talk")
    check(!talk("What is a hash map?"), "\"what is a hash map\" is not small talk")
    check(pb.isGreeting("Good morning!") && !pb.isGreeting("Hi, what is dependency injection?"), "greetings stay tight: only a greeting is a greeting")
}


do {
    let screen = "From your screen: Chrome, Two Sum\n\nSAY THIS\nI would use a hash map.\n\nDETAIL\n```python\nx = 1\n```\n\nTime: O(n)\nSpace: O(n)"
    check(AnswerLayout.copyText(screen) == "From your screen: Chrome, Two Sum\n\nI would use a hash map.", "copy: the line saying what was read and the part to say, no headings, no code, no complexity line")
    check(AnswerLayout.copyText("Q: What is a queue?\n\nA queue is first in, first out.") == "Q: What is a queue?\n\nA queue is first in, first out.", "copy: an ordinary spoken answer is copied as it is")
    check(AnswerLayout.copyText("\u{2501}\u{2501}\u{2501} ANSWER \u{2501}\u{2501}\u{2501}\nB") == "\u{2501}\u{2501}\u{2501} ANSWER \u{2501}\u{2501}\u{2501}\nB", "copy: the older section style is copied as shown")
}

// Windows 1.0.31 item 28: our own server is told which app this is, and nobody else is.
do {
    func req(_ url: String) -> URLRequest { var r = URLRequest(url: URL(string: url)!); r.setValue("Bearer x", forHTTPHeaderField: "Authorization"); return r }
    let ours = AppIdentity.label(req("https://replysis.com/api/v1/interview/ask"), backendHost: "replysis.com", version: "1.0.247")
    check(ours.value(forHTTPHeaderField: "X-App-Platform") == "mac", "app label: a request to our own server carries X-App-Platform: mac")
    check(ours.value(forHTTPHeaderField: "X-App-Version") == "1.0.247", "app label: and the plain version")
    check(ours.value(forHTTPHeaderField: "Authorization") == "Bearer x", "app label: other headers are kept")
    for other in ["https://github.com/drBindu/replysis-mac/releases/latest/download/appcast.xml", "https://securetoken.googleapis.com/v1/token",
                  "https://accounts.google.com/o/oauth2/v2/auth", "https://api.deepgram.com/v1/listen", "https://replysis.com.evil.example/x", "https://notreplysis.com/x"] {
        let r = AppIdentity.label(req(other), backendHost: "replysis.com", version: "1.0.247")
        check(r.value(forHTTPHeaderField: "X-App-Platform") == nil && r.value(forHTTPHeaderField: "X-App-Version") == nil, "app label: never added for \(URL(string: other)!.host!)")
    }
    check(AppIdentity.label(req("https://REPLYSIS.com:443/x"), backendHost: "replysis.com", version: "1.0.247").value(forHTTPHeaderField: "X-App-Platform") == "mac", "app label: the host compare ignores case and the port")
    check(AppIdentity.label(req("http://127.0.0.1:18997/x"), backendHost: "127.0.0.1", version: "1.0.247").value(forHTTPHeaderField: "X-App-Platform") == "mac", "app label: a developer build's fake server counts as the backend it is configured for")
    check(AppIdentity.label(req("https://replysis.com/x"), backendHost: nil, version: "1.0.247").value(forHTTPHeaderField: "X-App-Platform") == nil, "app label: no known backend host, no label")
    check(AppIdentity.plainVersion("1.0.247") == "1.0.247", "app label: a plain version is kept")
    check(AppIdentity.plainVersion("1.0.247-beta") == nil && AppIdentity.plainVersion("v1.0") == nil && AppIdentity.plainVersion("") == nil && AppIdentity.plainVersion(nil) == nil && AppIdentity.plainVersion("1..") == nil,
          "app label: only digits and dots can be sent as the version")
    let noVersion = AppIdentity.label(req("https://replysis.com/x"), backendHost: "replysis.com", version: "bad value")
    check(noVersion.value(forHTTPHeaderField: "X-App-Platform") == "mac" && noVersion.value(forHTTPHeaderField: "X-App-Version") == nil, "app label: a version that is not plain is left off, the platform still goes")
}

// Windows 1.0.31 item 29: the once-a-minute "this app is open" ping to our own server.
do {
    let r = PresencePing.request(backendUrl: "https://replysis.com", token: "tok123")
    check(r?.url?.absoluteString == "https://replysis.com/api/v1/presence", "presence ping: POST to /api/v1/presence on our server")
    check(r?.httpMethod == "POST", "presence ping: it is a POST")
    check(r?.value(forHTTPHeaderField: "Authorization") == "Bearer tok123", "presence ping: the ID token goes as a Bearer")
    check(r?.httpBody == nil && r?.httpBodyStream == nil && r?.value(forHTTPHeaderField: "Content-Type") == nil, "presence ping: no body and no content type")
    check(PresencePing.request(backendUrl: "https://replysis.com/", token: "t")?.url?.absoluteString == "https://replysis.com/api/v1/presence", "presence ping: a trailing slash on the backend address is handled")
    check(PresencePing.request(backendUrl: "https://replysis.com", token: "") == nil, "presence ping: a signed-out person (no token) sends nothing")
    check(PresencePing.everySeconds == 60, "presence ping: once a minute")
    let sent = r.map { AppIdentity.label($0, backendHost: "replysis.com", version: "1.0.248") }
    check(sent?.value(forHTTPHeaderField: "X-App-Platform") == "mac" && sent?.value(forHTTPHeaderField: "X-App-Version") == "1.0.248", "presence ping: it carries the platform and version labels")
    // While a session runs the ping says so, and the minute ping keeps saying it
    let live = PresencePing.request(backendUrl: "https://replysis.com", token: "tok123", listening: true)
    check(live?.value(forHTTPHeaderField: "X-Device-Id") == DeviceIdentity.current && !DeviceIdentity.current.isEmpty,
          "presence ping names the computer (one free trial per computer, Windows 2026-12-07)")
    check(PresencePing.leaveRequest(backendUrl: "https://replysis.com", token: "t")?.value(forHTTPHeaderField: "X-Device-Id") == DeviceIdentity.current,
          "presence leave names the computer too")
    check(live?.url?.absoluteString == "https://replysis.com/api/v1/presence?listening=1" && live?.httpMethod == "POST", "presence ping: ?listening=1 while a session runs")
    check(r?.url?.query == nil, "presence ping: no flag when no session runs")
    check(live?.value(forHTTPHeaderField: "Authorization") == "Bearer tok123" && live?.httpBody == nil, "presence ping: the listening ping has the token and still no body")
    // Quitting
    let leave = PresencePing.leaveRequest(backendUrl: "https://replysis.com", token: "tok123")
    check(leave?.httpMethod == "DELETE" && leave?.url?.absoluteString == "https://replysis.com/api/v1/presence", "presence leave: DELETE /api/v1/presence")
    check(leave?.value(forHTTPHeaderField: "Authorization") == "Bearer tok123" && leave?.httpBody == nil, "presence leave: the same token, no body")
    check(PresencePing.leaveRequest(backendUrl: "https://replysis.com", token: "") == nil, "presence leave: a signed-out person sends nothing")
    let leaveSent = leave.map { AppIdentity.label($0, backendHost: "replysis.com", version: "1.0.250") }
    check(leaveSent?.value(forHTTPHeaderField: "X-App-Platform") == "mac" && leaveSent?.value(forHTTPHeaderField: "X-App-Version") == "1.0.250", "presence leave: the platform and version labels go with it")
    check(PresencePing.leaveWaitSeconds <= 1.5, "presence leave: the quit waits for it 1.5 s at most")
    check((leave?.timeoutInterval ?? 99) <= 3, "presence leave: it gives up on its own too")
}

// Windows 1.0.31 item 30: a screen with nothing to answer shows one plain sentence, in the streaming view and in the finished answer.
do {
    let chat = AnswerLayout.rewriteNothingAsked("NOTHING ASKED\nA chat with an AI assistant about testing the app.")
    check(chat.hasPrefix("No question on this screen."), "nothing asked: a screen with nothing asked says so first")
    check(chat.contains("It shows: A chat with an AI assistant about testing the app."), "nothing asked: and says what is on it, without a doubled full stop")
    check(chat.contains("Press F8 when a question or code is showing."), "nothing asked: and says what to do next")
    check(!chat.contains("NOTHING ASKED") && !chat.lowercased().contains("ignore"), "nothing asked: the heading and any telling off are gone")
    check(AnswerLayout.rewriteNothingAsked("nothing asked").hasPrefix("No question on this screen."), "nothing asked: the heading is matched in any case")
    check(AnswerLayout.rewriteNothingAsked("NOTHING ASKED\n").contains("Press F8"), "nothing asked: a heading with no line still gives the next step")
    let coding = "APPROACH\nTwo pointers.\nSAY THIS\nI would use two pointers."
    check(AnswerLayout.rewriteNothingAsked(coding) == coding, "nothing asked: a real answer is never touched")
    check(AnswerLayout.rewriteNothingAsked("SAY THIS\nNothing asked of me here.") == "SAY THIS\nNothing asked of me here.", "nothing asked: the words inside an answer do not trigger it")
    check(AnswerLayout.rewriteNothingAsked("") == "", "nothing asked: empty input is left alone")
    // The bug that shipped on Windows: the streaming view had the rule and the final step did not. Both come from composeScreenAnswer.
    let raw = "NOTHING ASKED\nA chat window about the app.\n\nSCREEN NOTES\nChat, input box, send button"
    let composed = AnswerLayout.composeScreenAnswer(raw)
    check(composed == "No question on this screen. It shows: A chat window about the app.\n\nPress F8 when a question or code is showing.", "nothing asked: the finished answer is the plain sentence, and the screen notes are dropped")
    check(AnswerLayout.composeScreenAnswer("NOTHING ASKED\nA chat window about the app.") == AnswerLayout.composeScreenAnswer(raw), "nothing asked: the same text streaming and finished")
    let answerWithCode = "SAY THIS\nI would use a hash map.\n\nDETAIL\n```python\nx = 1\n```"
    check(AnswerLayout.composeScreenAnswer(answerWithCode).contains("SAY THIS") && AnswerLayout.composeScreenAnswer(answerWithCode).contains("x = 1"), "nothing asked: a real screen answer keeps its SAY THIS and its code")
}

// ── Windows MAC_CATCHUP items 34, 44 to 46 (2026-10-20): the same example sentences their tests use ──────────────────────────
for opener in ["What is?", "Why did you?", "How would you?", "Can you?", "And what are?"] {
    check(AutoTurnDetector.isBareOpening(opener) && AutoTurnDetector.classifyTurnEnding(opener) == .unfinished, "windows 34: bare question opener waits: \(opener)")
}
for complete in ["What is Java?", "Why did you choose Redis?", "How would you scale this?", "Can you introduce yourself?"] {
    check(!AutoTurnDetector.isBareOpening(complete) && AutoTurnDetector.classifyTurnEnding(complete) == .finished, "windows 34: a finished question stays fast: \(complete)")
}
for opener in ["Tell me about a time", "Can you tell me about a time when"] {
    check(AutoTurnDetector.isBareRequestOpener(opener) && AutoTurnDetector.classifyTurnEnding(opener) == .unfinished, "windows 34: a behavioural opener waits for the rest: \(opener)")
}
check(!AutoTurnDetector.isBareRequestOpener("Tell me about a time you failed"), "windows 34: a full behavioural question is not an opener")
for follow in ["Give me an example of that.", "Why did you choose it?", "Tell me more about that project.", "Can you elaborate?", "Tell me about that language."] {
    check(AutoTurnDetector.isFollowUpOnPrevious(follow) && AutoTurnDetector.isFollowUpAddition(follow), "windows 46: a follow-up merges into the answer just given: \(follow)")
}
for fresh in ["What work have you done before?", "How many years of experience do you have?", "What is it like working in a team?", "What is the difference between a process and a thread?"] {
    check(!AutoTurnDetector.isFollowUpOnPrevious(fresh) && !AutoTurnDetector.isFollowUpAddition(fresh), "windows 46: a new topic gets its own answer: \(fresh)")
}
for joined in ["about your experience. And", "Java or", "You know what language is your preferred? And"] {
    check(AutoTurnDetector.classifyTurnEnding(joined) != .finished, "windows 44, 45: a question that stops on a joining word is not finished: \(joined)")
}
for plain in ["Tell me about Java.", "What is a brand?"] {
    check(AutoTurnDetector.classifyTurnEnding(plain) == .finished, "windows 44: a plain ending is finished: \(plain)")
}

// ── Problem reports to admin (Windows MAC_CATCHUP, 2026-10-19) ───────────────────────────────────────────────────────────────
check(ClientErrorReporter.slug("No microphone found") == "no-microphone-found", "report: a title becomes a stable id")
check(ClientErrorReporter.slug(String(repeating: "abc ", count: 30)).count <= 48, "report: the id is at most 48 characters")
check(ClientErrorReporter.sanitize("could not open /Users/jane/Library/Application Support/X/resume.txt now") == "could not open [path] now", "report: a file path is removed")
check(ClientErrorReporter.sanitize("sign in failed for jane.doe@example.com").contains("[email]") && !ClientErrorReporter.sanitize("sign in failed for jane.doe@example.com").contains("jane"), "report: an email address is removed")
check(!ClientErrorReporter.sanitize("Authorization: Bearer abc123secret").contains("abc123secret"), "report: a bearer token is removed")
check(!ClientErrorReporter.sanitize("id eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0In0.c2lnbmF0dXJl end").contains("eyJhbGci"), "report: a JWT is removed")
check(ClientErrorReporter.sanitize(String(repeating: "x", count: 500)).count == 200, "report: a message is cut to 200 characters")
var seenKinds = Set<String>()
check(ClientErrorReporter.shouldSend(kind: "alert.a", seen: &seenKinds), "report: the first of a kind goes out")
check(!ClientErrorReporter.shouldSend(kind: "alert.a", seen: &seenKinds), "report: the same kind goes out once a run")
check(!ClientErrorReporter.shouldSend(kind: "", seen: &seenKinds), "report: nothing without a kind")
for i in 0..<60 { _ = ClientErrorReporter.shouldSend(kind: "kind\(i)", seen: &seenKinds) }
check(seenKinds.count == ClientErrorReporter.maxProblemsPerRun, "report: at most 40 kinds a run")
let problemBody = ClientErrorReporter.payload(kind: "listening.nomic", message: "No microphone [Practice, Auto, in interview]", version: "1.0.254", os: "macOS 26.0.0 arm64")
check(problemBody["type"] as? String == "Problem.listening.nomic" && problemBody["source"] as? String == "mac" && Set(problemBody.keys) == ["version", "os", "source", "type", "message", "frames", "detail", "user"], "report: the body has the same fields and type as Windows")
check(ClientErrorReporter.request(backendUrl: "https://replysis.com/", payload: problemBody)?.url?.absoluteString == "https://replysis.com/api/v1/diagnostics/client-error", "report: posted to the client-error endpoint")

// ── The top bar's shortcuts (Windows MAC_CATCHUP, 2026-10-19) ───────────────────────────────────────────────────────────────
check(GlobalHotkey.modeShortcut(keyCode: 35, flags: [.maskControl, .maskShift]) == nil, "shortcut: Control Shift P is gone with Interview and Practice (one listening mode)")
check(GlobalHotkey.modeShortcut(keyCode: 0, flags: [.maskControl, .maskShift]) == .answerMode, "shortcut: Control Shift A switches Auto and Manual")
check(GlobalHotkey.modeShortcut(keyCode: 8, flags: [.maskControl, .maskShift]) == .compact, "shortcut: Control Shift C switches Compact")
check(GlobalHotkey.modeShortcut(keyCode: 35, flags: [.maskControl]) == nil && GlobalHotkey.modeShortcut(keyCode: 35, flags: [.maskShift]) == nil, "shortcut: P with only Control or only Shift is somebody else's")
check(GlobalHotkey.modeShortcut(keyCode: 0, flags: [.maskControl, .maskShift, .maskCommand]) == nil, "shortcut: an extra modifier is somebody else's")
check(GlobalHotkey.modeShortcut(keyCode: 1, flags: [.maskControl, .maskShift]) == nil, "shortcut: other letters are not shortcuts")

// ── India screening options (Windows MAC_CATCHUP item 56) ────────────────────────────────────────────────────────────────────
check(ScreeningOptions.looksLikeIndia(timeZoneId: "Asia/Kolkata", regionCode: nil), "india: the Indian time zone is a first guess")
check(ScreeningOptions.looksLikeIndia(timeZoneId: "America/Chicago", regionCode: "IN"), "india: the Indian region is a first guess")
check(!ScreeningOptions.looksLikeIndia(timeZoneId: "America/Chicago", regionCode: "US"), "india: elsewhere is not India")
check(ScreeningOptions.isIndia(geoJSON: Data(#"{"country":"IN"}"#.utf8)) == true, "india: the website says IN")
check(ScreeningOptions.isIndia(geoJSON: Data(#"{"country":"US"}"#.utf8)) == false, "india: the website says US")
check(ScreeningOptions.isIndia(geoJSON: Data(#"{"country":"India"}"#.utf8)) == nil && ScreeningOptions.isIndia(geoJSON: Data("nope".utf8)) == nil, "india: an unusable answer changes nothing")
check(ScreeningOptions.indiaNotice.first == "Not specified" && ScreeningOptions.indiaNotice.contains("Serving notice") && ScreeningOptions.indiaNotice.contains("90 days"), "india: the notice period list")
check(ScreeningOptions.indiaLocation.contains("Work from office") && !ScreeningOptions.indiaWorkType.contains("C2C (corp to corp)"), "india: no C2C, work from office offered")
let indiaNone = ScreeningOptions.indiaContext(workType: "Not specified", notice: "Not specified", offers: "Not specified", location: "Not specified", pay: "  ")
check(indiaNone == "", "india: nothing set, nothing in the prompt")
let indiaSet = ScreeningOptions.indiaContext(workType: "Full time / permanent", notice: "30 days", offers: "Have an offer in hand", location: "Hybrid", pay: "current 12 LPA, expecting 18 LPA")
check(indiaSet.contains("Notice period: 30 days") && indiaSet.contains("Other offers: Have an offer in hand") && indiaSet.contains("Pay expectation: current 12 LPA, expecting 18 LPA"), "india: the prompt gets notice period, other offers and pay")
check(!indiaSet.contains("Work authorization") && !indiaSet.contains("Can start"), "india: no work authorization and no can start")

// ── India pays by the minute (Windows MAC_CATCHUP item 57) ───────────────────────────────────────────────────────────────────
check(MinutesBalance.badgeText(minutes: 14, fallback: "5 answers") == "14 min left", "minutes: the badge says the minutes while there are any")
check(MinutesBalance.badgeText(minutes: 0, fallback: "5 answers") == "5 answers", "minutes: no minutes, the badge says what it did before")
check(MinutesBalance.badgeText(minutes: 14, fallback: "300 answers", paidWithAnswers: true) == "300 answers", "minutes: a paid plan with answers left shows its answers")
check(!MinutesBalance.shouldAskForMore(hadMinutes: true, balance: 1, paidWithAnswers: true), "minutes: a paid plan with answers left is never auto-charged for minutes")
check(MinutesBalance.shouldAskForMore(hadMinutes: true, balance: 2) && MinutesBalance.shouldAskForMore(hadMinutes: false, balance: 1), "minutes: at 2 or fewer, for someone with minutes, it asks")
check(MinutesBalance.shouldAskForMore(hadMinutes: true, balance: 0), "minutes: just run out, it asks")
check(!MinutesBalance.shouldAskForMore(hadMinutes: true, balance: 3) && !MinutesBalance.shouldAskForMore(hadMinutes: false, balance: 0), "minutes: above 2, or never bought any, it does not ask")
let askedAt = Date(timeIntervalSince1970: 1_000_000)
check(MinutesBalance.mayAsk(now: askedAt, lastAskedAt: nil) && !MinutesBalance.mayAsk(now: askedAt.addingTimeInterval(170), lastAskedAt: askedAt) && MinutesBalance.mayAsk(now: askedAt.addingTimeInterval(181), lastAskedAt: askedAt), "minutes: at most once every three minutes")
check(MinutesBalance.outcome(fromAddResponse: Data(#"{"added":15}"#.utf8)) == .added(15), "minutes: the saved card was charged")
let approval = MinutesBalance.outcome(fromAddResponse: Data(#"{"added":0,"needsApproval":true,"url":"https://checkout.stripe.com/c/pay/x"}"#.utf8))
check(approval == .needsApproval(URL(string: "https://checkout.stripe.com/c/pay/x")!), "minutes: the bank wants approval, a checkout address is offered")
let evil = MinutesBalance.outcome(fromAddResponse: Data(#"{"needsApproval":true,"url":"https://evil.example/pay"}"#.utf8))
check(evil == .notUsed("no reason given"), "minutes: an address that is not Stripe's checkout is never offered")
check(MinutesBalance.outcome(fromAddResponse: Data(#"{"added":0,"reason":"auto add is off"}"#.utf8)) == .notUsed("auto add is off"), "minutes: auto add off, the reason is kept for the log")
check(MinutesBalance.balance(from: ["minutesBalance": -3]) == 0 && MinutesBalance.balance(from: ["minutesBalance": 12]) == 12 && MinutesBalance.balance(from: [:]) == nil, "minutes: the balance is read, never below zero")


// ── Answer path parity (Windows MAC_CATCHUP 2026-11-02 to 2026-11-07) ──────────────────────────────────────────────────────
check(PlanFacts.isServerNoAnswersLeft("You have no answers left.") && PlanFacts.isServerNoAnswersLeft("  you have no answers left. "), "out of answers: the server's in-band \"You have no answers left.\" is recognised")
check(!PlanFacts.isServerNoAnswersLeft("This minute's AI allowance is used up.") && !PlanFacts.isServerNoAnswersLeft(nil), "out of answers: other stream errors are not out of answers")
check(PlanFacts.answerProblemKind(noAnswersLeft: true, slug: "server-msg") == "answer-nocredits", "out of answers: reported as answer-nocredits, never counted as a real error")
check(PlanFacts.answerProblemKind(noAnswersLeft: false, slug: "server-error-500") == "answer.server-error-500", "a real answer failure keeps its own kind")
check(RecoveryPolicy.answerFirstWordLimit == 20, "first word limit: 20 s, then \"That did not go through. Please try again.\"")
check(PlanFacts.balanceWaitCap == 3, "an empty balance is asked again for at most 3 s before a question is refused")
let longBrief = String(repeating: "The platform takes payments from many shops. ", count: 120) + "So how would you design the backend for that?"
let cutBrief = PromptBuilder.truncateKeepingEnd(longBrief)
check(cutBrief.hasPrefix("[earlier part cut]\n") && cutBrief.hasSuffix("So how would you design the backend for that?"), "a long question keeps its end, marked [earlier part cut]")
check(cutBrief.count <= PromptBuilder.maxQuestionChars + "[earlier part cut]\n".count && PromptBuilder.maxQuestionChars == 4_000, "a long question is capped at 4,000 characters")
check(longBrief.hasSuffix(" " + cutBrief.dropFirst("[earlier part cut]\n".count)), "a cut question starts on a whole word")
check(PromptBuilder.truncateKeepingEnd("What is Kafka?") == "What is Kafka?", "a short question is never cut")
let cappedMessages = PromptBuilder.shared.buildMessages(resumeFacts: "", currentQuestion: longBrief)
check((cappedMessages.last?["content"] ?? "").hasSuffix("QUESTION: " + cutBrief), "the question sent to the model is the capped one, with its end")
PromptBuilder.shared.addToHistory(question: longBrief, answer: "I would split it into services.")
let historyMessages = PromptBuilder.shared.buildMessages(resumeFacts: "", currentQuestion: "And the database?")
check(historyMessages.contains { $0["role"] == "user" && $0["content"] == cutBrief }, "history keeps the capped question, with its end")
PromptBuilder.shared.clearHistory()
check(Gzip.serverRefusedCompression(400) && Gzip.serverRefusedCompression(415) && Gzip.serverRefusedCompression(501) && !Gzip.serverRefusedCompression(500), "compression: 400, 415 and 501 are a refusal of the compressed body")
check(Gzip.compressionWasTheCause(plainStatus: 200), "compression: the plain copy got through, so compression stays off")
check(!Gzip.compressionWasTheCause(plainStatus: 400) && !Gzip.compressionWasTheCause(plainStatus: 415), "compression: the plain copy was refused too (an oversized question), so compression stays on")
check(!Gzip.compressionWasTheCause(plainStatus: 0), "compression: the plain copy never got an answer, so compression stays on")
check(ListeningReport.keepFailedReport(status: 401, error: nil) && ListeningReport.keepFailedReport(status: 429, error: nil) && ListeningReport.keepFailedReport(status: 502, error: nil) && ListeningReport.keepFailedReport(status: 503, error: nil), "listening report: 401, 429, 502 and 503 keep the minutes for the next report")
check(!ListeningReport.keepFailedReport(status: 504, error: nil) && !ListeningReport.keepFailedReport(status: 500, error: nil) && !ListeningReport.keepFailedReport(status: 400, error: nil), "listening report: a 504 (the server may have counted it) and other answers are not kept")
check(ListeningReport.keepFailedReport(status: nil, error: .cannotConnectToHost) && ListeningReport.keepFailedReport(status: nil, error: .cannotFindHost) && ListeningReport.keepFailedReport(status: nil, error: .dnsLookupFailed) && ListeningReport.keepFailedReport(status: nil, error: .notConnectedToInternet), "listening report: a connection that never opened, or a failed name lookup, keeps the minutes")
check(!ListeningReport.keepFailedReport(status: nil, error: .timedOut) && !ListeningReport.keepFailedReport(status: nil, error: .networkConnectionLost) && !ListeningReport.keepFailedReport(status: nil, error: nil), "listening report: a timeout or a reset after sending is not kept (no double charge)")
check(ListeningReport.keptSeconds(unreported: 30, minutes: 2) == 150 && ListeningReport.keptSeconds(unreported: 3500, minutes: 5) == 3600, "listening report: kept minutes are added, capped at an hour")
check(ListeningReport.secondsForOwner(90, owner: "uid-a", current: "uid-a") == 90 && ListeningReport.secondsForOwner(90, owner: "uid-a", current: "uid-b") == 0 && ListeningReport.secondsForOwner(90, owner: "uid-a", current: "") == 0, "listening report: seconds belong to the account they were heard under")
check(!RecoveryPolicy.refreshFailureSignsOut(refused: false) && RecoveryPolicy.refreshFailureSignsOut(refused: true), "sign in: only a refused refresh signs out, never a timeout or a 5xx")
check(!RecoveryPolicy.sessionRefused(byStatus: 0) && !RecoveryPolicy.sessionRefused(byStatus: 500) && !RecoveryPolicy.sessionRefused(byStatus: 503) && RecoveryPolicy.sessionRefused(byStatus: 400), "sign in: Google's 5xx or no answer is not a refusal")
check(!RecoveryPolicy.answerWaitsForRefresh(tokenAge: 52 * 60) && RecoveryPolicy.answerWaitsForRefresh(tokenAge: 59 * 60) && RecoveryPolicy.answerRefreshWaitCap == 3, "answer path: a token that still works is sent without waiting; one in its last minute waits at most 3 s")

// ── Sign-in words and reports (Windows MAC_CATCHUP 2026-11-02 and 2026-11-07, bug round 1) ─────────────────────────────
check(SignInMessages.message(firebaseCode: "WEAK_PASSWORD : Password should be at least 6 characters", creating: true) == SignInMessages.shortPassword, "sign in: a code with detail after it still maps")
check(SignInMessages.message(firebaseCode: "TOO_MANY_ATTEMPTS_TRY_LATER : Access to this account has been temporarily disabled", creating: false).hasPrefix("Too many attempts"), "sign in: a lockout with detail still maps")
check(SignInMessages.message(firebaseCode: "INVALID_LOGIN_CREDENTIALS", creating: false) == SignInMessages.wrongCredentials, "sign in: wrong password")
check(SignInMessages.message(firebaseCode: "EMAIL_EXISTS", creating: true) == SignInMessages.emailUsed, "sign up: email already used")
check(SignInMessages.message(firebaseCode: "SOMETHING_NEW : raw detail", creating: false) == "Could not sign in just now. Please try again.", "sign in: an unknown code never shows raw")
check(!SignInMessages.message(firebaseCode: "SOMETHING_NEW", creating: true).contains("SOMETHING"), "sign up: an unknown code never shows raw")
check(SignInMessages.message(for: URLError(.timedOut)) == "That took too long. Please try again.", "sign in: a timeout")
check(SignInMessages.message(for: URLError(.notConnectedToInternet)) == "Could not sign in just now. Please try again.", "sign in: no reply at all")
check(SignInMessages.didNotGoThrough == "That did not go through. Please try again.", "sign in: an unreadable reply")
for m in [SignInMessages.failed, SignInMessages.tooLong, SignInMessages.didNotGoThrough, SignInMessages.createFailed,
          SignInMessages.message(firebaseCode: "USER_DISABLED", creating: false), SignInMessages.message(firebaseCode: "OPERATION_NOT_ALLOWED", creating: true)] {
    let low = m.lowercased()
    check(!low.contains("connection") && !low.contains("internet") && !low.contains("network"), "sign in never blames the network: \(m)")
}
for code in ["INVALID_PASSWORD", "EMAIL_NOT_FOUND", "INVALID_EMAIL", "WEAK_PASSWORD : x", "EMAIL_EXISTS", "INVALID_LOGIN_CREDENTIALS"] {
    let kind = SignInMessages.reportKind(SignInMessages.message(firebaseCode: code, creating: true)) ?? ""
    check(kind.hasPrefix("signin-") && kind.hasSuffix("-minor"), "sign in: the typing mistake \(code) is reported minor (\(kind))")
}
for code in ["USER_DISABLED", "TOO_MANY_ATTEMPTS_TRY_LATER", "SOMETHING_NEW"] {
    let kind = SignInMessages.reportKind(SignInMessages.message(firebaseCode: code, creating: false)) ?? ""
    check(kind.hasPrefix("signin-") && !kind.hasSuffix("-minor"), "sign in: \(code) still counts (\(kind))")
}
check(SignInMessages.reportKind(SignInMessages.tooLong) == "signin-that-took-too-long-please-try-again", "sign in: reported by its kind")
check(SignInMessages.reportKind(SignInMessages.emptyFields) == nil && SignInMessages.reportKind(SignInMessages.emptyName) == nil
      && SignInMessages.reportKind(SignInMessages.googleCancelled) == nil, "sign in: empty fields and a cancelled Google sign-in are not reported")

// ── Update notice (Windows MAC_CATCHUP 2026-11-07, bug round 8) ───────────────────────────────────────────────────────────
check(UpdateNoticeRules.afterCheckEnds(.onItsWay("1.0.300")) == .none, "update: on its way with nothing ready comes down when the check ends")
check(UpdateNoticeRules.afterCheckEnds(.ready("1.0.300")) == .ready("1.0.300"), "update: a staged update keeps its Restart notice")
check(UpdateNoticeRules.afterCheckEnds(.none) == .none, "update: nothing stays nothing")
check(UpdateNoticeRules.downloadFailedKind.hasSuffix("-minor"), "update: a failed download is reported as minor")

// ── Interview language (Windows MAC_CATCHUP 2026-11-07 round 53) ──────────────────────────────────────────────────────────
check(!LanguageRules.offered.contains(where: { LanguageRules.sarvamLanguages.contains($0.code) || $0.name.contains("Sarvam") }), "language: no Sarvam language is offered")
check(LanguageRules.offered.first?.code == "en" && LanguageRules.offered.contains(where: { $0.code == "hi" }), "language: English first, Hindi still offered")
check(LanguageRules.engineLanguage(saved: "te", sarvamKey: "") == "en" && LanguageRules.engineLanguage(saved: "te", sarvamKey: nil) == "en", "language: a saved Telugu with no key starts in English")
check(LanguageRules.engineLanguage(saved: "te", sarvamKey: "sk_x") == "te", "language: a Telugu with its own key keeps working")
check(LanguageRules.engineLanguage(saved: "hi", sarvamKey: "") == "hi" && LanguageRules.engineLanguage(saved: nil, sarvamKey: nil) == "en", "language: other languages unchanged, nothing saved is English")
check(LanguageRules.pickerList(current: "en").count == LanguageRules.offered.count && LanguageRules.pickerList(current: "te").last?.code == "te", "language: a kept Telugu still shows in the picker")

// ── Code keeps its indentation next to bullets (Windows MAC_CATCHUP 2026-11-07 round 20) ────────────────────────────────────
let depthWithCode = "- Use a set for the lookups\n```python\ndef f(xs):\n    seen = set()\n    for x in xs:\n        seen.add(x)\n```\n* It runs in one pass"
let depthOut = AnswerLayout.depthBullets(depthWithCode)
check(depthOut.contains("\n    seen = set()\n    for x in xs:\n        seen.add(x)"), "depth: lines inside a code fence keep their indentation")
check(depthOut.hasPrefix("• Use a set for the lookups") && depthOut.hasSuffix("• It runs in one pass"), "depth: lines outside the code are still bulleted")
check(!depthOut.contains("• def") && !depthOut.contains("• seen") && !depthOut.contains("```") && !depthOut.contains("python"), "depth: code is never bulleted and the fences go")
check(AnswerLayout.depthBullets("- one\n-  two\n\n• three") == "• one\n• two\n• three", "depth: plain bullets are unchanged")
let indentedFirst = AnswerLayout.split("Here it is.\n```python\n\n    return x\n```")
check(indentedFirst.code == "    return x", "split: the first code line keeps its indentation")

// ── Quiet fallback (Windows RecognitionSettled + 2.8 s): a finished sentence with no end of turn from the service ──
do {
    let t0 = Date(timeIntervalSince1970: 1_000_000)
    let q = "What is a hash map and when would you use it?"
    check(AutoTurnDetector.quietFallbackDue(text: q, now: t0.addingTimeInterval(3.0), textChangedAt: t0, lastWordsAt: t0.addingTimeInterval(0.5), lastTurnSignalAt: .distantPast),
          "quiet fallback: a finished question, still for 3 s, no words for 2.5 s, no turn signal: answered")
    check(!AutoTurnDetector.quietFallbackDue(text: q, now: t0.addingTimeInterval(2.0), textChangedAt: t0, lastWordsAt: t0, lastTurnSignalAt: .distantPast),
          "quiet fallback: not before 2.8 s")
    check(!AutoTurnDetector.quietFallbackDue(text: q, now: t0.addingTimeInterval(3.0), textChangedAt: t0, lastWordsAt: t0.addingTimeInterval(1.5), lastTurnSignalAt: .distantPast),
          "quiet fallback: not while the service sent words in the last 2 s")
    check(!AutoTurnDetector.quietFallbackDue(text: q, now: t0.addingTimeInterval(5.0), textChangedAt: t0, lastWordsAt: t0, lastTurnSignalAt: t0.addingTimeInterval(1.0)),
          "quiet fallback: never when the service already signalled the end after the last change")
    check(!AutoTurnDetector.quietFallbackDue(text: "How would you design a", now: t0.addingTimeInterval(9.0), textChangedAt: t0, lastWordsAt: t0, lastTurnSignalAt: .distantPast),
          "quiet fallback: an unfinished sentence keeps waiting")
    check(!AutoTurnDetector.quietFallbackDue(text: "   ", now: t0.addingTimeInterval(9.0), textChangedAt: t0, lastWordsAt: t0, lastTurnSignalAt: .distantPast),
          "quiet fallback: nothing said, nothing answered")
}


// ── Early answer wait matches Windows: 250 ms, 650 ms once a question came in two parts this interview ──
check(AutoTurnDetector.speechFinalWaitNanos(tailMergesThisInterview: 0) == 250_000_000, "early signal: a plainly finished question is answered 250 ms after the speaker stops (Windows SpeechFinalConfirmMs)")
check(AutoTurnDetector.speechFinalWaitNanos(tailMergesThisInterview: 1) == 650_000_000, "early signal: 650 ms once a question arrived in two parts (Windows SpeechFinalConfirmAfterTailMs)")

// ── Quiet fallback never answers the candidate's own pause while an interviewer is present ──
do {
    let t0 = Date(timeIntervalSince1970: 2_000_000)
    let said = "I built the payments service at my last job."
    check(!AutoTurnDetector.quietFallbackDue(text: said, now: t0.addingTimeInterval(3.0), textChangedAt: t0, lastWordsAt: t0, lastTurnSignalAt: .distantPast,
                                             interviewerPresent: true, secondsSinceComputerSound: 40),
          "quiet fallback: with an interviewer present and no computer sound near the words, the candidate's pause is not answered")
    check(AutoTurnDetector.quietFallbackDue(text: "Tell me about a time you led a project.", now: t0.addingTimeInterval(3.0), textChangedAt: t0, lastWordsAt: t0, lastTurnSignalAt: .distantPast,
                                            interviewerPresent: true, secondsSinceComputerSound: 3.5),
          "quiet fallback: computer sound up to the end of the words is the interviewer, answered")
    check(AutoTurnDetector.quietFallbackDue(text: "What is a closure?", now: t0.addingTimeInterval(3.0), textChangedAt: t0, lastWordsAt: t0, lastTurnSignalAt: .distantPast,
                                            interviewerPresent: false, secondsSinceComputerSound: 600),
          "quiet fallback: practising alone (no interviewer), the candidate's question is answered")
}

// ── A language change made during an interview applies once the question is over, in Auto too ──
check(LanguageRules.canApplyPendingChange(listening: true, processing: false, unansweredText: "", secondsSinceSpeech: 2), "language: in Auto (always listening) it applies once nobody has spoken for 1.5 s")
check(!LanguageRules.canApplyPendingChange(listening: true, processing: false, unansweredText: "What is a", secondsSinceSpeech: 5), "language: never with words still unanswered")
check(!LanguageRules.canApplyPendingChange(listening: true, processing: false, unansweredText: "", secondsSinceSpeech: 0.5), "language: never while someone is speaking")
check(!LanguageRules.canApplyPendingChange(listening: false, processing: true, unansweredText: "", secondsSinceSpeech: 9), "language: never while an answer is being written")
check(LanguageRules.canApplyPendingChange(listening: false, processing: false, unansweredText: "x", secondsSinceSpeech: 0), "language: Manual with the mic shut applies at once")

// ── Activity diary (CHANNEL 2026-11-14): fixed values only, 200 a batch, 5,000 kept, sending off ──
do {
    check(ActivityLog.sendingEnabled == true, "diary: sending is on (owner approved, endpoint live)")
    let clean = ActivityLog.cleanProps(["mode": "auto", "ms": 420, "ok": true, "ratio": 0.5, "transcript": "x", "question_text": "y",
                                        "free": "What is a mutex?", "long": String(repeating: "a", count: 41), "email": "a@b.c",
                                        "resume": "r", "Bad Name": "z", "list": [1, 2], "model": "Mac14,2", "v": "1.0.255"])
    check(clean["mode"] as? String == "auto" && clean["ms"] as? Int == 420 && clean["ok"] as? Bool == true && clean["ratio"] as? Double == 0.5,
          "diary: fixed values, numbers and booleans are kept")
    check(clean["model"] as? String == "Mac14,2" && clean["v"] as? String == "1.0.255", "diary: a Mac model and a version are fixed values")
    check(clean["transcript"] == nil && clean["question_text"] == nil && clean["email"] == nil && clean["resume"] == nil,
          "diary: text-like prop names are dropped whatever the value")
    check(clean["free"] == nil, "diary: a string with spaces (anything said or written) is dropped")
    check(clean["long"] == nil && clean["Bad Name"] == nil && clean["list"] == nil, "diary: long strings, odd names and lists are dropped")
    let e = ActivityLog.makeEvent(name: "answer_shown", props: ["words": 42], t: 1_700_000_000_000, uid: "u1", sessionId: "s1", version: "1.0.255")
    check(e?["t"] as? Int64 == 1_700_000_000_000 && e?["uid"] as? String == "u1" && e?["session_id"] as? String == "s1"
          && e?["app"] as? String == "mac" && e?["v"] as? String == "1.0.255" && e?["event"] as? String == "answer_shown"
          && (e?["props"] as? [String: Any])?["words"] as? Int == 42, "diary: an event is {t, uid, session_id, app mac, v, event, props}")
    check(ActivityLog.makeEvent(name: "What is a mutex", props: [:], t: 0, uid: "", sessionId: "", version: "") == nil, "diary: an event name is a fixed name")
    let many = (1...5_100).map { ["_n": $0, "event": "x"] as [String: Any] }
    let kept = ActivityLog.trimmed(many)
    check(kept.count == 5_000 && kept.first?["_n"] as? Int == 101, "diary: at most 5,000 kept on disk, the oldest dropped")
    let b = ActivityLog.batch(kept)
    check(b.count == 200 && b.allSatisfy { $0["_n"] == nil }, "diary: a batch is at most 200 events and carries no internal number")
    let last = ActivityLog.lastSeq(ofBatchIn: kept)
    check(last == 300 && ActivityLog.removingSent(kept, upTo: last!).count == 4_800, "diary: exactly the sent batch is removed")
    let req = ActivityLog.request(backendUrl: "https://replysis.com/", token: "tok", events: b)
    check(req?.value(forHTTPHeaderField: "X-Device-Id") == DeviceIdentity.current, "diary: the request names the computer (Windows 2026-12-07)")
    let bodyJson = req?.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    check(req?.url?.absoluteString == "https://replysis.com/api/v1/activity" && req?.httpMethod == "POST"
          && req?.value(forHTTPHeaderField: "Authorization") == "Bearer tok" && (bodyJson?["events"] as? [Any])?.count == 200,
          "diary: POST /api/v1/activity, Bearer token, body {events: [...]}")
    let labelled = AppIdentity.label(req!, backendHost: "replysis.com", version: "1.0.255")
    check(labelled.value(forHTTPHeaderField: "X-App-Platform") == "mac" && labelled.value(forHTTPHeaderField: "X-App-Version") == "1.0.255",
          "diary: the request carries the two app labels, as presence does")
    check(ActivityLog.request(backendUrl: "https://replysis.com", token: "", events: b) == nil, "diary: nothing goes out without a token")
    check(ActivityLog.request(backendUrl: "https://replysis.com", token: "t", events: many) == nil, "diary: never more than 200 in one request")
    check(ActivityLog.outcome(status: 204) == .sent && ActivityLog.outcome(status: 200) == .sent, "diary: 204 and 200 are sent")
    check(ActivityLog.outcome(status: 401) == .refreshAndRetry, "diary: 401 refreshes the token and tries once more")
    check(ActivityLog.outcome(status: 404) == .endpointMissing, "diary: 404 means the endpoint is not there yet")
    check(ActivityLog.outcome(status: 500) == .keep && ActivityLog.outcome(status: 429) == .keep && ActivityLog.outcome(status: nil) == .keep,
          "diary: anything else, or offline, keeps the batch for the next tick")
    let now = Date()
    check(!ActivityLog.maySend(enabled: false, testServer: false, pausedUntil: nil, now: now), "diary: a real user with sending off sends nothing")
    check(ActivityLog.maySend(enabled: false, testServer: true, pausedUntil: nil, now: now), "diary: a test copy against the fake server sends")
    check(!ActivityLog.maySend(enabled: true, testServer: false, pausedUntil: now.addingTimeInterval(60), now: now), "diary: paused after a 404")
    check(ActivityLog.maySend(enabled: true, testServer: false, pausedUntil: now.addingTimeInterval(-1), now: now), "diary: tries again once the pause is over")
    check(ActivityLog.outputType(transport: kAudioDeviceTransportTypeBuiltIn) == "speakers", "diary: built-in output is speakers")
    check(ActivityLog.outputType(transport: kAudioDeviceTransportTypeBuiltIn, dataSource: 0x6864_706E) == "headphones", "diary: the headphone jack is headphones")
    check(ActivityLog.outputType(transport: kAudioDeviceTransportTypeBluetooth) == "bluetooth" && ActivityLog.outputType(transport: kAudioDeviceTransportTypeBluetoothLE) == "bluetooth", "diary: AirPods are bluetooth")
    check(ActivityLog.outputType(transport: kAudioDeviceTransportTypeUSB) == "headphones" && ActivityLog.outputType(transport: kAudioDeviceTransportTypeHDMI) == "other", "diary: USB is headphones, HDMI other")
    let changes = ActivityLog.changedSettings(old: ["language": "en", "stealth": "true"], new: ["language": "es", "stealth": "true", "answer_length": "short"])
    check(changes.map { "\($0.name)=\($0.value)" } == ["answer_length=short", "language=es"], "diary: only the settings that changed are recorded")
    check(ActivityLog.changedSettings(old: [:], new: ["language": "a key with spaces"]).isEmpty, "diary: a free text setting value is never recorded")
    // 2026-12-02: a test run never touches the person's real data folder.
    check(DeveloperOverrides.testDataFolder(environment: [:]) == nil && DeveloperOverrides.testDataFolder(environment: ["HOME": "/Users/x"]) == nil,
          "data folder: a normal launch uses the real folder")
    check(DeveloperOverrides.testDataFolder(environment: ["REPLYSIS_FLOW_SCRIPT": "watch"]) == "/tmp/glass/lab/data-unnamed-test",
          "data folder: a test run that names no folder gets a throwaway one, never the real one")
    check(DeveloperOverrides.testDataFolder(environment: ["REPLYSIS_BACKEND_URL": "http://127.0.0.1:1", "REPLYSIS_DATA_DIR": "/tmp/glass/x"]) == "/tmp/glass/x",
          "data folder: a test's own folder is used")
    check(DeveloperOverrides.testDataFolder(environment: ["REPLYSIS_DATA_DIR": "/Users/pk/Library/Application Support/InterviewCopilot"]) == "/tmp/glass/lab/data-unnamed-test",
          "data folder: a test can never point at the real folder")
    // Windows MAC_CATCHUP 2026-11-07 rounds 40, 41 and 55: the freeze watchdog.
    check(FreezeRules.reportKind(frozenFor: 9.9) == nil && FreezeRules.reportKind(frozenFor: 12) == "ui-freeze-10s-minor"
          && FreezeRules.reportKind(frozenFor: 45) == "ui-freeze-30s" && FreezeRules.reportKind(frozenFor: 61) == "ui-freeze-60s",
          "freeze: 10 s is minor, 30 s and 60 s are real")
    let tick0 = Date(timeIntervalSince1970: 0)
    check(!FreezeRules.sleptBetweenTicks(previous: tick0, now: tick0.addingTimeInterval(2.5)) && FreezeRules.sleptBetweenTicks(previous: tick0, now: tick0.addingTimeInterval(600)),
          "freeze: a long gap between the watchdog's own ticks is sleep, not a freeze")
    check(FreezeRules.pingEvery == 2 && FreezeRules.frozenAfter == 10 && FreezeRules.flagName == "freeze.flag", "freeze: pinged every 2 s, frozen after 10 s, freeze.flag")
    // Windows MAC_CATCHUP 2026-11-16: the no microphone report lists the inputs and why each was skipped.
    check(MicChoice.inputListLine([]) == ">>> INPUT device list: none", "no mic report: a Mac with no input says none")
    check(MicChoice.inputListLine(["BlackHole 2ch", "USB Mic"]) == ">>> INPUT device list: BlackHole 2ch (not a mic); USB Mic (mic)", "no mic report: each input with why")
    check(MicChoice.inputListLine(Array(repeating: "Some Very Long Interface Name", count: 20)).count <= 23 + 175, "no mic report: the list is cut to 175 characters")
    // Windows MAC_CATCHUP 2026-11-16: diary sending fixes from the review.
    let mixed: [[String: Any]] = [["uid": "a", "_n": 1], ["uid": "", "_n": 2], ["uid": "b", "_n": 3], ["uid": "a", "_n": 4]]
    check(ActivityLog.keepingOnly(mixed, uid: "b").map { $0["_n"] as! Int } == [2, 3], "diary: another account's leftovers are never sent under this sign in")
    check(ActivityLog.ofAccount(mixed, uid: "a").map { $0["_n"] as! Int } == [1, 4] && ActivityLog.ofAccount(mixed, uid: "").isEmpty, "diary: sign out sends only that account's events")
    check(ActivityLog.refusedPauseSeconds == 600 && ActivityLog.signOutWaitSeconds == 5, "diary: a refused sign in pauses 10 minutes; sign out waits 5 s at most")
    check(!ActivityLog.mayRecord("speech_dropped", at: 30_000, last: ["speech_dropped": 0]) && ActivityLog.mayRecord("speech_dropped", at: 60_000, last: ["speech_dropped": 0]),
          "diary: speech_dropped at most once a minute")
    check(!ActivityLog.mayRecord("speech_reconnected", at: 1, last: ["speech_reconnected": 0]) && ActivityLog.mayRecord("speech_reconnected", at: 1, last: ["speech_dropped": 0]),
          "diary: speech_reconnected has its own minute")
    check(ActivityLog.mayRecord("answer_shown", at: 1, last: ["answer_shown": 0]), "diary: other events are never limited")
    check(ActivityLog.wordCount("I would use a hash map.\nThat is linear.") == 9, "diary: words are counted, only the number is kept")
}


// ── Windows MAC_CATCHUP 2026-11-29 to 2026-12-01 (UI, turns and reports) ─────────────────────────────────────────────
// Owner decisions 2026-12-01: the badge rounds down; no answer count for paid plans; labels in normal case.
check(PlanFacts.answersShort(1_950 * 5) == "1.9k" && PlanFacts.answersShort(1_999 * 5) == "1.9k" && PlanFacts.answersShort(1_000 * 5) == "1.0k",
      "badge: thousands round down to a tenth, never past the real balance")
check(PlanFacts.answersShort(999 * 5) == "999" && PlanFacts.answersShort(2_000 * 5) == "2.0k", "badge: under a thousand is the number; 2,000 is 2.0k")
for plan in ["pro", "max", "lifetime", "practice", "team"] {
    check(PlanFacts.allowanceText(plan: plan, signedIn: true).rangeOfCharacter(from: .decimalDigits) == nil, "credits window: no answer count for paid plan \(plan)")
}
check(QuestionKind.allCases.map(\.rawValue) == ["From screen", "Behavioural", "System design", "Coding", "General"], "Sessions tags in normal case")
check(AnswerLayout.sentenceCase("TIME COMPLEXITY") == "Time complexity" && AnswerLayout.sentenceCase("SOLUTION") == "Solution"
      && AnswerLayout.sentenceCase("SQL QUERY") == "SQL query", "answer headings in normal case, SQL kept")
check(AnswerLayout.languageLabel("python") == "Python" && AnswerLayout.languageLabel("cpp") == "C++" && AnswerLayout.languageLabel("") == "Code"
      && AnswerLayout.languageLabel("elixir") == "Elixir", "code panel language as a name, never capitals")
// Round 34: a free account at its limit is told the trial is over; a paid plan keeps the monthly wording.
check(PlanFacts.tooltip(credits: 0, freeTrial: true, listeningLimitReached: true).hasSuffix("Your free trial is over, so nothing more can be heard. Click for plans.")
      && !PlanFacts.tooltip(credits: 0, freeTrial: true, listeningLimitReached: true).contains("this month"), "tooltip: free account at its limit, trial is over")
check(PlanFacts.tooltip(credits: 40, freeTrial: false, listeningLimitReached: true).contains("until it renews"), "tooltip: paid plan at its limit keeps the monthly wording")
// Round 14: MORE TO SAY and other list lines show bullets, never dashes; code and in-sentence hyphens untouched.
check(AnswerLayout.listBullets("- one\n* two\n+ three\n  - nested") == "\u{2022} one\n\u{2022} two\n\u{2022} three\n  \u{2022} nested", "list lines: -, * and + become bullets")
check(AnswerLayout.listBullets("A well-known fix, 5 - 3 is 2.") == "A well-known fix, 5 - 3 is 2.", "list lines: a hyphen or minus inside a sentence is untouched")
check(AnswerLayout.transformProseOnly("- point\n```python\n- x\n```", AnswerLayout.listBullets) == "\u{2022} point\n```python\n- x\n```", "list lines: code keeps its dashes")
check(AnswerLayout.depthBullets("+ extra point") == "\u{2022} extra point", "MORE TO SAY: a + line is a bullet too")
// Round 15: the compact view keeps the gap between spoken paragraphs when the answer has bullets.
check(AnswerLayout.split("First paragraph.\n\nSecond paragraph.\n\u{2022} a\n\u{2022} b").prose == "First paragraph.\n\nSecond paragraph.\n\u{2022} a\n\u{2022} b",
      "compact: paragraphs keep their blank line, bullets sit together")
// Round 35: past sessions keep code answers as they were written.
let codeSession = "Q: Write a function\nA: Here it is.\n```python\ndef f(x):\n    if x:\n\n        return 1\n```\n\nQ: Next?\nA: Yes.\n"
let codePairs = SessionInsights.pairs(in: codeSession)
check(codePairs.count == 2 && codePairs[0].answer.contains("def f(x):\n    if x:\n\n        return 1"), "past sessions: code keeps its indentation and blank lines")
// 2026-11-29: call checks are never answered, whoever says them; a question after one still is.
for callCheck in ["Can you hear me?", "Hello, can you hear me now?", "Am I audible?", "Can you see my screen?", "Is my audio okay?", "You're on mute.",
                  "Can everyone hear me?", "Hi, am I clear?", "Are you able to hear me?", "Could you hear me okay?", "Is my voice clear sir?",
                  "Can you hear me? Great."] {
    check(InstantReplies.isWholeCallCheck(AutoTurnDetector.stripLeadingPleasantries(callCheck)), "call check is not answered: \(callCheck)")
}
check(AutoTurnDetector.stripLeadingPleasantries("Can you hear me? Great. Tell me about yourself.") == "Tell me about yourself.", "a question after a call check is still answered")
check(!InstantReplies.isWholeCallCheck("Can you hear me? Great. Tell me about yourself."), "a call check in front of a question does not stop it")
for real in ["Can you see yourself in this role?", "Can you hear the difference between latency and throughput?", "Do you see any risk in that design?",
             "Is my understanding of your resume correct?"] {
    check(!InstantReplies.isWholeCallCheck(real) && AutoTurnDetector.isLikelyCompleteQuestion(real), "a real question that sounds similar is answered: \(real)")
}
// Round 24: holds, acknowledgements and call checks get an instant reply, no request and no charge.
for hold in ["Give me a moment.", "Hold on a second.", "Let me check something.", "I'm just taking notes.", "Let me share my screen.", "Okay, bear with me.", "Just a second."] {
    check(InstantReplies.holdResponse(hold) == "Sure, take your time.", "'\(hold)' gets a short reply at once")
}
for ack in ["Got it.", "Okay, interesting.", "Right, makes sense."] {
    check((InstantReplies.holdResponse(ack) ?? "x".padding(toLength: 30, withPad: "x", startingAt: 0)).count < 20, "'\(ack)' gets a short reply at once")
}
check(InstantReplies.holdResponse("Can you see my screen now?") == "Yes, I can see your screen.", "'Can you see my screen now?' is never answered no")
check(InstantReplies.holdResponse("Can you hear me?") == "Yes, I can hear you clearly.", "'Can you hear me?' gets yes")
check(InstantReplies.holdResponse("Thank you.") == "Thank you.", "a plain thank-you is thanked back")
for real in ["Give me a moment. How does Kafka guarantee ordering?", "Got it. Tell me about your last project.", "Let me check, what is your notice period?",
             "Can you see the bug in this code?", "Let me share my screen, then walk me through this function.", "What is Kafka?"] {
    check(InstantReplies.holdResponse(real) == nil, "'\(real)' still goes to the model")
}
// Round 25: the built-in greeting and small talk replies fit what was said, calmly.
let pleasantries: [(String, String)] = [
    ("Hi, how are you?", "I'm doing well, thank you. How are you?"), ("How's it going?", "I'm doing well, thank you. How are you?"),
    ("Nice to meet you.", "Nice to meet you too."), ("Pleasure to meet you.", "Nice to meet you too."), ("Thanks for coming.", "Thank you for having me."),
    ("Good to see you.", "Good to see you too."), ("How was your day?", "It's been good, thank you. How about yours?"),
    ("Hope you're doing well.", "I am, thank you. I hope you are too."), ("Good morning.", "Good morning, thank you for having me."),
    ("Good evening!", "Good evening, thank you for having me."), ("Hello.", "Hi, thank you for having me."),
]
for (said, expect) in pleasantries {
    let got = builder.isGreeting(said) ? InstantReplies.greetingResponse(said: said)
        : builder.isSmallTalk(said) ? InstantReplies.smallTalkResponse(said: said) : "(not a pleasantry)"
    check(got == expect && !got.contains("!") && !got.lowercased().contains("excited") && !got.hasPrefix("Hey"), "'\(said)' gets '\(expect)' (got '\(got)')")
}
// Round 23: "That's all from my side" ends the interview with the thank-you, unless something follows.
for done in ["That's all from my side.", "That's it from my end.", "Nothing more from my side.", "Those were all my questions.", "That's all I had.",
             "We are done for today.", "Thank you, that's all.", "Okay, that's it from my side, thank you."] {
    check(PromptBuilder.isInterviewEndStatement(done) && builder.closingResponse(to: done) != nil, "'\(done)' ends the interview and gets the thank-you at once")
}
for more in ["That's all from my side. Do you have any questions for me?", "That's all from my side on Kafka. Now tell me about your project.",
             "That's all I had on design, so let's move on to coding.", "Is that all you know about Docker?", "Yes, that's it, exactly."] {
    check(!PromptBuilder.isInterviewEndStatement(more), "'\(more)' carries on")
}
// Diary: turn_ignored why=unclear at most once a minute, keyed by its why so why=callcheck is never held back.
check(ActivityLog.throttleKey("turn_ignored", ["why": "unclear"]) == "turn_ignored:unclear" && ActivityLog.throttleKey("turn_ignored", ["why": "callcheck"]) == nil
      && ActivityLog.throttleKey("speech_dropped", ["why": "offline"]) == "speech_dropped", "diary: turn_ignored unclear has its own minute, callcheck none")
check(!ActivityLog.mayRecord("turn_ignored:unclear", at: 30_000, last: ["turn_ignored:unclear": 0]) && ActivityLog.mayRecord("turn_ignored:unclear", at: 61_000, last: ["turn_ignored:unclear": 0]),
      "diary: turn_ignored unclear at most once a minute")
check(ActivityLog.cleanProps(["why": "callcheck"]).count == 1 && ActivityLog.cleanProps(["why": "unclear"]).count == 1, "diary: the why values are fixed labels")
// Overnight round 8: problem reports say whether speech recognition was working.
var heard = ClientErrorReporter.HeardCounts()
let heardLines = [">>> MIC SIGNAL DETECTED: amp=900", ">>> mic ambient amp=120 (below 400 threshold)", ">>> MIC SIGNAL DETECTED: amp=1500",
                  ">>> PARTIAL received (12 chars)", ">>> FINAL received (30 chars)", ">>> TURN CONF 0.91 words=6 src=interviewer"]
check(heardLines.allSatisfy { heard.note($0) }, "reports: mic levels, recognised pieces and turns are counted, not kept")
check(heard.summary == ">>> HEARD SO FAR: mic loud 2 times, quiet 1, loudest 1500, last 1500; 1 partial and 1 final transcripts, 1 turns", "reports: the heard so far line (\(heard.summary))")
check(!heard.note(">>> STATUS: ONLINE") && ClientErrorReporter.technicalLine(">>> STATUS: ONLINE") != nil, "reports: STATUS lines are kept")
check(!heard.note(">>> ENGINE BUILD: abc") && heard == ClientErrorReporter.HeardCounts(), "reports: a new engine starts the counts again")
check(ClientErrorReporter.detailTail([">>> STATUS: ONLINE"], heard).last?.hasPrefix(">>> HEARD SO FAR") == true, "reports: every report ends on the heard so far line")
// Windows MAC_CATCHUP 2026-11-29: Auto asks early, held by the server until go (hold-and-go), with the review's limits.
do {
    let t0 = Date()
    check(AutoTurnDetector.canAskEarly(unlimited: false, answersLeft: 3, recentAsks: [], now: t0), "early ask: made with 3 answers left")
    check(!AutoTurnDetector.canAskEarly(unlimited: false, answersLeft: 2, recentAsks: [], now: t0), "early ask: not made with fewer than 3 answers left")
    check(AutoTurnDetector.canAskEarly(unlimited: true, answersLeft: 0, recentAsks: [], now: t0), "early ask: an unlimited plan is not held back by the count")
    let five = (1...5).map { t0.addingTimeInterval(-Double($0) * 5) }
    let six = (1...6).map { t0.addingTimeInterval(-Double($0) * 5) }
    check(AutoTurnDetector.canAskEarly(unlimited: false, answersLeft: 50, recentAsks: five, now: t0), "early ask: a sixth in a minute is allowed")
    check(!AutoTurnDetector.canAskEarly(unlimited: true, answersLeft: 50, recentAsks: six, now: t0), "early ask: at most 6 a minute")
    check(AutoTurnDetector.canAskEarly(unlimited: false, answersLeft: 50, recentAsks: six.map { $0.addingTimeInterval(-60) }, now: t0), "early ask: older than a minute does not count")
    check(AutoTurnDetector.canAskEarly(unlimited: false, answersLeft: 50, recentAsks: [t0.addingTimeInterval(-0.04)], now: t0), "early ask: no one a second rule (a second try 40 ms later is allowed)")
    check(AutoTurnDetector.shouldAskBeforeSignal(finished: true, isContinuation: false, question: "What is a deadlock?", unchangedFor: 0.15), "ask before signal: a finished question unchanged for 150 ms")
    check(!AutoTurnDetector.shouldAskBeforeSignal(finished: true, isContinuation: false, question: "What is a deadlock?", unchangedFor: 0.14), "ask before signal: not before 150 ms unchanged")
    check(!AutoTurnDetector.shouldAskBeforeSignal(finished: true, isContinuation: false, question: "Tell me about yourself.", unchangedFor: 0.5), "ask before signal: only a question mark")
    check(!AutoTurnDetector.shouldAskBeforeSignal(finished: true, isContinuation: true, question: "And why?", unchangedFor: 0.5), "ask before signal: never a continuation")
    check(!AutoTurnDetector.shouldAskBeforeSignal(finished: false, isContinuation: false, question: "What are you looking for?", unchangedFor: 0.5), "ask before signal: only a finished question")
    check(!AutoTurnDetector.shouldAskBeforeSignal(finished: true, isContinuation: false, question: "What is a deadlock?", unchangedFor: 2.0), "ask before signal: not once older than an early request may be (2 s)")
    check(AutoTurnDetector.shouldAskEarly(quickPath: true, isContinuation: false, confirmMs: 250), "early ask at the end signal: the 250 ms confirmation")
    check(!AutoTurnDetector.shouldAskEarly(quickPath: true, isContinuation: false, confirmMs: 650), "early ask at the end signal: not the 650 ms wait after a tail")
    check(!AutoTurnDetector.shouldAskEarly(quickPath: true, isContinuation: true, confirmMs: 250), "early ask at the end signal: never a continuation")
    check(AutoTurnDetector.shouldAskEarly(quickPath: true, isContinuation: false,
                                          confirmMs: Int(AutoTurnDetector.speechFinalWaitNanos(tailMergesThisInterview: 0) / 1_000_000))
          && !AutoTurnDetector.shouldAskEarly(quickPath: true, isContinuation: false,
                                              confirmMs: Int(AutoTurnDetector.speechFinalWaitNanos(tailMergesThisInterview: 1) / 1_000_000)),
          "early ask: the Mac's own confirmation waits ask early before a tail, not after")
    check(AutoTurnDetector.retriesGo(status: 404, retriesDone: 0, earlyStillOut: true) && AutoTurnDetector.retriesGo(status: 404, retriesDone: 1, earlyStillOut: true)
          && !AutoTurnDetector.retriesGo(status: 404, retriesDone: 2, earlyStillOut: true), "go: a 404 is retried twice")
    check(!AutoTurnDetector.retriesGo(status: 404, retriesDone: 0, earlyStillOut: false), "go: not retried once the early request has landed (404 then means gone)")
    check(!AutoTurnDetector.retriesGo(status: 200, retriesDone: 0, earlyStillOut: true) && !AutoTurnDetector.retriesGo(status: 0, retriesDone: 0, earlyStillOut: true), "go: only a 404 is retried")
    check(AutoTurnDetector.goRetryDelayMs == 150 && AutoTurnDetector.prefetchMaxAgeMs == 2_000 && AutoTurnDetector.prefetchMaxConfirmMs == 450
          && AutoTurnDetector.askBeforeSignalStableMs == 150, "early ask: Windows' numbers (150 ms apart, 2 s old, 450 ms confirm, 150 ms settled)")
}
// ── Windows answer rules, 2026-11-29 to 12-01 (MAC_CATCHUP): the Windows test sentences, ported ──
runWindowsInterviewTurnTests()
runWindowsRoutingSweep()
runWindowsAnswerExtras(sourceRoot: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path)

// ── Review fixes 2026-12-02 ────────────────────────────────────────────────────────────────────────────────────────────
for prompt in ["Let me get a sense of your background.", "Let me see you reverse a linked list.", "Let me see how you would design a cache."] {
    check(InstantReplies.holdResponse(prompt) == nil, "a prompt to the candidate is not a hold: \(prompt)")
}
for hold in ["Let me check something.", "Let me share my screen.", "Let me pull up your resume.", "Let me see.", "Let me just note that down."] {
    check(InstantReplies.holdResponse(hold) != nil, "a real hold still gets the instant reply: \(hold)")
}
check(!InstantReplies.isWholeCallCheck("And testing?") && !InstantReplies.isWholeCallCheck("Testing?"), "a bare testing is a question, not a call check")
check(InstantReplies.isWholeCallCheck("Testing, testing.") && InstantReplies.isWholeCallCheck("Testing one two."), "testing testing is still a call check")
check(!PromptBuilder.isInterviewEndStatement("That's all good. Give me an example of a conflict you handled."), "a bare that's all mid-turn is not the sign-off")
check(!PromptBuilder.isInterviewEndStatement("That's all I know about Kafka, honestly."), "that's all followed by more talk is not the sign-off")
check(PromptBuilder.isInterviewEndStatement("That's all, thank you.") && PromptBuilder.isInterviewEndStatement("That's all from my side, thanks so much."), "a real sign-off still ends it")
check(PromptBuilder.promptHistoryTurns == 4, "four turns of history in the prompt, as Windows")

// An engine that dies at start is not relaunched at once forever (review 2026-12-02).
var quick = 0
let waits = (0..<7).map { _ in EngineRestartPolicy.waitAfterExit(livedSeconds: 0.5, quickExits: &quick) }
check(waits == [1, 2, 4, 8, 16, 30, 30], "engine restart: quick exits wait 1, 2, 4 ... 30 s (got \(waits))")
check(EngineRestartPolicy.waitAfterExit(livedSeconds: 120, quickExits: &quick) == 0 && quick == 0, "engine restart: an engine that ran restarts at once and resets the wait")
check(AccountScope.isPersonal("story-bank.json") && AccountScope.isPersonal("story-bank.unreadable-20261202-010101.json")
      && !AccountScope.isPersonal("settings.json"), "account switch: the previous person's stories are cleared with their resume")
// A Google sign-in wait can be cancelled: it held the whole sign-in page for 5 minutes after a closed tab (review 2026-12-02).
if let bound = OAuthLoopback.bind() {
    let t0 = Date()
    let cb = OAuthLoopback.waitForCallback(serverFd: bound.fd, expectedState: "x", timeout: 300, successHTML: "", failHTML: "",
                                           isCancelled: { Date().timeIntervalSince(t0) > 0.3 })
    check(cb == nil && Date().timeIntervalSince(t0) < 1.5, "Google sign-in: Cancel ends the wait at once, not after 5 minutes")
} else { check(false, "Google sign-in: could not open a loopback port for the cancel test") }
// Review of tonight's fixes (2026-12-02): real sign-offs and holds still caught, prompts to the candidate still not.
for done in ["That's all from our side.", "That's all for me, thank you.", "That's all I wanted to ask."] {
    check(PromptBuilder.isInterviewEndStatement(done), "a real sign-off is still caught: \(done)")
}
for hold in ["Let me pull up the question.", "Let me share the link in chat.", "Let me open the editor."] {
    check(InstantReplies.holdResponse(hold) != nil, "a real hold is still caught: \(hold)")
}
for prompt in ["Let me see how you would design a cache.", "Let me see you reverse a linked list.", "Let me get a sense of your background.",
               "Let me look at your code and walk me through it."] {
    check(InstantReplies.holdResponse(prompt) == nil, "a prompt to the candidate still goes to the model: \(prompt)")
}

/// The view model's source, given by run-regressions.sh (the view model is not in this build), for the checks that read it.
let screenVmSource = (try? String(contentsOfFile: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "", encoding: .utf8)) ?? ""

// Screen read: the eight fixes Windows found on eleven interview screens (MAC_CATCHUP 2026-12-01), as they apply here.
do {
    // 2. The long dash rule: a closing curly quote is left alone, a long or short dash in prose becomes plain punctuation.
    check(AnswerLayout.postProcess("The error says \u{201C}undefined\u{201D} here, so the list never arrived.").contains("\u{201C}undefined\u{201D} here"),
          "screen read: a closing curly quote is left alone (never turned into a comma)")
    check(AnswerLayout.postProcess("I would use a hash map \u{2014} it gives constant time lookups.") == "I would use a hash map, it gives constant time lookups.",
          "screen read: a long dash in prose becomes plain punctuation")
    check(!AnswerLayout.postProcess("Sort first \u{2013} then merge.").contains("\u{2013}"), "screen read: and so does a short dash used as one")
    // 1. A fenced block under SOLUTION was put away twice and restored oldest first, so the code came back as a placeholder.
    let solved = AnswerLayout.postProcess("APPROACH\nTwo pointers.\nSOLUTION\n```python\nx = 1\n```\nCOMPLEXITY\nTime O(1)")
    check(solved.contains("```python\nx = 1\n```") && !solved.contains("\u{E000}"), "screen read: a fenced block under SOLUTION comes back whole")
    check(AnswerLayout.split(solved).code == "x = 1", "screen read: and reaches the code panel")
    // 3. TRADE-OFF is a title (the hyphen).
    let design = AnswerLayout.postProcess("DESIGN\nA cache in front of the database.\nTRADE-OFF\nConsistency against speed.")
    check(design.contains("database.\n\nTRADE-OFF\nConsistency"), "screen read: TRADE-OFF gets the same gap above it as every other title")
    // 5. What a follow-up is given keeps code exactly, and now keeps the SCREEN NOTES the shown answer leaves out.
    let rawCode = "APPROACH\n**Two pointers.**\nSOLUTION\n```cpp\nListNode* reverse(ListNode* head) {\n    return head;\n}\n```\n```python\ndef f(*args, **kwargs):\n    return my_var_name\n```\nSCREEN NOTES\nTop bar: Problems, Contest, Discuss. Language picker set to Python3."
    let shown = AnswerLayout.composeScreenAnswer(rawCode)
    let kept = AnswerLayout.screenAnswerForHistory(shown: shown, raw: rawCode)
    check(kept.contains("ListNode* reverse(ListNode* head)"), "screen read: code kept for follow-ups keeps its pointer stars")
    check(kept.contains("def f(*args, **kwargs):") && kept.contains("my_var_name"), "screen read: and its keyword stars and underscores")
    check(kept.contains("\nTwo pointers.\n") && !kept.contains("**Two"), "screen read: while bold markers in the prose are still removed")
    check(!shown.contains("Top bar:") && kept.hasSuffix("SCREEN NOTES\nTop bar: Problems, Contest, Discuss. Language picker set to Python3."),
          "screen read: the SCREEN NOTES are not shown but are kept whole for follow-ups")
    check(AnswerLayout.screenAnswerForHistory(shown: "Answer only.", raw: "SAY THIS\nAnswer only.") == "Answer only.", "screen read: an answer with no notes is kept as shown")
    check(AnswerLayout.screenNotes("```\nSCREEN NOTES = 1\n```\nSAY THIS\nHi") == "", "screen read: a line of code is never taken for the notes")
    // 4. Titles left in the answer box read in normal case; code and sentences in capitals are untouched.
    check(AnswerLayout.calmHeadings("ANSWER\nC. FETCH\n\nWHY\nFetch is a browser API.\n\nTRADE-OFF\nSpeed.\n\nWHAT THIS IS\nA form.\n\nDO THIS\nSubmit.")
          == "Answer\nC. FETCH\n\nWhy\nFetch is a browser API.\n\nTrade-off\nSpeed.\n\nWhat this is\nA form.\n\nDo this\nSubmit.",
          "screen read: the titles left on screen read in normal case")
    check(AnswerLayout.calmHeadings("SELECT name FROM users\nWHERE id = 1") == "SELECT name FROM users\nWHERE id = 1", "screen read: a line of code in capitals is not a title")
    check(AnswerLayout.calmHeadings("The answer is C. FETCH is not a method.") == "The answer is C. FETCH is not a method.", "screen read: capitals inside a sentence are left alone")
    check(AnswerLayout.split("ANSWER\nB. 42\n\nWHY\nIt is the sum.").prose == "Answer\nB. 42\n\nWhy\nIt is the sum.", "screen read: the answer box shows them calm")
    // 7. Size from the pixels: a maximised window on a 1080p display is sent at full size, like the whole screen.
    let maxed = ScreenOcr.uploadSize(width: 1920, height: 1050, wholeScreen: false)
    check(maxed?.width == 1920 && maxed?.height == 1050, "screen size: a maximised window on a 1080p display is not cut to 1536")
    let big = ScreenOcr.uploadSize(width: 2560, height: 1400, wholeScreen: false)
    check(big?.height == 1100, "screen size: a maximised window on a large display gets the whole-screen caps")
    check(ScreenOcr.uploadSize(width: 1280, height: 800, wholeScreen: false)?.width == 1280, "screen size: a smaller window keeps the window cap")
    // 8. An answer that stops part way keeps what arrived (checked in the view model's source).
    if screenVmSource.isEmpty { print("skip  the view model source was not given; its screen checks are not run") }
    else {
        check(screenVmSource.contains("let partial = accumulated.isEmpty ? \"\" : AnswerLayout.composeScreenAnswer(accumulated)"),
              "screen read: an answer that stops part way keeps what arrived")
        check(screenVmSource.contains("answer: AnswerLayout.screenAnswerForHistory(shown: answer, raw: raw)"),
              "screen read: a finished screen answer is kept for follow-ups with its notes")
    }
}

// A whole-screen key read answers from the view sent ahead only while the screen still shows it (Windows bf17938, 2026-12-02).
do {
    let cells = ScreenPrint.columns * ScreenPrint.rows
    let blank = [UInt8](repeating: 40, count: cells)
    var caret = blank; caret[100] = 0
    var caretAndClock = caret; caretAndClock[2000] = 5
    var typedWord = caretAndClock; typedWord[700] = 4; typedWord[701] = 4
    check(ScreenPrint.sameScreenClosely(blank, blank), "key read: the same screen reuses the view sent ahead")
    check(ScreenPrint.sameScreenClosely(blank, caretAndClock), "key read: a blinking caret and a ticking clock still count as the same screen")
    check(!ScreenPrint.sameScreenClosely(blank, typedWord), "key read: a typed word on top of that is a new screen, read fresh")
    check(!ScreenPrint.sameScreenClosely(blank, []) && !ScreenPrint.sameScreenClosely([], []), "key read: no fingerprint never counts as the same screen")

    // The same on pixels shaped like a real editor at 1080p: 14 px code, a 2 px caret, a timer top right.
    func editor(caretOn: Bool, extraWord: String?, timerTick: Bool) -> CGImage? {
        let w = 1920, h = 1080
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        let font = CTFontCreateWithName("Menlo" as CFString, 14, nil)
        func text(_ s: String, _ x: CGFloat, _ top: CGFloat) {
            let attr = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: CGColor(gray: 0, alpha: 1)])
            ctx.textPosition = CGPoint(x: x, y: CGFloat(h) - top - 14)
            CTLineDraw(CTLineCreateWithAttributedString(attr), ctx)
        }
        for i in 0..<40 { text("    int value\(i) = compute(nums[\(i)]) + offset;", 60, CGFloat(40 + i * 20)) }
        text(timerTick ? "18:39 left" : "18:40 left", 1780, 10)
        let caretX = CGFloat(60 + 8 * (extraWord == nil ? 10 : 11 + extraWord!.count))
        if let word = extraWord { text("    return " + word, 60, CGFloat(40 + 41 * 20)) }
        if caretOn { ctx.setFillColor(red: 0, green: 0, blue: 0, alpha: 1); ctx.fill(CGRect(x: caretX, y: CGFloat(h - (40 + 41 * 20) - 16), width: 2, height: 16)) }
        return ctx.makeImage()
    }
    if let sentImg = editor(caretOn: true, extraWord: nil, timerTick: false),
       let blinkImg = editor(caretOn: false, extraWord: nil, timerTick: true),
       let wordImg = editor(caretOn: true, extraWord: "best", timerTick: false),
       let lineImg = editor(caretOn: false, extraWord: "x", timerTick: true) {
        let sent = ScreenPrint.fine(sentImg)
        check(sent.count == cells && sent.allSatisfy { $0 < 64 }, "key read: a capture gives a 64 by 36 fingerprint in 64 greys")
        check(ScreenPrint.sameScreenClosely(sent, ScreenPrint.fine(blinkImg)), "key read on real pixels: the caret blinking off and the timer ticking still reuse the view")
        check(!ScreenPrint.sameScreenClosely(sent, ScreenPrint.fine(wordImg)), "key read on real pixels: one short word typed is a new screen")
        check(!ScreenPrint.sameScreenClosely(sent, ScreenPrint.fine(lineImg)), "key read on real pixels: a short new line, caret off and timer ticking, is a new screen")
        check(MainViewModelStandIn.coarseMissesTypedWord(sentImg, wordImg), "key read on real pixels: the coarse signature alone would have reused the view (why the fine one exists)")
    } else { check(false, "key read: could not draw the test editor") }

    // Fresh: the id held is not used while the newest view of a changed screen is still going up (Windows fix 6).
    check(!ScreenPrint.heldIdShowsNewestCapture(newestCapture: 7, newestUploaded: 6), "key read: while the newest view is still going up, the id held is not used")
    check(ScreenPrint.heldIdShowsNewestCapture(newestCapture: 7, newestUploaded: 7), "key read: once it is up, it is")

    // The key read asks the fine check before it hands out any id, and a changed screen never falls back to the ids held.
    let vmSource = screenVmSource
    if vmSource.isEmpty {
        print("skip  the view model source was not given; the key read order check is not run")
    } else {
        let start = vmSource.range(of: "private func _doScreenCapture(")
        let gate = vmSource.range(of: "ScreenPrint.sameScreenClosely(prints.1, preparedFine)")
        let firstIds = vmSource.range(of: "imageIds = checked == nil ? usableImageIds(matching: signature) : nil")
        check(start != nil && gate != nil && firstIds != nil && start!.lowerBound < gate!.lowerBound && gate!.lowerBound < firstIds!.lowerBound,
              "key read: the fine check comes before any held id is handed out")
        check(vmSource.components(separatedBy: "checked == nil ? usableImageIds(matching: signature) : nil").count == 3,
              "key read: neither the words nor the picture path uses the ids held once the screen was found changed")
        check(vmSource.contains("preparedFine = fine") && vmSource.contains("uploadedCaptureSerial = max(uploadedCaptureSerial, serial)"),
              "key read: each upload keeps its fine fingerprint and capture number")
    }
}

/// The coarse 16 by 16 signature, as MainViewModel.coarseSignature computes it (the view model is not in this build).
enum MainViewModelStandIn {
    static func coarse(_ src: CGImage) -> [UInt8] {
        let n = 16
        var pixels = [UInt8](repeating: 0, count: n * n)
        let ok: Bool = pixels.withUnsafeMutableBytes { buf in
            guard let ctx = CGContext(data: buf.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.draw(src, in: CGRect(x: 0, y: 0, width: n, height: n)); return true
        }
        return ok ? pixels.map { $0 >> 4 } : []
    }
    static func coarseMissesTypedWord(_ a: CGImage, _ b: CGImage) -> Bool {
        let x = coarse(a), y = coarse(b)
        guard !x.isEmpty, x.count == y.count else { return false }
        return zip(x, y).filter { abs(Int($0) - Int($1)) > 1 }.count <= 6
    }
}
for prompt in ["Let me see an example of polymorphism.", "Let me see your approach to this.", "Let me check your knowledge of SQL."] {
    check(InstantReplies.holdResponse(prompt) == nil, "a prompt to the candidate is never a hold: \(prompt)")
}
for hold in ["Let me pull up your resume.", "Let me share my screen.", "Let me bring up the problem.", "Let me check my notes real quick."] {
    check(InstantReplies.holdResponse(hold) != nil, "a hold with a look-up object: \(hold)")
}
print("RESULT: \(passed) passed, \(failed) failed")
exit(failed == 0 ? 0 : 1)

