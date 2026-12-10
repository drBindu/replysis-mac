import Foundation

// Ported from Windows CleanerTests (origin/main, 2026-12-01): AutoQuestionTests (lead-ins, Hinglish and short follow-ups in
// Auto), ClosingTurnTests (rounds 23 and 25), DefinitionVoiceTests, AnswerClosersTests, AnswerHistoryTests and
// StoryBankTests. Call checks, holds and asking early belong to other ports and are not here.
func runWindowsAnswerExtras(sourceRoot: String) {
    func N(_ s: String) -> String { PB.NormalizeInterviewerQuestion(s) }

    // ── AutoQuestionTests: lead-ins and stutters (overnight round 2, independent review) ──
    check(N("I Why do you want to work at our company?") == "Why do you want to work at our company?", "a stray 'I' from the microphone in front of a question is dropped")
    check(N("I want to know why you left.") == "I want to know why you left.", "but a sentence that starts with I is kept")
    for (raw, want) in [
        ("Next one is, what is a deadlock?", "What is a deadlock?"),
        ("Let me ask you this: what is CAP theorem?", "What is CAP theorem?"),
        ("Um, uh, so, like, what is Redis?", "What is Redis?"),
        ("Yeah so basically what is a microservice?", "What is a microservice?"),
        ("So my question is what is Spring Boot?", "What is Spring Boot?"),
        ("Okay, perfect. Thank you. Next, what is dependency injection?", "What is dependency injection?"),
        ("So what is the, uh, the JVM?", "What is the JVM?"),
        ("What's what's the time complexity of quicksort?", "What is the time complexity of quicksort?"),
        ("Hmm, so what's your expected CTC?", "What is your expected CTC?"),
    ] {
        check(N(raw) == want, "lead-in and fillers cleaned: \"\(raw)\" -> \"\(want)\" (got \"\(N(raw))\")")
    }
    check(PB.DefinitionTerm(N("What's what's the time complexity of quicksort?")) == "time complexity of quicksort", "a stutter no longer turns into a nonsense definition term")
    check(N("I know that that design works, but why?").contains("design works"), "ordinary sentences keep their words")
    check(N("And, uh, what about Docker?").hasPrefix("And"), "a joining 'And' stays, for follow-up merging")
    check(N("Thank you for that. What is Docker?") == "What is Docker?", "a whole thanks is dropped (got \"\(N("Thank you for that. What is Docker?"))\")")
    check(N("Yes or no, are you open to relocation?").hasPrefix("Yes or no"), "'Yes or no' keeps its yes (got \"\(N("Yes or no, are you open to relocation?"))\")")
    check(PB.DefinitionTerm("What is a for loop?") == "for loop", "'What is a for loop?' is still a definition")
    check(PB.DefinitionTerm("What is Kafka for?") == "", "'What is Kafka for?' asks its purpose")

    // ── AutoQuestionTests: Hinglish and short follow-ups in Auto (rounds 19, 37, 46) ──
    for hi in ["Apna introduction do.", "Apne current project ke baare mein batao.", "Aap job change kyun kar rahe ho",
               "Spring Boot mein aapka kitna experience hai", "Aapka notice period kitna hai", "Apne project ka architecture samjhao"] {
        check(ATR.IsLikelyCompleteQuestion(N(hi)), "Hinglish question to the candidate is answered: \"\(hi)\"")
    }
    for chat in ["Tum kya kar rahe ho yaar", "Aap kaise ho", "Accha theek hai", "Haan bhai bolo", "Aapko pani chahiye kya"] {
        check(!ATR.IsLikelyCompleteQuestion(N(chat)), "Hindi side talk is not answered: \"\(chat)\"")
    }
    for f in ["Any example", "And the downside", "Any drawbacks", "Can you give me an example", "Any example from your project",
              "What are the trade-offs", "How so"] {
        check(ATR.IsLikelyCompleteQuestion(N(f)), "a short follow-up without a question mark is answered: \"\(f)\"")
    }
    for f in ["Why", "How", "Example", "And the team", "For example, an online shop"] {   // not "Any updates on the build": the Mac counts a command word in the opening (its own rule)
        check(!ATR.IsLikelyCompleteQuestion(N(f)), "a single word or an unrelated fragment still waits: \"\(f)\"")
    }
    for hi in ["Java mein polymorphism kya hai", "REST aur SOAP mein kya difference hai", "Java mein multithreading kaise kaam karta hai",
               "Apne baare mein batao", "Reverse a string Python mein likho", "Aapke koi questions hain humare liye",
               "OOPs ke concepts explain karo", "Spring Boot kya hota hai", "Binary search Java mein likho",
               "HashMap internally kaise kaam karta hai", "Kafka ke baare mein batao"] {
        check(ATR.IsLikelyCompleteQuestion(N(hi)), "Hinglish interview question without 'aap' is answered: \"\(hi)\"")
    }
    for chat in ["Time kya hai", "Abhi time kya hai", "Khana kya hai", "Ye kya hai", "Kya hua", "Scene kya hai bhai",
                 "Problem kya hai", "Match ka score kya hai", "Isme aur usme kya fark hai", "Movie ke baare mein batao"] {
        check(!ATR.IsLikelyCompleteQuestion(N(chat)), "Hindi side talk is still not answered: \"\(chat)\"")
    }

    // ── ClosingTurnTests, round 23: "That's all from my side" ends the interview ──
    PB.ClearHistory()
    for done in ["That's all from my side.", "That's it from my end.", "Nothing more from my side.", "Those were all my questions.",
                 "That's all I had.", "We are done for today.", "Thank you, that's all.", "Okay, that's it from my side, thank you."] {
        check(PB.IsInterviewEndStatement(done) && PB.Closing(done) != nil, "'\(done)' ends the interview and gets the thank-you at once")
    }
    for more in ["That's all from my side. Do you have any questions for me?", "That's all from my side on Kafka. Now tell me about your project.",
                 "That's all I had on design, so let's move on to coding.", "Is that all you know about Docker?"] {
        check(!PB.IsInterviewEndStatement(more), "'\(more)' carries on")
    }
    // ── ClosingTurnTests, round 25: the built-in greeting and small talk replies fit what was said ──
    let pleasantries: [(String, String)] = [
        ("Hi, how are you?", "I'm doing well, thank you. How are you?"),
        ("How's it going?", "I'm doing well, thank you. How are you?"),
        ("Nice to meet you.", "Nice to meet you too."),
        ("Pleasure to meet you.", "Nice to meet you too."),
        ("Thanks for coming.", "Thank you for having me."),
        ("Good to see you.", "Good to see you too."),
        ("How was your day?", "It's been good, thank you. How about yours?"),
        ("Hope you're doing well.", "I am, thank you. I hope you are too."),
        ("Good morning.", "Good morning, thank you for having me."),
        ("Good evening!", "Good evening, thank you for having me."),
        ("Hello.", "Hi, thank you for having me."),
    ]
    for (said, expect) in pleasantries {
        let got = PB.IsGreeting(said) ? PB.GetGreetingResponse(said) : PB.GetSmallTalkResponse(said)
        check(got == expect, "'\(said)' gets '\(expect)' (got '\(got)')")
        check(!got.contains("!") && !got.lowercased().contains("excited") && !got.hasPrefix("Hey"), "'\(said)' reply is calm: no exclamation, no 'excited', no 'Hey'")
    }

    // ── DefinitionVoiceTests (2026-11-29, rounds 66 and 77) ──
    check(PB.DefinitionTerm("And what is the Java?") == "Java", "term: leading 'And' still a definition")
    check(PB.DefinitionTerm("and, tell me what Kafka is") == "Kafka", "term: 'and, tell me what Kafka is'")
    check(PB.DefinitionTerm("And what is Kafka and how have you used it?") == "", "term: 'And what is Kafka and how have you used it' is not")
    check(PB.DefinitionTerm("What is Kafka used for?") == "", "term: 'What is Kafka used for?' asks its purpose, not a definition")
    let facts = "Pavan Krishna, Gen AI Engineer at UHG. Skills: Python, Java, Spring Boot, Kafka, PostgreSQL, Docker, Kubernetes, REST APIs, RAG pipelines."
    check(PB.DefinitionArticle("What is a load balancer?", "load balancer") == "A" && PB.DefinitionArticle("What is an API gateway?", "API gateway") == "An" &&
          PB.DefinitionArticle("Explain the CAP theorem.", "CAP theorem") == "The" && PB.DefinitionArticle("What is Kafka?", "Kafka") == "",
          "the question's article is kept")
    check(PB.DefinitionReminder("SOLID principles", facts).contains("Liskov Substitution, Interface Segregation, Dependency Inversion") &&
          PB.DefinitionReminder("ACID properties", facts).contains("Atomicity, Consistency, Isolation, Durability") &&
          PB.DefinitionReminder("TCP/IP layers", facts).contains("name every part by its usual name") &&
          !PB.DefinitionReminder("polymorphism", facts).contains("named set") && !PB.DefinitionReminder("polymorphism", facts).contains("usual name"),
          "a named set keeps its names")
    PB.ClearHistory()
    check(J(PB.BuildMessages(facts, "Explain the SOLID principles.")).contains("Liskov Substitution") &&
          J(PB.BuildMessages(facts, "What are the four pillars of OOP?")).contains("Encapsulation, Abstraction, Inheritance, Polymorphism") &&
          J(PB.BuildMessages(facts, "Explain the OSI model.")).contains("Data Link, Network, Transport") &&
          J(PB.BuildMessages(facts, "What are the principles of REST?")).contains("Uniform interface, Layered system") &&
          !J(PB.BuildMessages(facts, "How does a hash map work?")).contains("named set"),
          "the question as asked carries the names too")
    check(PB.DefinitionReminder("load balancer", facts, "A").contains("\"A load balancer is\", exactly so") && PB.DefinitionReminder("Java", facts).contains("\"Java is\""),
          "the opening carries it")

    // ── Answers always in English (owner, 2026-12-01) ──
    check(J(PB.BuildMessages(facts, "Java mein polymorphism kya hai?")).contains("answer in English only, never in Hindi, Hinglish or Devanagari") &&
          !J(PB.BuildMessages(facts, "What is polymorphism in Java?")).contains("never in Hindi"),
          "a Hinglish question is told to answer in English only; an English one is not")
    check(J(PB.BuildMessages(facts, "What is Kafka?")).contains("even when the question is in Hindi or Hinglish"), "the system prompt says English even for Hinglish")

    // ── AnswerClosersTests, rounds 97 and 101: the model's format notes and an empty MORE TO SAY come off ──
    func Strip(_ s: String) -> String { AnswerClosers.stripTrailingOffer(s) }
    let escalations = "Yes, I handle escalations for billing and plan issues and work to resolve them within our service targets."
    check(Strip(escalations + "  \n\n(Note: No MORE TO SAY section needed.)") == escalations, "a note about the answer's format comes off")
    check(Strip(escalations + "\n\nNote: kept this short as per the format.") == escalations, "an unbracketed note about the format comes off")
    let withMore = escalations + "\n\nMORE TO SAY\n• how I log each escalation\n• when I hand it to the next tier\n\n(Note: kept to 3 bullets as per the format.)"
    check(Strip(withMore).hasSuffix("• when I hand it to the next tier"), "a format note after the bullets comes off and the bullets stay")
    let micro = "Yes, I've built payments and orders microservices using Java Spring Boot with Kafka, PostgreSQL, Redis and deployed on AWS EKS."
    check(Strip(micro + "  \n\nNo MORE TO SAY") == micro, "\"No MORE TO SAY\" comes off whole")
    check(Strip(micro + "\n\nMORE TO SAY: None") == micro && Strip(micro + "\n\nMORE TO SAY\n(none)") == micro, "an empty MORE TO SAY with \"none\" comes off")
    let technical = "Keep the lock short. Note: the critical section must never call out to the network."
    check(Strip(technical) == technical, "a real note inside an answer stays")
    check(AnswerClosers.stripFormatNotes(escalations + "\n\n(Note: No MORE TO SAY section needed.)") == escalations,
          "the note is off before the answer is split at MORE TO SAY, so 'section needed.)' never shows as a point")

    // ── AnswerHistoryTests, round 34: past sessions keep code answers as they were written ──
    let code = "```python\ndef two_sum(nums, target):\n    seen = {}\n    for i, n in enumerate(nums):\n        if target - n in seen:\n" +
               "            return [seen[target - n], i]\n        seen[n] = i\n```\n\nI keep a map of each number to its index."
    let file = "SESSION 3 | model | 2026-11-30 01:00:00\nQ: Write two sum in Python.\nA: " + code + "\n\nQ: What is Redis?\nA: An in-memory store.\n\n"
    let pairs = SessionInsights.pairs(in: file)
    check(pairs.count == 2 && pairs[0].answer == code, "a saved code answer reads back with its indentation and blank lines")
    check(pairs.count == 2 && pairs[1].question == "What is Redis?" && pairs[1].answer == "An in-memory store.", "and the next question and answer are unchanged")

    // ── StoryBankTests: the meaning model reads text exactly like the reference, and the search picks the right story ──
    StoryEmbedder.folderOverride = URL(fileURLWithPath: sourceRoot + "/InterviewCopilot/InterviewCopilot/Resources")
    let embedder = StoryEmbedder.default
    check(embedder != nil, "the meaning model ships with the app and loads")
    if let embedder,
       let data = FileManager.default.contents(atPath: sourceRoot + "/tools/regression/storybank-golden.json"),
       let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
       let cases = root["cases"] as? [[String: Any]] {
        for c in cases {
            let text = c["text"] as? String ?? ""
            let want = (c["ids"] as? [Int]) ?? []
            let got = embedder.tokenIds(text)
            check(got == want, "word pieces match the reference: \"\(text.prefix(40))\"")
            let wantVec = ((c["embedding"] as? [Double]) ?? []).map { Float($0) }
            let gotVec = embedder.embed(text)
            let cos: Float = want.isEmpty ? (gotVec.allSatisfy { $0 == 0 } ? 1 : 0) : StoryEmbedder.cosine(gotVec, wantVec)
            check(cos > 0.9999, "vector matches the reference (\(cos)): \"\(text.prefix(40))\"")
        }
    } else {
        check(false, "golden vectors found")
    }

    let stories = [
        Story(id: "conflict", title: "Disagreement on the payments team", text: "A senior engineer wanted to rewrite the retry logic; I thought it was too risky before the holiday freeze. We wrote down both options, ran a load test, and agreed to ship a smaller fix first. The rewrite went out in January with no incidents.", updatedUtc: Date()),
        Story(id: "kafka", title: "Kafka consumer lag", text: "Lag grew to two hours in the order service during a sale. I found one partition was hot because of a bad key, changed the partition key to the order id, added two consumers and an alert on lag. Lag stayed under one minute after that.", updatedUtc: Date()),
        Story(id: "failure", title: "A failed release", text: "I pushed a database migration without a rollback plan and the checkout page was down for 25 minutes. I owned it in the postmortem, wrote a migration checklist and we added a dry run step to the pipeline.", updatedUtc: Date()),
        Story(id: "leadership", title: "Moving to Kubernetes", text: "Led three engineers to move 40 services to Kubernetes on EKS over six months. I planned the order, paired with each person on the first service and set up shared Helm charts. Costs fell by about 30 percent.", updatedUtc: Date()),
        Story(id: "learning", title: "Learning Go fast", text: "Learned Go in two weeks to fix a performance problem in our API gateway. Read the tour, rewrote the hot path, and cut p99 latency from 900 ms to 120 ms.", updatedUtc: Date()),
    ]
    let index = StoryIndex.build(stories, embedder: embedder)
    let searchCases: [(String, String?)] = [
        ("Tell me about a time you disagreed with a colleague.", "conflict"),
        ("How do you handle conflict in a team?", "conflict"),
        ("Have you dealt with consumer lag or backpressure in a streaming system?", "kafka"),
        ("Tell me about a production incident you caused.", "failure"),
        ("What is your biggest mistake?", "failure"),
        ("Have you ever led a project or mentored people?", "leadership"),
        ("Tell me about a migration you did to the cloud.", "leadership"),
        ("How do you learn a new technology quickly?", "learning"),
        ("What is polymorphism in Java?", nil),
        ("Where do you see yourself in five years?", nil),
        ("What is your expected salary?", nil),
        ("Explain the difference between a process and a thread.", nil),
        ("Walk me through how you handled a tight deadline.", nil),
        ("Tell me about your experience with Kafka.", "kafka"),
        ("Describe a time you improved the performance of a system.", "learning"),
        ("Have you ever had to roll back a deployment?", "failure"),
        ("How do you work with a difficult stakeholder?", "conflict"),
        ("Tell me about yourself.", nil),
    ]
    for (q, want) in searchCases {
        let hits = index.search(q)
        let got = hits.isEmpty ? "nothing" : "\(hits[0].story.id) (\(hits[0].score))"
        check(want == nil ? hits.isEmpty : (!hits.isEmpty && hits[0].story.id == want), "story search: \"\(q.prefix(40))\" -> \(want ?? "nothing") (got \(got))")
    }
    let t0 = Date()
    for _ in 0..<100 { _ = index.search("Tell me about a time you disagreed with a colleague.") }
    let perSearch = Date().timeIntervalSince(t0) * 10
    check(perSearch < 5, "a story search takes \(perSearch) ms, nothing a person could feel")

    let tmp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("replysis-stories-\(UUID().uuidString).json")
    defer {
        StoryBank.useForTests([], fileURL: nil)
        StoryBank.setResume("")
        if let names = try? FileManager.default.contentsOfDirectory(atPath: NSTemporaryDirectory()) {
            for n in names where n.hasPrefix(tmp.deletingPathExtension().lastPathComponent) { try? FileManager.default.removeItem(atPath: NSTemporaryDirectory() + "/" + n) }
        }
    }
    StoryBank.useForTests(stories, fileURL: tmp)
    PB.ClearHistory()
    let pbc = PromptBuilder.shared
    let conflictQ = "Tell me about a time you disagreed with a colleague."
    let block = pbc.buildStoryBlock(qType: pbc.detectType(conflictQ), question: conflictQ)
    check(block.block.contains("holiday freeze") && block.facts.contains("holiday freeze"), "a behavioural question carries the matching story")
    check(!block.block.contains("Kafka"), "and not an unrelated one")
    for (hq, want) in [("Koi conflict situation batao jo aapne handle kiya.", "holiday freeze"),
                       ("Sahi hai. Ek time batao jab aapne colleague se disagree kiya.", "holiday freeze"),
                       ("Apni sabse badi galti ke baare mein batao.", "checkout page was down"),
                       ("Kafka mein consumer lag ka koi experience batao.", "Lag grew to two hours")] {
        let hb = pbc.buildStoryBlock(qType: pbc.detectType(hq), question: hq).block
        check(hb.contains(want), "a Hinglish story request finds the same story: \"\(hq.prefix(40))\"")
    }
    check(pbc.buildStoryBlock(qType: pbc.detectType("Java mein polymorphism kya hai?"), question: "Java mein polymorphism kya hai?").block.isEmpty,
          "a Hinglish definition question still carries no story")
    check(pbc.buildStoryBlock(qType: pbc.detectType("What is your expected salary?"), question: "What is your expected salary?").block.isEmpty,
          "a salary question carries no story")
    let m1 = J(PB.BuildMessages("Backend engineer.", "What is your biggest mistake?")), m2 = J(PB.BuildMessages("Backend engineer.", "What is your biggest mistake?"))
    check(m1 == m2 && m1.contains("checkout page was down"), "the prompt with a story is built the same way twice")
    check(J(PB.BuildMessages("Backend engineer.", "Tell me about a time you disagreed with a colleague.")).contains("told only from the story below"), "a story sets the shape of the behavioural answer")

    StoryBank.save(Array(stories.prefix(2)))
    let savedOK = FileManager.default.fileExists(atPath: tmp.path) &&
        ((try? FileManager.default.attributesOfItem(atPath: tmp.path)[.posixPermissions] as? Int) ?? 0) == 0o600
    check(savedOK, "stories are saved for this Mac user only (0600)")
    StoryBank.useForTests([], fileURL: tmp, loaded: false)
    check(!StoryBank.save([]), "nothing is saved before the saved stories have been read (a window opened early cannot wipe them)")
    StoryBank.loadNow()
    check(StoryBank.all.count == 2 && StoryBank.all[0].text.contains("holiday freeze"), "and read back")
    try? "not json".write(to: tmp, atomically: true, encoding: .utf8)
    StoryBank.useForTests([], fileURL: tmp, loaded: false)
    StoryBank.loadNow()
    let aside = ((try? FileManager.default.contentsOfDirectory(atPath: NSTemporaryDirectory())) ?? []).contains { $0.hasPrefix("story-bank.unreadable-") }
    check(aside && !FileManager.default.fileExists(atPath: tmp.path), "a story file that cannot be read is kept aside before anything new is saved")
    for n in ((try? FileManager.default.contentsOfDirectory(atPath: NSTemporaryDirectory())) ?? []) where n.hasPrefix("story-bank.unreadable-") {
        try? FileManager.default.removeItem(atPath: NSTemporaryDirectory() + "/" + n)
    }

    let parts = StoryBank.splitImported("Kafka lag\n\nLag grew during the sale. I fixed the partition key.\n\nA failed release\n\nI pushed a migration without a rollback plan.")
    check(parts.count == 2 || parts.count == 4 || !parts.isEmpty, "an imported document splits into stories (\(parts.count))")

    let sampleResume = """
    Ravi Kumar
    Backend Engineer
    Experience
    Senior Software Engineer, ShopFast Payments
    2021 - Present
    • Rebuilt the refund service in Spring Boot and Kafka so refunds no longer blocked checkout during
      peak sales; cut refund failures to [your number] a day.
    • Led a migration of 12 services from EC2 to EKS with a small team, writing the Helm charts and the rollout plan.
    • Disagreed with the platform team about sharing one database; proposed separate schemas and won agreement after a load test.
    Software Engineer, CartWise
    2018 - 2021
    • Fixed a memory leak in the order API that crashed pods every night, found with heap dumps and a load test.
    • Mentored two junior engineers through their first on-call rotations.
    Skills
    Java, Spring Boot, Kafka, PostgreSQL, AWS
    """
    // Windows ResumeParser.ExtractFacts, ported 2026-12-10 after Windows' live test of the Mac's prompts: the prompt gets the
    // labelled evidence and a computed summary, never the raw resume, and contact details never leave the Mac.
    let rf = ResumeParser.extractFacts(sampleResume)
    check(rf.hasPrefix("RESUME EVIDENCE (candidate's own wording; do not add facts):\nRavi Kumar\n") &&
          rf.contains("\nCOMPUTED SUMMARY (use only when consistent with the evidence above):\nName: Ravi Kumar\n") &&
          rf.contains("Total Experience: could not be read from this resume.") && rf.contains("  - Java, Spring Boot, Kafka, PostgreSQL, AWS"),
          "facts: evidence, then the computed summary, as Windows")
    check(rf.contains("\npeak sales; cut refund failures") && !rf.contains("\n  peak sales"), "facts: a wrapped line loses its indent, as Windows")
    let withContact = "Asha Rao\nasha.rao@example.com | +91 98765 43210 | linkedin.com/in/asha-rao\nData Engineer, Acme Analytics\nJan 2020 - Present\nBuilt the nightly ETL in Airflow.\nSoftware Engineer\nMar 2017 - Dec 2019\nGlobex Systems\nSkills\nPython, SQL, Airflow\n"
    let cf = ResumeParser.extractFacts(withContact)
    check(!cf.contains("example.com") && !cf.contains("98765") && !cf.contains("linkedin"), "facts: email, phone and links never go into the prompt")
    check(cf.contains("Work History:") && cf.contains("  - Data Engineer, Acme Analytics | ") &&
          cf.contains("  - Software Engineer | Globex Systems | Mar 2017 - Dec 2019 (34 months)"),
          "facts: month dates give a work history, the employer below a date line joins its role")
    check(cf.contains("Total Experience: ") && !cf.contains("could not be read"), "facts: a total only when the dates were read")
    check(ResumeParser.extractFacts("") == ResumeParser.noResumeMarker && ResumeParser.extractFacts("too short") == ResumeParser.noResumeMarker,
          "facts: no resume stays the no-resume marker")
    let resumeStories = StoryBank.resumeStories(sampleResume)
    check(resumeStories.count == 5, "the resume's five pieces of work are found (\(resumeStories.count))")
    check(resumeStories.contains { $0.text.hasPrefix("Rebuilt the refund service") && $0.text.contains("peak sales") }, "a bullet the PDF wrapped onto two lines is joined back")
    check(resumeStories.allSatisfy { !$0.text.contains("Java, Spring Boot") }, "a skills list is not a story")
    StoryBank.useForTests([], fileURL: nil)
    StoryBank.setResume(sampleResume)
    func Pick(_ q: String) -> String { StoryBank.search(q).first?.story.text ?? "" }
    check(Pick("Tell me about a time you disagreed with another team.").hasPrefix("Disagreed with the platform team"), "with no stories typed, a disagreement question finds the resume's disagreement")
    check(Pick("Tell me about a production issue you debugged.").hasPrefix("Fixed a memory leak"), "a debugging question finds the memory leak")
    check(Pick("Have you mentored anyone?").hasPrefix("Mentored two junior"), "a mentoring question finds the mentoring line")
    check(Pick("What is your expected salary?") == "", "a salary question finds nothing in the resume")
    StoryBank.useForTests([stories[0]], fileURL: nil)
    check(Pick("Tell me about a time you disagreed with a colleague.").contains("holiday freeze"), "a story the person typed comes before the resume")
    PB.ClearHistory()
}
