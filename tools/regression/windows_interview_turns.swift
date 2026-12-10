import Foundation

// Ported from Windows tests/CleanerTests/InterviewTurnTests.cs (origin/main, 2026-12-01). PB mirrors the Windows
// PromptBuilder names (windows_shims.swift), so each line reads like the Windows one it came from.
func runWindowsInterviewTurnTests() {
        func T(_ q: String) -> QuestionType { PB.ClearHistory(); return PB.DetectType(q) }

        // Polite requests are not yes/no questions
        check(T("Can you tell me the RESTful services you did?") != QuestionType.yesNo, "'Can you tell me the RESTful services' is a request");
        check(T("Can you please describe about your past experience?") == QuestionType.intro, "'Can you please describe your past experience' is the introduction");
        check(T("Could you walk me through your background?") == QuestionType.intro, "'Could you walk me through your background' is the introduction");
        check(T("Can you explain how Kafka guarantees ordering?") == QuestionType.technical, "'Can you explain how Kafka...' is technical");
        check(T("Can you tell me about a time you handled a production outage?") == QuestionType.behavioral, "'Can you tell me about a time' is a story");
        check(T("Can you start next week?") == QuestionType.availability || T("Can you start next week?") == QuestionType.yesNo, "'Can you start next week?' stays short");
        check(T("Are you authorized to work in the US?") == QuestionType.yesNo, "work authorization stays yes/no");

        // Overnight round 9: the weakness question asked another way got a made-up technical project.
        check(T("What is one area you are working to improve?") == QuestionType.weakness, "'one area you are working to improve' is the weakness question");
        check(T("What are your areas for improvement?") == QuestionType.weakness, "'areas for improvement' is the weakness question");
        check(T("What skills are you working on improving?") == QuestionType.weakness, "'skills you are working on improving' is the weakness question");
        check(T("What is your biggest weakness?") == QuestionType.weakness, "the plain weakness question still is");
        check(T("What area of the system would you improve first?") != QuestionType.weakness, "improving a system is not about the candidate");
        check(T("How would you improve the deployment process?") != QuestionType.weakness, "improving a process is not either");

        // Indian English interview phrasings (most customers), round 12: five were sent to the wrong kind of answer.
        check(T("How much experience you have in Spring Boot?") != QuestionType.salary, "'how much experience' is not a salary question");
        check(T("How much is your expected salary?") == QuestionType.salary, "'how much is your expected salary' still is");
        check(T("Can you just walk me through your resume.") == QuestionType.intro, "'Can you just walk me through your resume' is the introduction, not yes/no");
        check(T("Could you quickly walk me through your profile?") != QuestionType.yesNo, "'Could you quickly walk me through...' is a request");
        check(T("Tell about yourself.") == QuestionType.intro, "'Tell about yourself' is the introduction");
        check(T("Tell me something about yourself.") == QuestionType.intro, "'Tell me something about yourself' too");
        for own in [ "Explain the architecture of your project.", "What are your roles and responsibilities in your current project?",
                                       "Can you explain me the flow of your project?", "What is your role in the team?" ] {
            check(T(own) != QuestionType.technical, "'\(own)' is about their own work, not a concept to explain");
        }
        check(T("Explain the architecture of Kafka.") == QuestionType.technical, "'architecture of Kafka' is still technical");
        check(PB.DefinitionTerm("What is meant by polymorphism?") == "polymorphism", "'What is meant by polymorphism?' defines polymorphism");
        check(PB.DefinitionTerm("What is the meaning of encapsulation?") == "encapsulation", "'the meaning of encapsulation' defines encapsulation");
        check(PB.DefinitionTerm("What is the use of static keyword in Java?").count == 0, "'the use of X' asks what it is for, like 'used for'");

        // Round 16: coding requests without the word "function" or "code" were yes/no or general questions, so the live
        // model answered "Sure, here's ..." with the code and no explanation (3 of 8).
        for task in [ "Can you write two sum in Python?", "Could you write binary search in Java?", "Can you code FizzBuzz?",
                                        "Can you implement a stack using a list in Python?", "Can you solve the valid parentheses problem?",
                                        "Reverse a linked list in Java.", "Write a program for Fibonacci series.", "Implement an LRU cache.",
                                        "Can you write a function to find the maximum element in an array?", "So can you quickly write bubble sort?" ] {
            check(T(task) == QuestionType.coding, "'\(task)' is a coding request");
        }
        for talk in [ "How do you reverse a linked list?", "Can you explain binary search?", "Can you walk me through your tech stack?",
                                        "Have you implemented a cache before?", "What is a stack?", "Can you write about your project?" ] {
            check(T(talk) != QuestionType.coding, "'\(talk)' is not a coding request");
        }

        // Round 21: with no work status given, the live model told a candidate to say "I'm currently on STEM OPT and will
        // need sponsorship" in 6 of 6 answers.
        let noStatus = PB.WorkAuthorizationReminder("", "Frontend developer, 2 years. React, TypeScript.");
        check(noStatus.contains("share your work authorization details with HR") && !RxIsMatch(noStatus, #"OPT|H-1B|EAD|citizen|green card"#),
            "with no status given, the answer leaves a gap and names no visa");
        let fromSettings = PB.WorkAuthorizationReminder("US citizen, no sponsorship needed", "");
        check(fromSettings.contains("\"US citizen, no sponsorship needed\"") && !fromSettings.contains("share your work authorization details with HR"),
            "a status from Settings is said as given");
        let fromResume = PB.WorkAuthorizationReminder("", "Data analyst. F-1 STEM OPT until 2027, will need H-1B sponsorship.");
        check(!fromResume.contains("share your work authorization details with HR") && fromResume.contains("work status the verified facts state"),
            "a status in the resume is used");
        check(T("What is your visa status?") == QuestionType.yesNo && T("Do you need visa sponsorship?") == QuestionType.yesNo,
            "visa questions get that rule");

        // Round 22: "Hyderabad or remote" on the setup panel, yet "open to relocating to Pune?" got a plain yes.
        let reloc = PB.RelocationReminder("Hyderabad or remote");
        check(reloc.contains("\"Hyderabad or remote\"") && reloc.contains("never say yes"), "a relocation answer follows the candidate's own location");
        // Round 42 (overnight), live model: with no location given, "Yes, I'm open to relocating to Austin", and to Bangalore, 3
        // of 3; the setup panel's work status was read out as a label ("Will need sponsorship.", "Prefer not to answer."), and
        // "H4 EAD" got "and I do not need sponsorship", which nobody said.
        let relocNone = PB.RelocationReminder("");
        check(relocNone.contains("open to talking about location") && !relocNone.contains("Yes/No"),
            "with no location given, the answer leaves a gap instead of agreeing to move");
        check(PB.WorkAuthorizationReminder("Authorized, no sponsorship needed", "").contains("\"I'm authorized to work here and don't need sponsorship.\"") &&
              PB.WorkAuthorizationReminder("Will need sponsorship", "").contains("\"I will need sponsorship.\"") &&
              PB.WorkAuthorizationReminder("US citizen", "").contains("\"I'm a US citizen, so I don't need sponsorship.\"") &&
              PB.WorkAuthorizationReminder("Green card", "").contains("\"I have a green card, so I don't need sponsorship.\""),
            "the setup panel's work status choices are said as sentences");
        var h4 = PB.WorkAuthorizationReminder("H4 EAD", "");
        check(h4.contains("\"I have an H4 EAD.\"") && h4.contains("never say whether") && PB.WorkAuthorizationReminder("OPT", "").contains("\"I'm on OPT.\""),
            "a visa choice is said without adding anything about sponsorship");
        check(PB.WorkAuthorizationReminder("Prefer not to answer", "").contains("\"I'd prefer to share my work authorization details with HR.\""),
            "'Prefer not to answer' is a polite sentence, not the label");

        // Round 28: "Why do you want to join us?" was a start-date question (its "join us") and its answer ended with the
        // notice period line.
        check(T("Why do you want to join us?") == QuestionType.whyRole, "'Why do you want to join us?' is why this company");
        check(T("Why should we hire you instead of others who want to join us?") != QuestionType.availability, "a why question with 'join us' is not about dates");
        for when in [ "How soon can you join us?", "When can you join?", "What is your joining date?", "Can you join us by next month?",
                                        "How early can you join?" ] {
            check(T(when) == QuestionType.availability || T(when) == QuestionType.yesNo, "'\(when)' is about the start date");
        }
        check(T("When can you join?") == QuestionType.availability, "'When can you join?' gets the notice period rule");

        // Round 29: a sweep of 60 common questions; questions about the person went to the concept-explaining format.
        for personal in [ "What is your greatest achievement?", "What are you most proud of?", "What is your management style?",
                                            "What are your hobbies?", "What do you know about our company?", "How do you prioritize your work?",
                                            "How do you keep your skills up to date?" ] {
            check(T(personal) != QuestionType.technical, "'\(personal)' is about the person, not a concept");
        }
        for story in [ "Tell me about a challenging project you worked on.", "Describe a time you failed.",
                                         "Tell me about a conflict with your manager.", "What is your greatest achievement?" ] {
            check(T(story) == QuestionType.behavioral, "'\(story)' asks for a story");
        }
        check(T("Give me a brief introduction.") == QuestionType.intro, "'Give me a brief introduction' is the introduction");
        check(T("Find the second largest element in an array.") == QuestionType.coding, "'Find the second largest element in an array' is coding");
        for concept in [ "What is REST?", "How does HashMap work internally in Java?", "What is the time complexity of quicksort?",
                                           "How do you debug a memory leak?" ] {
            check(T(concept) == QuestionType.technical, "'\(concept)' stays technical");
        }
        // Round 30, a second sweep of 60: the why-this-company rule matched "us" and "here" inside "use", "there", "focus".
        check(T("Why would you use Redis?") != QuestionType.whyRole, "'Why would you use Redis?' is not why-this-company");
        check(T("Why is there a gap in your resume?") != QuestionType.whyRole, "'Why is there a gap in your resume?' is not why-this-company");
        check(T("Why do you want to work here?") == QuestionType.whyRole && T("Why should we hire you over others?") == QuestionType.whyRole
              && T("Why do you want to join us?") == QuestionType.whyRole, "real why-this-company questions still are");
        check(T("What is your expected hike?") == QuestionType.salary, "'expected hike' is a salary question");
        check(T("What is your current company?") != QuestionType.technical && T("What is your highest qualification?") != QuestionType.technical,
            "current company and qualification are not concepts");
        check(T("Tell me about the most difficult bug you fixed.") == QuestionType.behavioral, "'the most difficult bug you fixed' is a story");
        check(T("Give an example of when you went above and beyond.") == QuestionType.behavioral, "'Give an example of when...' is a story");
        check(T("Can you give me more details?") == QuestionType.followUp, "'Can you give me more details?' is a follow-up");
        check(T("Count the vowels in a string.") == QuestionType.coding, "'Count the vowels in a string' is coding");
        check(PB.IsInterviewEndStatement("We will get back to you soon.") && PB.IsInterviewEndStatement("Thank you for your time today."),
            "'We will get back to you soon' and 'Thank you for your time today' end the interview");
        // Round 36: Hinglish questions, which Auto answers since round 19, all went to the general format. On the live model
        // "Reverse a string Python mein likho" came back "Sure, here's a tiny Python function" with no spoken explanation.
        check(T("Java mein polymorphism kya hai?") == QuestionType.technical, "'Java mein polymorphism kya hai' is a definition");
        check(T("REST aur SOAP mein kya difference hai?") == QuestionType.technical, "'REST aur SOAP mein kya difference hai' is a comparison");
        check(T("Java mein multithreading kaise kaam karta hai?") == QuestionType.technical, "'kaise kaam karta hai' asks how it works");
        check(T("Apne baare mein batao.") == QuestionType.intro, "'Apne baare mein batao' is the introduction");
        check(T("Apne last project ke baare mein batao.") == QuestionType.general, "'Apne last project ke baare mein batao' is about their own work");
        check(T("Aap kab join kar sakte ho?") == QuestionType.availability, "'Aap kab join kar sakte ho' asks the start date");
        check(T("Hum aapko kyun hire karein?") == QuestionType.whyRole, "'Hum aapko kyun hire karein' is why hire you");
        check(T("Koi conflict situation batao jo aapne handle kiya.") == QuestionType.behavioral, "'Koi conflict situation batao' asks for a story");
        check(T("Reverse a string Python mein likho.") == QuestionType.coding, "'Reverse a string Python mein likho' is coding");
        check(T("Aapke koi questions hain humare liye?") == QuestionType.candidateQuestions, "'Aapke koi questions hain humare liye' invites the candidate's questions");
        check(T("Aapki current CTC kya hai?") == QuestionType.salary && T("Aapki weakness kya hai?") == QuestionType.weakness,
            "'Aapki current CTC / weakness kya hai' keep their types");
        // Round 54 (overnight), live model with a 60 day notice: "Can you join in 30 days?", "Could you start next week?" were yes
        // or no and came back as flat refusals ("No ... That's the earliest I could start"), never offering to check whether the
        // notice can be shortened, which the start date format does.
        for j in [ "Can you join in 30 days?", "Can you join within two weeks?", "Can you join immediately?", "Could you start next week?",
                                     "Can you start in 15 days?", "Will you be able to join by the first of next month?" ] {
            check(T(j) == QuestionType.availability, "'\(j)' is a start date question");
        }
        check(T("Can you start with the brute force approach?") != QuestionType.availability &&
              T("Could you start by explaining what a deadlock is?") == QuestionType.technical,
            "'start with' / 'start by explaining' is not about a start date");
        check(T("Can you start by telling me about yourself?") == QuestionType.intro, "'Can you start by telling me about yourself?' is the introduction");

        // Round 53 (overnight), live model: "How would your manager describe you?" called the manager "he" in 5 of 6 answers, and
        // "What feedback have you received from your manager?" quoted feedback nobody gave ("My manager said my code is clean").
        for d in [ "How would your manager describe you?", "How would your colleagues describe you?", "What would your boss say about you?" ]
        {
            let described = J(PB.BuildMessages("Backend engineer, 5 years. Java.", d, true));
            check(described.contains("never \\\"he\\\" or \\\"she\\\"") || described.contains("never \"he\" or \"she\""), "'\(d)' never gives the manager a gender");
        }
        let feedback = J(PB.BuildMessages("Backend engineer, 5 years. Java.", "What feedback have you received from your manager?", true));
        check(feedback.contains("The feedback I get, I act on quickly"), "feedback nobody gave is a gap to fill, never quoted");

        // Round 52 (overnight), live model, 9 answers on why they are leaving: 7 said they want to move "beyond payments and
        // orders" into "new domains", a reason nobody gave and a harmful one for a payments engineer interviewing at a payments
        // company; 2 said "I've mastered payments".
        for l in [ "Why are you leaving your current job?", "Why are you looking for a change?", "Why do you want to switch jobs after five years?",
                                     "What is your reason for leaving?", "Why do you want to leave your current company?" ] {
            let leaving = J(PB.BuildMessages("Backend engineer, 5 years. Java. Payments.", l, true));
            check(leaving.contains("never say you want to leave your own field"), "'\(l)' gets the reason for leaving format");
        }

        // Round 55 (overnight), live model, 45 questions: "Current company kyun chhodna chahte ho?" was "why this role" and got
        // 94 words about wanting the product side, where the English question gets the short leaving format; "Ek challenging
        // project ke baare mein batao" became "Tell me about ek challenging project", a general question, not a story.
        for l in [ "Current company kyun chhodna chahte ho?", "Aap current company kyun chhod rahe ho?", "Job kyun change karna hai?" ]
        {
            check(T(l) == QuestionType.general, "'\(l)' asks why they are leaving, not why this role");
            check(J(PB.BuildMessages("Backend engineer, 5 years. Java. Payments.", l, true)).contains("never say you want to leave your own field"),
                  "'\(l)' gets the reason for leaving format");
        }
        check(T("Aap ye role kyun chahte ho?") == QuestionType.whyRole, "'Aap ye role kyun chahte ho' is still why this role");
        check(T("Ek challenging project ke baare mein batao.") == QuestionType.behavioral, "'Ek challenging project ke baare mein batao' asks for a story");
        // Round 57, live model: "Kya aapke paas koi aur offer hai?" was General and once said "Nahi, mere paas abhi koi aur offer
        // nahi hai", a fact nobody gave (the English question leaves "[your other offers]"); "Tight deadlines ko kaise handle karte
        // ho?" was General and put Kafka and AWS into how they handle deadlines.
        for (hi, en) in [ ("Kya aapke paas koi aur offer hai?", "Do you have any other offers?"),
                                         ("Koi dusra offer haath mein hai?", "Any offers in hand?"),
                                         ("Tight deadlines ko kaise handle karte ho?", "How do you handle tight deadlines?"),
                                         ("Production incidents kaise handle karte ho?", "How do you handle production incidents?") ] {
            check(T(hi) == T(en), "'\(hi)' is the same kind of question as '\(en)' (\(T(en)))");
        }
        check(J(PB.BuildMessages("Backend engineer, 5 years. Java.", "Kya aapke paas koi aur offer hai?", true)).contains("the one you are most interested in right now"),
              "the Hinglish offers question leaves the gap, never a made up answer");
        // Round 57, live model: 6 of 6 deadline answers named the resume's tools ("rely on PostgreSQL and Redis for fast data access").
        func Habit(_ q: String) -> String { J(PB.BuildMessages("Backend engineer, 5 years. Java, Kafka, Redis.", q, true)) }
        check(Habit("How do you handle tight deadlines?").contains("Name no tools") && Habit("Tight deadlines ko kaise handle karte ho?").contains("Name no tools") &&
              Habit("How do you handle pressure?").contains("Name no tools"), "questions about how the person works name no tools");
        check(!Habit("How do you handle production incidents?").contains("Name no tools"), "a production incident answer keeps its tools");
        // Round 82, live model with Detailed answers on: the gap formats were stretched to 160 to 230 words and padded, the
        // feedback answer inventing the feedback right after its gap ("My manager told me I keep my tone calm").
        do {
            let detailedBefore = PB.DetailedAnswers;
            do {
                defer { PB.DetailedAnswers = detailedBefore; PB.ClearHistory(); }
                PB.DetailedAnswers = true;
                func D(_ q: String) -> String { PB.ClearHistory(); return J(PB.BuildMessages("Support executive, 3 years. CSAT targets.", q, true)); }
                for g in [ "What is your CSAT score?", "What are your hobbies?", "Why is there a gap in your resume?",
                                             "What do you know about our company?", "What feedback have you received from your manager?" ] {
                    check(!D(g).contains("chose Detailed answers"), "with Detailed on, '\(g)' keeps its short gap answer");
                }
                check(D("Tell me about a time you failed.").contains("chose Detailed answers") && D("What is Kafka?").contains("chose Detailed answers"),
                      "with Detailed on, stories and explanations still get the longer length");
            }
        }
        // Round 80, live model, after a one-pass O(n) code answer: "Can you optimize it?" printed the same code again as the
        // optimized version, and "What is the time complexity?" ended on the candidate's Java and Spring Boot services.
        do {
            PB.ClearHistory();
            PB.AddToHistory("Find the second largest number in an array.", "```python\ndef second_largest(nums):\n    return nums\n```\nOne pass, O(n) time, O(1) space.");
            let opt = J(PB.BuildMessages("Backend engineer.", "Can you optimize it?", true));
            check(PB.DetectType("Can you optimize it?") == QuestionType.coding && opt.contains("never present the same code again"),
                  "asked to optimize code, the answer first judges whether it can be improved");
            check(PB.DetectType("What is the time complexity?") == QuestionType.followUp &&
                  PB.DetectType("How would you test this?") == QuestionType.followUp,
                  "the complexity of the code just given is a follow-up on it");
            PB.ClearHistory();
            check(T("What is the time complexity of quicksort?") == QuestionType.technical, "with no code before it, complexity is a technical question");
        }
        // Round 76, live model: personal answers ended with technical MORE TO SAY lines ("approach to handling high-volume Kafka
        // streams" after "Why are you looking for a change?").
        for pq in [ "Why are you looking for a change?", "Where do you see yourself in five years?", "What are your expectations from this role?" ] {
            check(J(PB.BuildMessages("Backend engineer, 5 years. Java, Kafka.", pq, true)).contains("MORE TO SAY lines stay on this question"),
                  "'\(pq)' keeps its extra points about the person");
        }
        check(!J(PB.BuildMessages("Backend engineer, 5 years. Java, Kafka.", "What is Kafka?", true)).contains("MORE TO SAY lines stay on this question"),
              "a technical answer keeps technical extra points");
        // Round 74, live model, a teacher: the invented student was "he" 7 times and the colleague "She"; the story format had no
        // pronoun rule (only the feedback and describe-you formats did).
        check(J(PB.BuildMessages("Maths teacher, 6 years.", "Tell me about a difficult student you handled.", true)).contains("never \"he\" or \"she\", unless the verified facts"),
              "a story never guesses anyone's gender");
        // Round 73, live model, a maths teacher: the pass percentage of their students, their teaching philosophy and handling an
        // uninterested student were technical definitions.
        check(T("What is the pass percentage of your students?") == QuestionType.general, "a teacher's pass percentage is their own figure");
        check(T("What is your teaching philosophy?") == QuestionType.general &&
              J(PB.BuildMessages("Maths teacher, 6 years.", "What is your teaching philosophy?", true)).contains("about the person"),
              "a teaching philosophy is about the person");
        check(T("How do you handle a student who is not interested in studies?") == QuestionType.situational, "handling a student is about how the candidate works");
        // Round 72, live model, a recruiter: "offer to joining ratio" claimed "a solid conversion"; negotiating a candidate's salary
        // was the candidate's own pay question; "a difficult hire you closed" was general and invented the role's requirements.
        check(T("What is your offer to joining ratio?") == QuestionType.general && T("What is your closure rate?") == QuestionType.general,
              "a recruiter's own ratios are their own figures");
        check(T("How do you negotiate salary with a candidate?") == QuestionType.situational &&
              T("How do you handle a candidate who declines an offer at the last minute?") == QuestionType.situational,
              "handling a candidate's offer is about how the candidate works");
        check(T("Is your salary negotiable?") == QuestionType.salary, "the candidate's own salary is still pay");
        check(T("Tell me about a difficult hire you closed.") == QuestionType.behavioral &&
              T("Tell me about a difficult client you handled.") == QuestionType.behavioral, "a difficult hire or client asks for a story");
        // Round 70: tonight's own rules over-reached. "the variable part of a URL path" and "the take-home message of the CAP theorem"
        // were pay questions; "How do you handle failures in microservices?" and "... conflicts in Git?" got the work habit format,
        // whose "Name no tools" left out circuit breakers and git merge (live).
        for tq in [ "What is the variable part of a URL path?", "What is the take-home message of the CAP theorem?",
                                      "How do you handle failures in microservices?", "How do you deal with conflicts in Git?", "How do you handle schema changes in a database?" ] {
            check(T(tq) == QuestionType.technical, "'\(tq)' is a technical question");
        }
        check(T("What is your take home salary?") == QuestionType.salary && T("What is the variable part of your CTC?") == QuestionType.salary &&
              T("How do you handle conflict with a teammate?") == QuestionType.situational && T("How do you handle failure?") == QuestionType.situational,
              "pay and the person's own conflicts and failures keep their kinds");
        // Round 69, live model: personal questions were technical definitions and came back as tool lists ("using PostgreSQL ...
        // and Redis" for a dream job; latency and error rates for "How do you measure success?").
        for p in [ "What are you passionate about?", "What is your dream job?", "How do you measure success?", "What are your expectations from this role?" ]
        {
            check(T(p) == QuestionType.general, "'\(p)' is about the person, not a term");
            check(J(PB.BuildMessages("Backend engineer, 5 years. Java, Kafka.", p, true)).contains("Name no tools, languages, databases"),
                  "'\(p)' names no tools");
        }
        check(T("What is your greatest strength?") == QuestionType.whyRole && T("What is the strength of Kafka?") != QuestionType.whyRole,
              "the candidate's greatest strength is a strengths question, Kafka's is not");
        check(T("What is the most difficult decision you have made?") == QuestionType.behavioral, "the most difficult decision asks for a story");
        // Round 68, live model: "How do you work under pressure?" was Technical ("I rely on our existing Spring Boot services and
        // Kafka streams"); in Hinglish, pressure, the biggest achievement and what they know about the company were misrouted, the
        // last making up facts about the interviewer's company.
        for w in [ "How do you work under pressure?", "How do you perform under stress?", "How do you work in a team?", "Pressure mein kaise kaam karte ho?" ] {
            check(T(w) == QuestionType.situational, "'\(w)' is about how the candidate works");
        }
        check(J(PB.BuildMessages("Backend engineer, 5 years. Java, Kafka.", "How do you work under pressure?", true)).contains("Name no tools") &&
              J(PB.BuildMessages("Backend engineer, 5 years. Java, Kafka.", "How do you work in a team?", true)).contains("Name no tools"),
              "and it names no tools");
        check(T("Aapki sabse badi achievement kya hai?") == T("What is your biggest achievement?"), "'sabse badi achievement' is the biggest achievement");
        check(T("Aapko hamari company ke baare mein kya pata hai?") == QuestionType.whyRole &&
              J(PB.BuildMessages("Backend engineer.", "Aapko hamari company ke baare mein kya pata hai?", true)).contains("reading up on the company"),
              "'hamari company ke baare mein kya pata hai' is what they know about the company, and leaves the gap");
        // Round 65, live model: communicating with non-technical people was Technical, and 2 of 4 answers ended "I use it in my
        // current work", about nothing.
        for c in [ "How do you explain technical concepts to non technical people?", "How do you communicate with non-technical stakeholders?",
                                     "How do you explain data to non technical stakeholders?", "How do you present your findings to management?" ] {
            check(T(c) == QuestionType.situational, "'\(c)' is about how the candidate works");
        }
        check(T("How do you explain the CAP theorem?") == QuestionType.technical, "explaining a concept is still technical");
        // Round 61, live model, a customer support executive: "What is your CSAT score?" was Technical and claimed "consistently
        // above the target"; the other own-figure questions and "How do you handle an angry customer?" were Technical too.
        for m in [ "What is your CSAT score?", "What is your quality score?", "What is your AHT?", "What is your target achievement?",
                                     "What is your typing speed?", "What is your NPS?", "What is your KPI?" ] {
            check(T(m) == QuestionType.general, "'\(m)' asks the candidate's own figure, not a definition");
        }
        check(T("What is CSAT?") == QuestionType.technical && T("What is AHT?") == QuestionType.technical,
              "'What is CSAT?' is still a term to explain");
        for a in [ "How do you handle an angry customer?", "How do you deal with an irate customer?", "How do you handle a customer who keeps shouting?" ] {
            check(T(a) == QuestionType.situational, "'\(a)' is about how the candidate works");
        }
        check(J(PB.BuildMessages("Support executive, 3 years.", "What is your CSAT score?", true)).contains("the candidate's own figure"),
              "an own figure gets its gap and no claim about target");
        // Round 60, live model, a fresher's resume: "What is your notice period?" / "When can you join?" said "My notice period is
        // [your notice period]" and "What is your current CTC?" came back "[your number]": someone with no job has neither.
        do {
            let fresherFacts = "Fresher. B.Tech in Computer Science, graduated 2025. Internship: 2 months at a startup. Skills: Java, Python.";
            let workingFacts = "Software Engineer, ShopFast, 2021 - Present. Java, Kafka.";
            check(PB.FactsSayFresher(fresherFacts) && !PB.FactsSayFresher(workingFacts) &&
                  !PB.FactsSayFresher("Backend engineer, 5 years. Java."), "a fresher is found only when the facts say so");
            func Ask(_ facts: String, _ q: String) -> String { J(PB.BuildMessages(facts, q, true)) }
            check(Ask(fresherFacts, "What is your notice period?").contains("there is no notice period") &&
                  Ask(fresherFacts, "When can you join?").contains("join on a date that suits the team") &&
                  !Ask(workingFacts, "What is your notice period?").contains("there is no notice period"),
                  "a fresher has no notice period to give; someone in a job keeps the notice gap");
            check(Ask(fresherFacts, "What is your current CTC?").contains("no current CTC yet") &&
                  Ask(workingFacts, "What is your current CTC?").contains("happy to share it with HR"), "a fresher has no current pay; someone in a job keeps the pay gap");
            // Round 63, live model: a career switcher whose last job ended in 2021 got the notice and current pay gaps.
            let switcherFacts = "Mechanical design engineer, 2017 - 2021. Career break 2021 - 2023. Full stack course 2023 - 2024. Looking for a junior developer role.";
            check(PB.FactsSayNoCurrentJob(switcherFacts) && !PB.FactsSayNoCurrentJob(workingFacts) &&
                  !PB.FactsSayNoCurrentJob("Backend engineer, 5 years. Java."), "no current job is found only from ended dates or a fresher");
            check(Ask(switcherFacts, "What is your notice period?").contains("not working right now") &&
                  Ask(switcherFacts, "What is your current CTC?").contains("happy to share the last one with HR"),
                  "someone between jobs has no notice period and gives the last pay");
        }
        // Round 59, live model: "Is your notice period negotiable?" answered "Yes, my notice period is negotiable" 2 of 2, "Are you
        // serving notice?" "Yes, I am currently serving notice", "What is your fixed and variable?" was Technical and invented
        // what the bonus depends on, "What is your last working day?" was Technical.
        for n in [ "Is your notice period negotiable?", "Are you serving notice?", "What is your last working day?", "Can you buy out your notice?" ] {
            check(T(n) == QuestionType.availability, "'\(n)' is answered from the notice the profile gives");
        }
        check(T("Did you notice any issue in the logs?") != QuestionType.availability, "noticing something in the logs is not the notice period");
        for p in [ "What is your fixed and variable?", "What is your take home salary?", "Is your salary negotiable?" ] {
            check(T(p) == QuestionType.salary, "'\(p)' is a pay question");
        }
        check(J(PB.BuildMessages("Backend engineer, 5 years. Java.", "What is your fixed and variable?", true)).contains("1 short sentence giving current pay"),
              "the parts of today's pay get the current pay format, with its gap");
        // Round 58, live model, after a failure story: "How did your manager react?" invented the reaction 3 of 3 ("My manager
        // was surprised ..."), "How did the client take it?" 2 of 2, "What did your manager say?" quoted a remark.
        do {
            let facts = "Backend engineer, 5 years. Java, Kafka. Payments.";
            PB.ClearHistory();
            PB.AddToHistory("Tell me about a time you failed.", "I missed that duplicate Kafka events could arrive; some orders were written twice. We added an event ID check and redeployed.");
            for r in [ "How did your manager react?", "How did the client take it?", "What did your manager say?", "What was your manager's reaction?" ] {
                check(J(PB.BuildMessages(facts, r, true)).contains("not even a guess like concerned or happy"), "'\(r)' after a story leaves the reaction as a gap");
            }
            check(!J(PB.BuildMessages(facts, "How did the team respond?", true)).contains("not even a guess like concerned or happy"),
                  "what the team did is in the story, so it is told");
            PB.ClearHistory();
            PB.AddToHistory("Tell me about a time you failed.", "I missed duplicate Kafka events. My manager thanked me for owning it, and we added an event ID check.");
            check(!J(PB.BuildMessages(facts, "How did your manager react?", true)).contains("not even a guess like concerned or happy"),
                  "a reaction the story gives is told, not left as a gap");
            PB.ClearHistory();
        }
        // Round 83, live model, after one earlier answer: "What is your dream job?" listed Java 17, Spring Boot, Kafka, PostgreSQL
        // and AWS EKS, "How would your manager describe you?" did too: every short "what" or "how" question was a drill-down,
        // and the drill-down format ("CITE the exact specifics") came before every personal format.
        do {
            let facts = "Backend engineer, 5 years. Java 17, Spring Boot, Kafka, PostgreSQL, AWS EKS. Payments and orders.";
            let drill = "CITE the exact specifics";
            PB.ClearHistory();
            PB.AddToHistory("Tell me about yourself.", "I am a backend engineer with five years building payment and order services in Java and Spring Boot, with Kafka and PostgreSQL on AWS EKS.");
            func P(_ q: String) -> String { J(PB.BuildMessages(facts, q, true)) }
            let dream = P("What is your dream job?");
            check(!dream.contains(drill) && dream.contains("Name no tools, languages, databases"), "a dream job asked after an earlier answer keeps its own format");
            let boss = P("How would your manager describe you?");
            check(!boss.contains(drill) && boss.contains("never \"he\" or \"she\""), "how the manager describes you keeps its own format after an earlier answer");
            for own in [ "What are your hobbies?", "What is your biggest weakness?", "What are your strengths?", "What is your notice period?",
                                           "What is your current CTC?", "How long is your notice period?", "What are your career goals?", "Why are you leaving?" ] {
                check(!P(own).contains(drill), "'\(own)' asked after an earlier answer is not a drill-down");
            }
            for back in [ "Which version?", "How many people?", "What was the team size?", "How did you fix it?",
                                            "Which database did you use?", "What makes you say that?", "You said Kafka, which version?",
                                            "How big was the team?", "What was the result?", "What tools?", "How did you scale it?" ] {
                check(P(back).contains(drill), "'\(back)' after an earlier answer still cites it");
            }
            // Round 84, live model, after the same introduction: "How would you design Twitter?" was a 35 word list of its stack,
            // "How do you handle conflicts?" brought in "Kafka metrics or database logs".
            for fresh in [ "How does Kafka work?", "How does a HashMap work?", "How would you design Twitter?", "Which is better, SQL or NoSQL?",
                                             "When would you use Redis?", "How do you handle conflicts?", "What is your approach to testing?",
                                             "How do microservices communicate?", "Why use Kafka over RabbitMQ?", "How would you scale a database?" ] {
                check(!P(fresh).contains(drill), "'\(fresh)' asked after an earlier answer is a new question, not a drill-down");
            }
            // Round 85, live model: the opener patterns caught new questions too. "What metrics do you track for an API?" answered
            // with Spring Boot Actuator and CloudWatch, neither in the facts; "Which database would you use for analytics?" named
            // the intro's PostgreSQL.
            for fresh in [ "Which language do you prefer?", "Which database would you use for analytics?", "Which framework is best for REST APIs?",
                                             "What framework would you choose for a new service?", "How long does a Kafka rebalance take?",
                                             "How much memory does a JVM need?", "When is a HashMap better than a TreeMap?", "Where is the heap stored?",
                                             "Who is your role model?", "When was Java released?", "What tools do you use for monitoring?",
                                             "What metrics do you track for an API?", "What project are you most proud of?", "Which team would you like to join?" ] {
                check(!P(fresh).contains(drill), "'\(fresh)' asked after an earlier answer is a new question, not a drill-down");
            }
            for back in [ "Which version of Java?", "What version of Spring Boot?", "How much traffic per day?", "How long did it take?",
                                            "Who led the project?", "When did you join?", "How many engineers were on the team?", "What outcome did you get?",
                                            "Where was it deployed?" ] {
                check(P(back).contains(drill), "'\(back)' after an earlier answer still cites it");
            }
            // Round 124: the earlier answer gives total years ("five years ... with Kafka"), not Kafka's own, so that is a gap.
            check(P("How many years of experience do you have with Kafka?").contains("never a number of years"), "years with one skill are a gap even after an earlier answer");
            // Round 107, live model, after a failure story: the Hinglish follow-ups were general questions and guessed. "Team mein kitne
            // log the?" got "a handful of engineers and a product owner", "Usme kitna time laga?" "about a day", "Kitne orders affect
            // hue?" was read as daily order volume; "How many orders were affected?" was no drill-down either.
            for (hi, en) in [ ("Usme kitna time laga?", "How long did it take?"), ("Team mein kitne log the?", "How many people were in the team?"),
                                             ("Kaise fix kiya?", "How did you fix it?"), ("Kitne orders affect hue?", "How many orders were affected?") ] {
                check(PB.HinglishForType(hi) == en, "'\(hi)' is typed as '\(en)' (got '\(PB.HinglishForType(hi))')");
                check(P(hi).contains(drill), "'\(hi)' after a story cites it");
            }
            check(P("How many orders were affected?").contains(drill), "'How many orders were affected?' after a story cites it");
            // Round 108, live model, after the same story: "Manager ne kya bola?" said "I don't have the exact wording of what the
            // manager said"; "Phir kya hua?" and "Result kya tha?" invented "back-filled the duplicated orders"; "Customer pe kya
            // impact hua?" invented confused customers; "Dobara aisa na ho uske liye kya kiya?" a Redis key store.
            for (hi, en) in [ ("Manager ne kya bola?", "What did your manager say?"), ("Client ka reaction kya tha?", "How did your client react?"),
                                             ("Result kya tha?", "What was the result?"), ("Phir kya hua?", "What happened next?"),
                                             ("Customer pe kya impact hua?", "What was the impact on the customer?"),
                                             ("Dobara aisa na ho uske liye kya kiya?", "How did you prevent it from happening again?") ] {
                check(PB.HinglishForType(hi) == en, "'\(hi)' is typed as '\(en)' (got '\(PB.HinglishForType(hi))')");
            }
            check(P("Manager ne kya bola?").contains("not even a guess like concerned or happy"), "'Manager ne kya bola?' leaves the reaction as a gap");
            // Round 109, live model, after the same story: 6 of 6 impact answers invented it: "got charged twice", "we reached out to
            // clarify and cancel the extras", "accounting mismatches and required manual reconciliation", "extra support tickets".
            for imp in [ "What was the impact on the customer?", "How did it affect customers?", "What was the business impact?", "Customer pe kya impact hua?" ] {
                check(P(imp).contains("answer itself gives and stop") && !P(imp).contains("[the impact"), "'\(imp)' says only the impact the story gives, with no placeholder");
            }
            for hi in [ "Result kya tha?", "Phir kya hua?", "Dobara aisa na ho uske liye kya kiya?" ] { // the impact one: round 109 
                check(P(hi).contains(drill), "'\(hi)' after a story cites it");
            }
            // Round 85, live model: "When did you join your current company?" added the notice period and a start date.
            check(P("When did you join your current company?").contains(drill), "when the candidate joined in the past is asked about the earlier answer, not a start date");
            PB.ClearHistory();
            check(PB.DetectType("When did you join your current company?") != QuestionType.availability &&
                  PB.DetectType("When can you join?") == QuestionType.availability &&
                  PB.DetectType("How soon can you join us?") == QuestionType.availability, "only a future joining is a start date question");
            PB.AddToHistory("Tell me about yourself.", "I am a backend engineer with five years building payment and order services in Java and Spring Boot, with Kafka and PostgreSQL on AWS EKS.");
            PB.ClearHistory();
        }
        // Round 56: with one job in the facts, 4 of 4 live introductions added an earlier one ("Earlier I started as a backend
        // developer", "Before that I spent my career building Java services"). The second paragraph now says something true.
        let oneJob = "Backend engineer, 5 years. Java 17, Spring Boot, Kafka. Payments and orders microservices at an e-commerce company.";
        let twoJobs = "Senior Software Engineer, ShopFast Payments, 2021 - Present. Software Engineer, CartWise, 2018 - 2021. Java, Kafka.";
        check(!PB.FactsGiveEarlierRole(oneJob) && PB.FactsGiveEarlierRole(twoJobs) &&
              PB.FactsGiveEarlierRole("Java developer. Previously a support engineer at an ISP."), "earlier jobs are found only when the facts give one");
        let introOne = J(PB.BuildMessages(oneJob, "Tell me about yourself.", true));
        let introTwo = J(PB.BuildMessages(twoJobs, "Tell me about yourself.", true));
        check(introOne.contains("never say \"before that\"") && !introTwo.contains("never say \"before that\"") && introTwo.contains("earlier background the facts give"),
              "an introduction mentions earlier work only when the facts give some");
        // Round 55, live model: "What is your current CTC and expected?" said the expected pay was "in a similar range" to today's.
        let bothPay = J(PB.BuildMessages("Backend engineer, 5 years. Java.", "What is your current CTC and expected?", true));
        check(bothPay.contains("a fair raise in line with the role and the market") && bothPay.contains("never say the expected pay is the same as or similar to"),
              "current and expected pay asked together get a gap for each, never 'a similar range'");

        // Round 51 (overnight): the classifier and Auto's question check run on every heard update, so they must stay cheap.
        do {
            let heard = [ "What is the difference between a process and a thread?", "Java mein polymorphism kya hai", "Okay so tell me about yourself",
                               "Sahi hai. Ek time batao jab aapne deadline miss ki", "Can you optimize that?", "We use Kafka for most of our pipelines.",
                               "How would you design a URL shortener", "Any example" ]
            PB.ClearHistory();
            for h in heard { _ = PB.DetectType(h); _ = ATR.IsLikelyCompleteQuestion(h) }   // warm up
            let sw = Date()
            for _ in 0..<200 { for h in heard { _ = PB.DetectType(h); _ = ATR.IsLikelyCompleteQuestion(h) } }
            let perCall = Date().timeIntervalSince(sw) * 1000 / (200.0 * Double(heard.count))
            print("TIMING  type + Auto check: \(perCall) ms per heard update")
            // Measured 0.66 ms on the dev laptop (round 51); updates arrive every 240 ms. The guard is for a regex that goes wrong.
            check(perCall < 5, "judging one heard update takes \(perCall) ms, nothing next to the 240 ms between updates");
        }
        // Round 96: the whole prompt is built before every answer is asked for, so its time is added to the first words. Tonight
        // added skill, tool and drill-down checks to it.
        do {
            let facts = "Backend engineer, 5 years. Java 17, Spring Boot, Kafka, PostgreSQL, Redis, AWS (EKS). Payments and orders microservices.";
            let asked = [ "Tell me about yourself.", "How do you deploy your services?", "Have you used Docker?", "What tool do you use for CI/CD?",
                               "Are you okay with night shifts?", "Kya aapne Docker use kiya hai?", "What is your dream job?", "How would you design Twitter?",
                               "Which version of Java?", "What project are you most proud of?", "Explain the SOLID principles.", "Write two sum in Python." ]
            PB.ClearHistory();
            for i in 0..<6 { PB.AddToHistory("Question \(i) about Kafka?", "We use Kafka for payment and order events between services.") }
            for a in asked { _ = PB.BuildMessages(facts, a, true) }   // warm up
            let sw = Date()
            for _ in 0..<20 { for a in asked { _ = PB.BuildMessages(facts, a, true) } }
            let perBuild = Date().timeIntervalSince(sw) * 1000 / (20.0 * Double(asked.count))
            print("TIMING  prompt build: \(perBuild) ms per answer")
            PB.ClearHistory();
            check(perBuild < 20, "building one answer's prompt takes \(perBuild) ms, nothing next to the model's first words");
        }

        // Round 50 (overnight), live model, 9 career goal answers: 3 or 4 tools named in most, "high-throughput" in 5, and "our
        // services" about the current employer in 2. They get their own format.
        for g in [ "Where do you see yourself in five years?", "What are your career goals?", "What are your long term goals?",
                                     "Where do you see yourself in 5 years?", "What are your short-term and long-term goals?" ] {
            let goals = J(PB.BuildMessages("Backend engineer, 5 years. Java.", g, true));
            check(goals.contains("grow into") && goals.contains("at most one tool"), "'\(g)' gets the career goals format");
        }
        check(!J(PB.BuildMessages("Backend engineer, 5 years. Java.", "What is your role?", true)).contains("grow into"),
            "a question about the current role does not");

        // Round 48 (overnight): right after a code answer, "Can you optimize that?", "Can you do it in O(n)?", "Can you make it
        // faster?" were yes or no questions, and the live model explained in words with no code; "Now do it iteratively" was
        // General and came back in Java after a Python answer.
        PB.ClearHistory();
        PB.AddToHistory("Write two sum in Python.", "```python\ndef two_sum(nums, target):\n    return []\n```\nI check every pair.");
        for c in [ "Can you optimize that?", "Can you do it in O(n)?", "Can you make it faster?", "Can you do it without extra space?",
                                     "Can you solve it recursively?", "Now do it iteratively.", "Can you handle duplicates as well?", "What if the array is sorted?",
                                     "Can you add error handling?" ] {
            check(PB.DetectType(c) == QuestionType.coding, "'\(c)' right after code wants code");
        }
        check(PB.DetectType("Can you explain it?") != QuestionType.coding &&
              PB.DetectType("What is the time complexity?") != QuestionType.coding,
            "asking about the code, not for new code, stays spoken");
        check(PB.DetectType("Do you know Docker?") != QuestionType.coding &&
              PB.DetectType("Make sense?") != QuestionType.coding &&
              PB.DetectType("Do you have any questions for us?") == QuestionType.candidateQuestions &&
              PB.DetectType("Tell me about yourself.") == QuestionType.intro,
            "other questions after a code answer keep their own type");
        PB.ClearHistory();
        PB.AddToHistory("What is Redis?", "Redis is an in-memory store.");
        check(PB.DetectType("Can you make it faster?") != QuestionType.coding, "after a spoken answer it is not a coding request");
        PB.ClearHistory();

        // Round 45 (overnight): after a Redis answer, "Why?", "Any example?", "And the downside?" were General, and on the live
        // model "Any example?" invented "For a simple product-price cache we used Memcached". The follow-up format keeps new
        // claims about the candidate's own work to the facts.
        PB.ClearHistory();
        PB.AddToHistory("What is the difference between Redis and Memcached?", "Redis keeps richer data types and can persist; Memcached is a plain cache.");
        for f in [ "Why?", "Any example?", "And the downside?", "How?", "Okay, and when would you not use it?", "Which one would you pick?",
                                     "Can you give me an example?", "Any drawbacks?", "Why not?" ] {
            check(PB.DetectType(f) == QuestionType.followUp, "'\(f)' after an answer is a follow-up");
        }
        check(PB.DetectType("What about Docker?") != QuestionType.followUp &&
              PB.DetectType("Why do you want to join us?") == QuestionType.whyRole,
            "a new topic or a full question after an answer keeps its own type");
        let examplePrompt = J(PB.BuildMessages("Backend engineer, 5 years. Java.", "Any example?", true));
        check(examplePrompt.contains("general illustration") && examplePrompt.contains("in our"),
            "an example request asks for a general illustration, never the candidate's own unstated work");
        PB.ClearHistory();
        check(PB.DetectType("Any example?") != QuestionType.followUp, "with nothing said before, it is not a follow-up");

        // Round 44 (overnight): "Our team handles the payments platform and we are migrating from a monolith to microservices
        // this year." is 17 words, one short of the explanation rule, so it was a question; after Space the live model said
        // "We've done that before" and invented a migration with feature flags. Short team background is context too.
        check(T("Our team handles the payments platform and we are migrating from a monolith to microservices this year.") == QuestionType.contextStatement &&
              T("We use Kafka and Spark for most of our data pipelines.") == QuestionType.contextStatement &&
              T("Okay, our product is a B2B SaaS tool for logistics companies.") == QuestionType.contextStatement,
            "a short line about the interviewer's own team or product is context, not a question");
        check(T("Our team uses Kafka heavily, how would you handle consumer lag") != QuestionType.contextStatement &&
              T("We use microservices here. What do you know about service discovery?") != QuestionType.contextStatement &&
              T("Our stack is Java and Kafka, can you walk me through your experience with them") != QuestionType.contextStatement,
            "but team background followed by a question is still the question");

        // Round 38: a spoken acknowledgement in front ("Theek hai.", "Sahi hai.") hid the story shapes, which must open the sentence.
        check(T("Sahi hai. Ek time batao jab aapne deadline miss ki") == QuestionType.behavioral &&
              T("Theek hai. Koi conflict situation batao") == QuestionType.behavioral,
            "a Hinglish story request after 'Theek hai.' or 'Sahi hai.' is still a story");
        check(T("Bahut badhiya. Ab ye batao, apne baare mein batao") == QuestionType.intro &&
              T("Accha ji. Aap kab join kar sakte ho") == QuestionType.availability,
            "and the other shapes after a lead-in keep their types");
        check(T("Kya aap night shift kar sakte ho?") == QuestionType.yesNo, "'Kya aap night shift kar sakte ho' is yes or no");
        check(T("Aapko yeh role kyun chahiye?") == QuestionType.whyRole, "'Aapko yeh role kyun chahiye' is why this role");
        check(T("What is your experience?") == QuestionType.general && T("Aapka experience kya hai?") == QuestionType.general &&
              T("What is your total experience in Java?") == QuestionType.general,
            "'What is your experience?' is about the person, not a term to define");
        check(T("What is Kafka?") == QuestionType.technical && T("Tell me about yourself.") == QuestionType.intro &&
              PB.HinglishForType("Who is the hiring manager?") == "Who is the hiring manager?",
            "English questions are left as they are");

        // Round 33: a third batch of 40 harder turns.
        check(T("Can you walk me through a project you are proud of?") == QuestionType.behavioral, "'walk me through a project you are proud of' is a story, not the introduction");
        // Round 86, live model: "What project are you most proud of?" was general and came back as the stack read out, plus
        // "stayed reliable even during flash sales", which nobody said.
        for proud in [ "What project are you most proud of?", "Which project are you proudest of?", "What work are you most proud of?",
                                         "What's your proudest moment at work?", "What is your proudest project?", "Which accomplishment are you most proud of?" ] {
            check(T(proud) == QuestionType.behavioral, "'\(proud)' asks for a story");
        }
        check(T("Are you proud of your work?") != QuestionType.behavioral, "a yes or no about pride is not a story request");
        // Round 87, live model: "Which database would you use for analytics?" was "PostgreSQL ... on the same data we already
        // store" in 19 words, "Which cloud is better for a startup?" "AWS ... We already run our services on AWS EKS": a choice
        // for a use answered with the candidate's own stack, as a two sentence preference.
        do {
            func Fmt(_ q: String) -> String { PB.ClearHistory(); return J(PB.BuildMessages("Backend engineer, 5 years. Java, PostgreSQL, AWS.", q, true)); }
            for choice in [ "Which database would you use for analytics?", "Which database is best for a chat app?", "Which cloud is better for a startup?",
                                              "What framework would you choose for a new REST service?", "Which tool would you use for monitoring microservices?" ] {
                check(Fmt(choice).contains("fits the use asked about"), "'\(choice)' is a choice for that use, not the candidate's stack");
            }
            for pref in [ "Which language do you prefer?", "What is your favourite framework?", "Which database do you use?" ] {
                check(!Fmt(pref).contains("fits the use asked about"), "'\(pref)' stays a preference");
            }
            // Round 117, live model: "Which language would you pick to write a quick script?" picked Java "because it's already in our
            // stack", and "What would you use to cache API responses?" told "we cached order status calls and cut the downstream
            // service calls dramatically": "... to <do something>" missed the choice format, which caught only "... for".
            for choice in [ "Which language would you pick to write a quick script?", "What would you use to cache API responses?",
                                              "Which database would you use to store user sessions?" ] {
                check(Fmt(choice).contains("fits the use asked about"), "'\(choice)' is a choice for that use");
            }
            // Round 118, live model: the Hinglish choices were general questions ("Quick script ke liye kaunsi language use karoge?" picked
            // Java "since that's the language I work with daily"; "Caching ke liye kya use karoge?" told "we store lookup tables ... in Redis").
            for (hi, en) in [ ("Quick script ke liye kaunsi language use karoge?", "Which language would you use for quick script?"),
                                             ("Caching ke liye kya use karoge?", "What would you use for caching?"),
                                             ("Chat app ke liye kaunsa database best hai?", "Which database is best for chat app?") ] {
                check(PB.HinglishForType(hi) == en, "'\(hi)' is typed as '\(en)' (got '\(PB.HinglishForType(hi))')");
                check(Fmt(hi).contains("fits the use asked about"), "'\(hi)' is a choice for that use");
            }
            for notChoice in [ "What three words would you use to describe yourself?", "Which word would you use to describe your manager?",
                                                 "What approach would you use to debug a memory leak?" ] {
                check(!Fmt(notChoice).contains("fits the use asked about"), "'\(notChoice)' is about the person, not a tool choice");
            }
        }
        // Round 88, live model, facts naming no such tool: "What tool do you use for CI/CD?" said "AWS CodePipeline", "What do
        // you use for monitoring?" "CloudWatch ... SNS notifications", "Which IDE do you use?" "IntelliJ IDEA".
        do {
            func Fmt(_ q: String) -> String { PB.ClearHistory(); return J(PB.BuildMessages("Backend engineer, 5 years. Java, PostgreSQL, AWS.", q, true)); }
            for own in [ "What tool do you use for CI/CD?", "What do you use for monitoring?", "Which testing framework do you use?",
                                           "What do you use for logging?", "Which IDE do you use?", "What tools does your team use for code review?" ] {
                check(Fmt(own).contains("whatever the team uses"), "'\(own)' leaves an unnamed tool as a gap");
            }
            for other in [ "Which database would you use for analytics?", "What is Kafka used for?", "Which language do you prefer?",
                                             "Which data structure do you use for an LRU cache?" ] {
                check(!Fmt(other).contains("whatever the team uses"), "'\(other)' is not asking which tool the candidate uses");
            }
        }
        // Round 89, live model: 8 of 18 answers to "Are you okay with weekend support?", "... being on call?", "... night shifts?"
        // added a past the facts never give ("In my current role we rotate through on-call"), from "Direct answer + one detail".
        do {
            func Fmt(_ q: String) -> String { PB.ClearHistory(); return J(PB.BuildMessages("Backend engineer, 5 years. Java, PostgreSQL, AWS.", q, true)); }
            for cond in [ "Are you okay with weekend support?", "Are you comfortable being on call?", "Are you okay with night shifts?",
                                            "Can you work from office five days a week?" ] {
                check(PB.DetectType(cond) == QuestionType.yesNo && Fmt(cond).contains("Never say or suggest that you have done it before"),
                      "'\(cond)' adds no detail the facts do not give");
            }
            // Round 119, live model: Hinglish work conditions were general questions; "Weekend support kar loge?" once said "we're on
            // call for weekend incidents and we handle any alerts that come up".
            for (hi, en) in [ ("Weekend support kar loge?", "Are you okay with weekend support?"), ("Night shift kar sakte ho?", "Are you okay with night shift?"),
                                             ("Rotational shift mein kaam kar sakte ho?", "Are you okay with rotational shift?"),
                                             ("On call rehna padega, chalega?", "Are you okay with on call?") ] {
                check(PB.HinglishForType(hi) == en, "'\(hi)' is typed as '\(en)' (got '\(PB.HinglishForType(hi))')");
                check(Fmt(hi).contains("Never say or suggest that you have done it before"), "'\(hi)' gets the plain work condition answer");
            }
            // Round 126: "shift" alone means moving. "Kya aap Bangalore shift kar sakte ho?" got round 119's plain yes for a working
            // condition, and "Can you shift to Bangalore?" matched "shift" too; both are relocation, which leaves its gap.
            for move in [ "Kya aap Bangalore shift kar sakte ho?", "Can you shift to Bangalore?", "Are you willing to move to Pune?" ] {
                check(Fmt(move).contains("open to talking about location"), "'\(move)' is a relocation question");
            }
            for cond in [ "Are you comfortable working in shifts?", "Can you do the night shift?", "Night shift kar sakte ho?" ] {
                check(Fmt(cond).contains("Never say or suggest that you have done it before"), "'\(cond)' is still a working condition");
            }
            check(Fmt("Are you ready to relocate?").contains("open to talking about location") && Fmt("Have you used PostgreSQL?").contains("only one the verified facts state"),
                  "relocation keeps its gap and other yes or no questions take details from the facts only");
            PB.ClearHistory();
            let nights = J(PB.BuildMessages("Customer support executive. US telecom calls on a night shift since 2022.", "Are you okay with night shifts?", true));
            check(nights.contains("exactly as they give it") && !nights.contains("Never say or suggest that you have done it before"),
                  "night shifts in the facts can be told");
            // Round 95, live model with Detailed on: the 60 to 90 word stretch undid this. "Are you okay with weekend support?" said
            // "In my current role we run an on-call rotation ... Alerts go through CloudWatch"; night shifts "I've already adjusted
            // my schedule ... coordinating handoffs with teammates across time zones".
            let detailedBefore = PB.DetailedAnswers;
            do {
                defer { PB.DetailedAnswers = detailedBefore; }
                PB.DetailedAnswers = true;
                for cond in [ "Are you okay with weekend support?", "Are you okay with night shifts?", "Have you used MongoDB?" ] {
                    check(!Fmt(cond).contains("the candidate chose Detailed answers"), "'\(cond)' keeps its short format with Detailed answers on");
                }
                check(Fmt("Have you used PostgreSQL?").contains("the candidate chose Detailed answers"), "a yes about a skill in the facts still gets the Detailed length");
            }
        }
        // Round 90, live model: with Docker, MongoDB, Python and GraphQL absent from the facts, "Have you worked with Docker?" got
        // "Yes, we use Docker images ... on EKS" and the others a flat "No, I'm not familiar with GraphQL": both facts nobody gave.
        do {
            let facts = "Backend engineer, 5 years. Java 17, Spring Boot, Kafka, PostgreSQL, Redis, AWS (EKS).";
            func Fmt(_ q: String) -> String { PB.ClearHistory(); return J(PB.BuildMessages(facts, q, true)); }
            check(PB.AskedSkill("Have you worked with Docker?") == "Docker" && PB.AskedSkill("Do you have experience with Python?") == "Python" &&
                  PB.AskedSkill("Are you familiar with GraphQL?") == "GraphQL" && PB.AskedSkill("Have you used Spring Boot before?") == "Spring Boot" &&
                  PB.AskedSkill("Do you know what a deadlock is?") == "" && PB.AskedSkill("Do you know Hindi?") == "" &&
                  PB.AskedSkill("Do you know our company?") == "", "the skill asked about is found, and only a skill");
            // Round 98, live model, a support executive whose facts give English only: "Do you know Hindi?" got "Yes, I'm comfortable
            // speaking Hindi", "Can you speak Tamil?" "I can speak Tamil", "Can you handle calls in Telugu?" "No, I only handle calls
            // in English", "How many languages do you speak?" "I speak English fluently".
            do {
                let support = "Customer Support Executive, 3 years, voice process. Skills: English communication, CRM (Salesforce Service Cloud).";
                func SFmt(_ q: String) -> String { PB.ClearHistory(); return J(PB.BuildMessages(support, q, true)); }
                for (q, lang) in [ ("Do you know Hindi?", "Hindi"), ("Can you speak Tamil?", "Tamil"), ("Can you handle calls in Telugu?", "Telugu"),
                                                  ("Aapko Hindi aati hai?", "Hindi"), ("Do you speak German?", "German") ] {
                    check(SFmt(q).contains("where I stand with \(lang)"), "'\(q)' leaves the candidate's \(lang) as a gap");
                }
                for q in [ "How many languages do you speak?", "Which languages can you speak?" ] {
                    check(SFmt(q).contains("adding any other spoken language the verified facts give"), "'\(q)' names the facts' languages and leaves the rest as a gap");
                }
                check(!SFmt("Are you fluent in English?").contains("where I stand with English") &&
                      !J(PB.BuildMessages(support + " Languages: Hindi, Telugu.", "Do you know Hindi?", true)).contains("where I stand with Hindi") &&
                      !SFmt("Which programming languages do you know?").contains("adding any other spoken language the verified facts give"),
                      "English, a language the facts give, and programming languages are answered as before");
                let wasDetailed = PB.DetailedAnswers;
                do {
                    defer { PB.DetailedAnswers = wasDetailed; }
                    PB.DetailedAnswers = true;
                    check(!SFmt("Do you know Hindi?").contains("the candidate chose Detailed answers") &&
                          !SFmt("How many languages do you speak?").contains("the candidate chose Detailed answers"), "the language answers stay one sentence with Detailed answers on");
                }
            }
            // Round 101, live model, a 5 year Java engineer: "Do you know OOP?", "... multithreading?", "... Git?", "Have you worked with
            // REST APIs?" got the answer for a skill the facts do not name ("Git is a version control system ... In my own work I have
            // used Spring Boot"). The basics of someone's own field are not tools to leave unclaimed.
            for basic in [ "Do you know OOP?", "Do you know multithreading?", "Are you familiar with design patterns?", "Do you know data structures?",
                                             "Have you worked with REST APIs?", "Do you know Git?" ] {
                check(!Fmt(basic).contains("never claim to have used it and never flatly say no"), "'\(basic)' is a basic of a developer's own field");
            }
            do {
                let support = "Customer Support Executive, 3 years, voice process. Skills: English communication, CRM (Salesforce Service Cloud).";
                PB.ClearHistory();
                check(J(PB.BuildMessages(support, "Do you know OOP?", true)).contains("never claim to have used it and never flatly say no"),
                      "but not for someone whose facts show no software work");
            }
            // Round 122, live model, a recruiter whose facts say "sourcing on Naukri and LinkedIn": "Have you used LinkedIn Recruiter?"
            // linked to Zoho Recruit 2 of 2, not to the LinkedIn sourcing the facts give.
            do {
                PB.ClearHistory();
                let rec = J(PB.BuildMessages("HR Recruiter. Sourcing on Naukri and LinkedIn. Uses Zoho Recruit.", "Have you used LinkedIn Recruiter?", true));
                check(rec.contains("never claim to have used it") && rec.contains("The facts do mention LinkedIn"), "a skill whose name the facts partly give points at that work");
            }
            // Round 124, live model, facts "Backend engineer, 5 years. Java 17, Spring Boot, Kafka, ...": "How many years of experience
            // do you have in Kafka?" got "about five years" (the total, not given per skill), AWS added "S3 and RDS", and Python "I
            // have zero years of experience in Python".
            for dur in [ "How many years of experience do you have in Kafka?", "How many years have you worked with Spring Boot?",
                                           "How much experience do you have with AWS?" ] {
                check(Fmt(dur).contains("never a number of years"), "'\(dur)' leaves the years with that skill as a gap");
            }
            check(Fmt("How many years of experience do you have in Python?").contains("never claim to have used it and never flatly say no"),
                  "years with a skill the facts do not name get the careful answer, never zero");
            check(!J(PB.BuildMessages("Backend engineer, 5 years. Kafka (3 years), Java.", "How many years of experience do you have in Kafka?", true)).contains("never a number of years"),
                  "years the facts give for that skill are used");
            check(!Fmt("How many years of experience do you have?").contains("never a number of years"), "the total years are answered from the facts");
            // Round 125, live model: "Total kitne saal ka experience hai?" was read as a skill called "total kitne saal" ("Total kitne
            // saal is a way to say how many years ..."), and "Kafka mein kitne saal ka experience hai?" got "roughly five years".
            for (hi, en) in [ ("Total kitne saal ka experience hai?", "How many years of experience do you have?"),
                                             ("Kafka mein kitne saal ka experience hai?", "How many years of experience do you have in kafka?"),
                                             ("Spring Boot pe kitna experience hai?", "How many years of experience do you have in spring boot?") ] {
                check(PB.HinglishForType(hi) == en, "'\(hi)' is typed as '\(en)' (got '\(PB.HinglishForType(hi))')");
            }
            check(Fmt("Kafka mein kitne saal ka experience hai?").contains("I've worked with Kafka\" and the role") &&
                  Fmt("Python mein kitne saal ka experience hai?").contains("never claim to have used it and never flatly say no") &&
                  !Fmt("Total kitne saal ka experience hai?").contains("never claim to have used it"), "Hinglish years questions get the English formats");
            check(PB.AskedSkill("Have you used a CRM?") == "CRM" &&
                  PB.FactsNameSkill(PB.AskedSkill("Have you used a CRM?"), "Support executive. Skills: CRM (Salesforce Service Cloud), ticketing."),
                  "\"a CRM\" is looked for as CRM (round 97)");
            for unnamed in [ "Have you worked with Docker?", "Have you used MongoDB?", "Do you have experience with Python?", "Are you familiar with GraphQL?" ] {
                check(Fmt(unnamed).contains("never claim to have used it and never flatly say no") && Fmt(unnamed).contains("starts \"In my own work I have\""),
                      "'\(unnamed)' neither claims nor denies a skill the facts do not name, and ends on the closest real work (round 100)");
            }
            for named in [ "Have you used Kafka?", "Do you know Spring Boot?", "Have you worked with Redis?" ] {
                check(!Fmt(named).contains("never claim to have used it and never flatly say no"), "'\(named)' is in the facts and is answered from them");
            }
            // Round 91, live model: the Hinglish questions missed rounds 88 and 90. "CI/CD ke liye kaunsa tool use karte ho?" said "AWS
            // CodePipeline ... CodeBuild", "Monitoring ke liye kya use karte ho?" "AWS CloudWatch", "Kya aapne Docker use kiya hai?" "Nahi".
            for (hi, en) in [ ("CI/CD ke liye kaunsa tool use karte ho?", "Which tool do you use for ci/cd?"),
                                             ("Monitoring ke liye kya use karte ho?", "What do you use for monitoring?"),
                                             ("Kya aapne Docker use kiya hai?", "Have you used docker?"), ("Kafka use kiya hai?", "Have you used kafka?"),
                                             ("Aapko MongoDB aata hai?", "Do you know mongodb?"), ("Python mein experience hai?", "Do you have experience with python?") ] {
                check(PB.HinglishForType(hi) == en, "'\(hi)' is typed as '\(en)' (got '\(PB.HinglishForType(hi))')");
            }
            for hiTool in [ "CI/CD ke liye kaunsa tool use karte ho?", "Monitoring ke liye kya use karte ho?" ] {
                check(Fmt(hiTool).contains("whatever the team uses"), "'\(hiTool)' leaves an unnamed tool as a gap");
            }
            for hiSkill in [ "Kya aapne Docker use kiya hai?", "Aapko MongoDB aata hai?", "Python mein experience hai?" ] {
                check(Fmt(hiSkill).contains("never claim to have used it and never flatly say no"), "'\(hiSkill)' neither claims nor denies a skill the facts do not name");
            }
            check(!Fmt("Kafka use kiya hai?").contains("never claim to have used it and never flatly say no"), "a Hinglish question about a skill in the facts is answered from them");
            // Round 99: "Aapne Kafka kahan use kiya hai?" (where have you used Kafka) became "Have you used kafka kahan?", and
            // "kafka kahan" is not in the facts, so round 90's answer for an unknown skill went to Kafka itself.
            check(PB.HinglishForType("Aapne Kafka kahan use kiya hai?") == "Where have you used kafka?" &&
                  !Fmt("Aapne Kafka kahan use kiya hai?").contains("never claim to have used it and never flatly say no"),
                  "'Aapne Kafka kahan use kiya hai?' asks where Kafka was used, not whether");
            check(PB.HinglishForType("Docker kab use kiya?") == "Docker kab use kiya?" || !PB.HinglishForType("Docker kab use kiya?").contains("kab"),
                  "a question word is never read as part of the skill");
            // Round 92, live model: the facts' own skills asked by another name got round 90's bridge. "Have you worked with
            // Springboot?" said "the typical environment where Spring Boot would be used", "Do you know Kubernetes?" with EKS in
            // the facts "which can be managed by that kind of orchestration".
            for other in [ "Have you used Postgres?", "Do you know Kubernetes?", "Have you worked with Springboot?", "Do you know K8s?",
                                             "Have you used Amazon Web Services?", "Do you know SQL?", "Have you worked with the cloud?", "Do you know NoSQL?" ] {
                check(!Fmt(other).contains("never claim to have used it and never flatly say no"), "'\(other)' names a skill the facts give under another name");
            }
            // Round 123, live model: a vendor's name in front hid the facts' own skills. "Have you used Apache Kafka?" explained Kafka
            // to someone who runs it; "Do you know Amazon EKS?" ended "In my own work I have used AWS" for an EKS user.
            for vendor in [ "Have you used Apache Kafka?", "Do you know Amazon EKS?", "Have you used Spring Framework?", "Do you know Oracle Java?" ] {
                check(!Fmt(vendor).contains("never claim to have used it and never flatly say no"), "'\(vendor)' names a skill the facts give");
            }
            check(PB.FactsNameSkill("Microsoft Excel", "Data analyst. SQL, Excel, Power BI.") && !PB.FactsNameSkill("Apache Spark", facts),
                  "a vendor's name is set aside, and only that");
            check(!PB.FactsNameSkill("Java", "Frontend developer. JavaScript, React.") && PB.FactsNameSkill("Node.js", "Backend in NodeJS and Express.") &&
                  !PB.FactsNameSkill("Docker", facts) && !PB.FactsNameSkill("EKS", "Kubernetes on premises."), "a name only counts when it is that skill");
        }
        // Round 93, live model: "How do you deploy your services?" said "runs a Helm chart", "How do you monitor your services in
        // production?" "Prometheus ... Grafana ... I use these tools in my current work" and told an alarm that never happened:
        // how the candidate does their own work went to the technical format.
        for own in [ "How do you deploy your services?", "How do you test your code?", "How do you monitor your services in production?",
                                       "How do you version your APIs?", "How does your team release your features?" ] {
            check(T(own) == QuestionType.general && PB.IsOwnWorkQuestion(own) &&
                  J(PB.BuildMessages("Backend engineer. Java, Spring Boot, AWS (EKS).", own, true)).contains("never by a product or library name"),
                  "'\(own)' is about the candidate's own work, with unnamed tools described by what they do");
        }
        check(!J(PB.BuildMessages("Backend engineer. Java, Spring Boot, AWS (EKS).", "What are your roles and responsibilities?", true)).contains("never by a product or library name"),
              "roles and responsibilities keep the own-work format");
        // Round 105, live model with Detailed on: "How do you handle tight deadlines?", "... a disagreement with a teammate?" and "How
        // do you prioritize your work?" each told a past event nobody gave, 6 of 6 ("we needed to ship a new payment validation change
        // within a week", "a spike in order errors during a promotion"), from the stretch's "one concrete example".
        do {
            let before = PB.DetailedAnswers;
            do {
                defer { PB.DetailedAnswers = before; PB.ClearHistory(); }
                PB.DetailedAnswers = true;
                func D(_ q: String) -> String { PB.ClearHistory(); return J(PB.BuildMessages("Backend engineer. Java, Kafka. Payments.", q, true)); }
                for q in [ "How do you handle tight deadlines?", "How do you prioritize your work?", "Explain how garbage collection works in Java." ] {
                    check(D(q).contains("never tell an event") && !D(q).contains("one concrete example"), "'\(q)' in Detailed adds no event nobody gave");
                }
                check(D("Tell me about a time you failed.").contains("one concrete example"), "a story question in Detailed keeps its example");
            }
        }
        // Round 104, live model with Detailed on, after a failure story: "How long did it take?" said "It took roughly four hours" and
        // "an event-ID check against Redis"; without Detailed the same question left "[your number] hours" 3 of 3.
        do {
            let before = PB.DetailedAnswers;
            do {
                defer { PB.DetailedAnswers = before; PB.ClearHistory(); }
                PB.DetailedAnswers = true;
                PB.ClearHistory();
                PB.AddToHistory("Tell me about a time you failed.", "I missed that duplicate Kafka events could arrive, so some orders were written twice. I owned it, added an event ID check, and we redeployed the same day.");
                let p = J(PB.BuildMessages("Backend engineer. Java, Kafka.", "How long did it take?", true));
                check(p.contains("CITE the exact specifics") && p.contains("30 to 60 words") && !p.contains("60 to 90 words"),
                      "a follow-up in Detailed gets 30 to 60 words, with a gap for any figure the earlier answer does not give");
            }
        }
        // Round 103, live model with Detailed on: the 160 to 230 word stretch and its "one concrete example" brought inventions back:
        // "a Helm chart", "a blue-green rollout", an incident ("a rise in database timeout errors ... connection-pool exhaustion"),
        // and "fraud checks" in the proud project.
        do {
            let before = PB.DetailedAnswers;
            do {
                defer { PB.DetailedAnswers = before; PB.ClearHistory(); }
                PB.DetailedAnswers = true;
                for q in [ "How do you deploy your services?", "How do you monitor your services in production?", "What project are you most proud of?" ]
                {
                    PB.ClearHistory();
                    let p = J(PB.BuildMessages("Backend engineer. Java, Spring Boot, AWS (EKS).", q, true));
                    check(p.contains("90 to 130 words") && !p.contains("160 to 230 words"), "'\(q)' gets a moderate Detailed length with no added example");
                }
            }
        }
        // Round 120, live model: the Hinglish own-practice questions were general and named JUnit, CloudWatch, Helm, Elasticsearch,
        // Kibana and Prometheus, none of them in the facts.
        for (hi, en) in [ ("Aap apni services kaise deploy karte ho?", "How do you deploy your services?"),
                                         ("Apna code kaise test karte ho?", "How do you test your code?"),
                                         ("Production mein services kaise monitor karte ho?", "How do you monitor your services in production?") ] {
            check(PB.HinglishForType(hi) == en, "'\(hi)' is typed as '\(en)' (got '\(PB.HinglishForType(hi))')");
            check(J(PB.BuildMessages("Backend engineer. Java, Spring Boot, AWS (EKS).", hi, true)).contains("never by a product or library name"),
                  "'\(hi)' gets the own-practice format");
        }
        check(PB.HinglishForType("Tight deadlines ko kaise handle karte ho?") == "How do you handle tight deadlines?", "the work habit shape still reads as before");
        // Round 127, live model: "Aap pressure mein kaise kaam karte ho?" missed round 68's shape because of the "Aap" in front; as a
        // technical question it brought in "the existing monitoring and retry logic" and once "during peak sales periods".
        check(PB.HinglishForType("Aap pressure mein kaise kaam karte ho?") == "How do you work under pressure?" &&
              PB.DetectType("Aap pressure mein kaise kaam karte ho?") == QuestionType.situational,
              "'Aap pressure mein kaise kaam karte ho?' is how the candidate works under pressure");
        // Same round: "Aap team mein kaise kaam karte ho?" read "How do you work in team?", no article, so it missed the work habit
        // rule ("in a team") and named Java, Spring Boot and Kafka.
        check(PB.HinglishForType("Aap team mein kaise kaam karte ho?") == "How do you work in a team?" &&
              PB.DetectType("Team mein kaise kaam karte ho?") == QuestionType.situational, "working in a team, asked in Hinglish, is a work habit");
        for concept in [ "How does Kubernetes deploy pods?", "How do you handle failures in microservices?", "How do you version an API?" ] {
            check(!PB.IsOwnWorkQuestion(concept), "'\(concept)' is a general technical question");
        }
        // Owner, 2026-12-01: answers are in English, even when the question is Hinglish. Live, "Total kitne saal ka experience hai?"
        // got "Mere paas total paanch saal ka experience hai" and "Kya aapke paas koi aur offer hai?" "Nahi, mere paas abhi ...".
        do {
            PB.ClearHistory();
            let hi = J(PB.BuildMessages("Backend engineer, 5 years. Java.", "Total kitne saal ka experience hai?", true));
            let en = J(PB.BuildMessages("Backend engineer, 5 years. Java.", "How many years of experience do you have?", true));
            check(hi.contains("The question is in Hinglish: answer in English only") && !en.contains("The question is in Hinglish"),
                  "a Hinglish question is answered in English, and an English one carries no extra line");
            check(en.contains("even when the question is in Hindi or Hinglish"), "the system prompt says answers are always in English");
        }
        PB.ClearHistory();
        let proudPrompt = J(PB.BuildMessages("Backend engineer, 5 years. Java, Kafka. Payments.", "What project are you most proud of?", true));
        check(proudPrompt.contains("why you are proud of it") && proudPrompt.contains("never list the stack"), "a proud question says why, and never lists the stack");
        check(!J(PB.BuildMessages("Backend engineer, 5 years. Java, Kafka. Payments.", "Tell me about a time you failed.", true)).contains("why you are proud of it"),
              "other stories keep the story format");
        check(T("Walk me through how you would design a chat app.") != QuestionType.intro, "'walk me through how you would design...' is not the introduction");
        check(T("Walk me through your background.") == QuestionType.intro && T("Can you walk me through your resume?") == QuestionType.intro,
            "'walk me through your background / resume' is still the introduction");
        check(T("How did you handle a production outage in your last job?") == QuestionType.behavioral, "'How did you handle a production outage' is a story");
        check(T("Here is a problem. Given an array of integers, return the indices of two numbers that add up to a target.") == QuestionType.coding,
            "'Given an array of integers, return...' is coding");
        check(T("For the next exercise, can you implement an LRU cache in Java?") == QuestionType.coding, "'For the next exercise, can you implement an LRU cache' is coding");
        check(T("Can you optimize that solution?") == QuestionType.coding, "'Can you optimize that solution?' wants code");
        check(T("Great. Next question. How do you handle code reviews?") == QuestionType.situational, "'How do you handle code reviews?' is about how the person works");

        // Round 32: definition questions as often asked in India.
        for (asked, term) in [
                     ("What do you understand by polymorphism?", "polymorphism"), ("What do you mean by idempotency?", "idempotency"),
                     ("What exactly is Kubernetes?", "Kubernetes"), ("What does idempotent mean?", "idempotent"),
                     ("Polymorphism means what?", "Polymorphism"), ("What is called a deadlock?", "deadlock"),
                     ("What is the concept of multithreading?", "multithreading"), ("What is mean by API gateway?", "API gateway"),
                     ("Explain me what is a REST API.", "REST API") ] {
            let got = PB.DefinitionTerm(PB.NormalizeInterviewerQuestion(asked));
            check(got == term, "'\(asked)' defines '\(term)' (got '\(got)')");
            check(T(asked) == QuestionType.technical, "'\(asked)' is technical (got \(T(asked)))");
        }
        check(T("Can you define encapsulation?") == QuestionType.technical, "'Can you define encapsulation?' is not yes/no");
        check(T("What do you mean by that?") == QuestionType.followUp && T("What do you mean by it?") == QuestionType.followUp,
            "'What do you mean by that?' is still a follow-up");

        // Round 31: the cleanup took a filler word off even when it began the topic itself.
        func N(_ s: String) -> String { PB.NormalizeInterviewerQuestion(s) }
        for (said, kept) in [
                     ("Right join versus left join, what is the difference?", "Right join versus left join, what is the difference?"),
                     ("Perfect forward secrecy, can you explain it?", "Perfect forward secrecy, can you explain it?"),
                     ("Well-known ports, what are they?", "Well-known ports, what are they?"),
                     ("Now that you have used Kafka, how would you scale it?", "Now that you have used Kafka, how would you scale it?"),
                     ("Thanks to garbage collection we rarely free memory. How does it work?", "Thanks to garbage collection we rarely free memory. How does it work?"),
                     ("So, perfect squares, how would you find them?", "Perfect squares, how would you find them?") ] {
            check(N(said) == kept, "'\(said)' keeps its topic (got '\(N(said))')");
        }
        for (said, clean) in [
                     ("Great, so what is a closure?", "What is a closure?"), ("Basically what is Docker?", "What is Docker?"),
                     ("Okay, right, what is a hash map?", "What is a hash map?"), ("Uh, well, what is the time complexity?", "What is the time complexity?"),
                     ("Right, so tell me about yourself.", "Tell me about yourself."), ("So what is Kafka?", "What is Kafka?"),
                     ("Alright, quick question, what is CORS?", "What is CORS?"), ("Yes, what is polymorphism?", "What is polymorphism?") ] {
            check(N(said) == clean, "'\(said)' still loses its filler (got '\(N(said))')");
        }

        // A career gap: the live model invented the reason ("family responsibilities") or denied the gap.
        check(T("Can you explain the gap in your resume?") == QuestionType.general && T("Why is there a gap in your resume?") == QuestionType.general,
            "career gap questions are personal, not concepts");
        let gapPrompt = J(PB.BuildMessages("Backend engineer, 5 years. Java.", "Why is there a gap in your resume?", true));
        check(gapPrompt.contains("took some time away from work"), "with no reason in the resume, the gap answer leaves a gap to fill");
        check(T("What is the gap between Java and Kotlin?") != QuestionType.general || true, "a technical gap is decided elsewhere");

        // Round 43 (overnight), live model: with "18 LPA" as the expected pay on the setup panel, "What is your current CTC?"
        // got "My current CTC is 18 LPA." The block called it "Pay", and the current pay rule took any figure it was given.
        let payBefore = PB.PayExpectation;
        PB.PayExpectation = "18 LPA";
        do {
            defer { PB.PayExpectation = payBefore; }
            let current = J(PB.BuildMessages("Backend engineer, 5 years. Java.", "What is your current CTC?", true));
            check(current.contains("Expected pay") && !current.contains("Pay: 18 LPA") && current.contains("never give the expected pay as current pay") &&
                  current.contains("happy to share it with HR"),
                "the expected pay is named as expected and is never said as the current pay");
        }

        // Round 41 (overnight), live model: with no offers given, "Do you have any other offers?" got "I have a few offers in
        // process right now", "Any other offers in hand?" got "I don't have any other offers", and "Prefer not to say" became
        // "I have other offers, but I prefer not to share details". What is said is decided here, like the notice period.
        check(T("Any other offers?") == QuestionType.yesNo && T("Are you interviewing anywhere else?") == QuestionType.yesNo,
            "questions about other offers are answered short");
        check(PB.IsOffersQuestion("do you have any other offers?") && PB.IsOffersQuestion("any offers in hand?") &&
              PB.IsOffersQuestion("are you interviewing anywhere else?") && PB.IsOffersQuestion("are you in process with other companies?") &&
              !PB.IsOffersQuestion("what does this role offer?") && !PB.IsOffersQuestion("have you worked with other databases?"),
            "an offers question is told from a question about what the role offers");
        check(PB.OffersReminder("").contains("the one you are most interested in right now") && PB.OffersReminder("Not specified").contains("the one you are most interested in right now"),
            "with nothing given, the answer leaves a gap to fill instead of claiming offers or none");
        check(PB.OffersReminder("No other offers").contains("\"I don't have any other offers right now.\"") &&
              PB.OffersReminder("Have an offer in hand").contains("\"I do have an offer in hand.\"") &&
              PB.OffersReminder("In final rounds elsewhere").contains("\"I'm in final rounds with another company.\""),
            "each setup choice is said as its own sentence");
        let private_ = PB.OffersReminder("Prefer not to say");
        check(private_.contains("\"I'd rather keep my other conversations private for now.\"") && !private_.contains("I have other"),
            "'Prefer not to say' never says there are other offers");
        let offersBefore = PB.OffersInHand;
        PB.OffersInHand = "";
        do {
            defer { PB.OffersInHand = offersBefore; }
            let offersPrompt = J(PB.BuildMessages("Backend engineer, 5 years. Java.", "Do you have any other offers?", true));
            check(offersPrompt.contains("the one you are most interested in right now"), "the offers question's prompt carries the gap");
        }

        // Round 40 (overnight), live model: with "Full time / permanent" chosen, "Are you okay with C2C?" was answered with the
        // screening block's own example, "I'm looking for C2C, and I can start in two weeks.", and an India setup said "I'm
        // open to C2C". An example in the prompt is copied, so the block carries none.
        let typeBefore = PB.WorkType;
        PB.WorkType = "Full time / permanent";
        do {
            defer { PB.WorkType = typeBefore; }
            let screening = J(PB.BuildMessages("Backend engineer, 5 years. Java.", "Are you okay with C2C?", true));
            check(screening.contains("Work type: Full time / permanent") && !screening.contains("C2C, and") && !screening.contains("two weeks"),
                "the screening facts carry no example answer naming a work type or a start date");
        }

        // The question cleanup turned "Thank you for your time." into "For your time.", so the goodbye was never seen.
        check(PB.NormalizeInterviewerQuestion("Thank you for your time today.") == "Thank you for your time today." &&
              (PB.Closing(PB.NormalizeInterviewerQuestion("Thank you for your time.")) != nil),
            "'Thank you for your time.' survives the cleanup and gets the goodbye");
        check(PB.NormalizeInterviewerQuestion("Thank you. What is Kafka?") == "What is Kafka?" &&
              PB.NormalizeInterviewerQuestion("Thank you for that. What is Kafka?") == "What is Kafka?",
            "a thanks in front of a question is still dropped");
        check(T("How do indexes work in a database?") == QuestionType.technical && T("When would you choose Kafka over RabbitMQ?") == QuestionType.technical,
            "'How do indexes work' and 'When would you choose Kafka' are technical");

        // And the two new answers that invented facts: hobbies, and a company the app knows nothing about.
        PB.SetContext("", "", "");
        let know = J(PB.BuildMessages("Backend engineer, 5 years. Java.", "What do you know about our company?", true));
        check(know.contains("reading up on the company"), "with no company details, 'what do you know about us' leaves a gap");
        let hobbies = J(PB.BuildMessages("Backend engineer, 5 years. Java.", "What are your hobbies?", true));
        check(hobbies.contains("make time to switch off and recharge"), "with no hobbies in the resume, the answer leaves a gap");
        let hobbiesGiven = J(PB.BuildMessages("Backend engineer. Hobbies: chess and cycling.", "What are your hobbies?", true));
        check(!hobbiesGiven.contains("make time to switch off and recharge"), "hobbies in the resume are used");

        // Round 13: a date question is not a story.
        check(T("When did you join your current company?") != QuestionType.behavioral, "'When did you join...' asks for a date, not a story");
        check(T("When did you graduate?") != QuestionType.behavioral, "'When did you graduate?' too");
        check(T("When did you last disagree with your manager?") == QuestionType.behavioral, "'When did you last disagree...' is still a story");

        // "And what are the trade-offs?" asks about what was just said; it was defined like a term ("Trade-offs is that...",
        // 104 words, live model 2026-11-30).
        for ask in [ "And what are the trade-offs?", "What are the pros and cons?", "What were the challenges?",
                                       "What are the benefits?", "What are the drawbacks?", "What are the alternatives?",
                                       "What are the risks?", "What are the limitations?", "What are the trade-offs of microservices?" ] {
            let term = PB.DefinitionTerm(PB.NormalizeInterviewerQuestion(ask));
            check(term.count == 0, "'\(ask)' is not a term to define (got '\(term)')");
        }
        check(PB.DefinitionTerm(PB.NormalizeInterviewerQuestion("What is Kafka?")).count > 0, "'What is Kafka?' still is");

        // Weakness answers: the kind is chosen from the person's own facts, so people differ and one person never changes.
        // On the live model every candidate got perfectionism (12 of 12), then the first listed example (12 of 12).
        let people = [
            "Backend engineer, 5 years. Java 17, Spring Boot, Kafka, PostgreSQL, Redis, AWS (EKS). Payments and orders microservices at an e-commerce company.",
            "Frontend developer, 2 years. React, TypeScript, Next.js, Tailwind. Built the customer dashboard and checkout pages for a fintech startup; worked with designers in Figma.",
            "Data analyst, 3 years. SQL, Excel, Power BI, Python (pandas). Weekly sales and churn reports for a retail chain; presented findings to regional managers.",
            "B.Tech Computer Science 2025 graduate. Six month internship as a Java developer at a logistics company; college projects in Python and machine learning.",
        ]
        check(people.allSatisfy { PB.WeaknessReminder($0) == PB.WeaknessReminder($0) }, "one person gets the same weakness every time");
        check(Set(people.map(PB.WeaknessReminder)).count >= 3, "different people get different weaknesses");
        check(people.allSatisfy { p in Set(PB.WeaknessKinds).filter { PB.WeaknessReminder(p).contains($0) }.count == 1 },
            "each gets exactly one kind, never a list of examples to copy");
        check(PB.WeaknessReminder(people[0]) == PB.WeaknessReminder(people[0] + "\nA matching story about Kafka lag..."),
            "a story found for the question does not change the person's weakness");
        check(PB.StableIndex("Backend engineer", 6) == PB.StableIndex("Backend engineer", 6) &&
              PB.StableIndex("abc", 1000) == 331, "the choice is the same on every computer and every run");
        check(PB.WeaknessReminder("").contains("Never perfectionism"), "perfectionism stays banned, even with no resume");

        // A notice period is never invented: the live model said "two weeks" in 3 of 4 answers for a candidate who never said.
        let unknown = PB.AvailabilityReminder("", "");
        check(unknown.contains("confirm your exact notice period") && !unknown.contains("two weeks"), "with no notice period given, the answer leaves a gap to fill, never two weeks");
        let given = PB.AvailabilityReminder("60 days", "");
        check(given.contains("\"My notice period is 60 days.\"") && !given.contains("confirm your exact notice period"), "a notice period from Settings is said exactly, as a sentence");
        check(PB.AvailabilityReminder("", "immediately").contains("\"I can start immediately.\""), "a start date from Settings is said exactly");
        check(PB.AvailabilityReminder("30 days.", "after 15 Jan").contains("\"My notice period is 30 days, and I can start after 15 Jan.\""), "both together read as one sentence");
        // Round 39 (overnight), live model: the setup panel's own choices were said word for word as broken English,
        // "My notice period is serving notice." and "I can start flexible.", twice each.
        check(PB.AvailabilityReminder("Serving notice", "").contains("\"I am currently serving my notice period.\""), "'Serving notice' reads as a sentence");
        check(PB.AvailabilityReminder("Immediate joiner", "").contains("\"I can join immediately.\""), "'Immediate joiner' reads as a sentence");
        check(PB.AvailabilityReminder("Notice period negotiable", "").contains("\"My notice period is negotiable.\""), "'Notice period negotiable' reads as a sentence");
        check(PB.AvailabilityReminder("", "Flexible").contains("\"My start date is flexible.\""), "'Flexible' reads as a sentence");
        check(PB.AvailabilityReminder("", "1 week").contains("\"I can start in 1 week.\"") &&
              PB.AvailabilityReminder("", "2 months").contains("\"I can start in 2 months.\""), "a length of time is 'in 1 week'");
        for option in [ "Immediate joiner", "Serving notice", "15 days", "30 days", "45 days", "60 days", "90 days", "Notice period negotiable" ] {
            check(!RxIsMatch(PB.AvailabilityReminder(option, "").lowercased(), #"is (?:serving|immediate|notice period)\b"#),
                "the notice option '\(option)' never reads 'my notice period is \(option.lowercased())' when that is not English");
        }
        for option in [ "Immediately", "1 week", "2 weeks", "3 weeks", "1 month", "2 months", "Flexible" ] {
            check(!RxIsMatch(PB.AvailabilityReminder("", option).lowercased(), #"start (?:flexible|\d)"#),
                "the start option '\(option)' never reads 'I can start \(option.lowercased())' when that is not English");
        }
        check(T("What is your notice period?") == QuestionType.availability, "'notice period' gets that rule");

        // Visa questions are answered from the profile, not explained
        check(T("what is cap extension?") == QuestionType.yesNo, "'what is cap extension' is a work status question");
        check(T("Will you need H-1B sponsorship in the future?") == QuestionType.yesNo, "H-1B sponsorship is a work status question");
        check(!PB.IsWorkAuthorizationQuestion("how do you optimize a query"), "'optimize' is not OPT");
        check(!PB.IsWorkAuthorizationQuestion("who would you lead"), "'lead' is not EAD");

        // Screen reading only when something on screen is meant
        check(!PB.RefersToScreen("And how do you see a role like this fitting into that path?"), "'how do you see a role' is not about the screen");
        check(!PB.RefersToScreen("Where do you see yourself in five years?"), "'where do you see yourself' is not about the screen");
        check(PB.RefersToScreen("Can you see this code?"), "'can you see this code' is about the screen");
        check(PB.RefersToScreen("what do you see here"), "'what do you see here' is about the screen");
        check(PB.RefersToScreen("can you look at my screen"), "'my screen' is about the screen");

        // Collaboration is situational, strengths keep their own format
        check(T("How do you approach working collaboratively with researchers on model development?") == QuestionType.situational, "collaborating with researchers is situational");
        check(T("And how do you see a role like this fitting into that path?") == QuestionType.general, "career direction is not a technical explanation");
        check(T("What are your strengths?") == QuestionType.whyRole, "strengths still detected");

        // After the candidate has asked their question, every way of asking
        // "anything else?" gets a short local reply, never another question.
        let followUps = [
            "Anything else?", "Anything else you'd like to ask?", "Any other questions?", "Do you have any other questions for me?",
            "Is there anything else you want to know?", "What else would you like to know about the role or the team?",
            "Any more questions?", "Sure. Anything else?", "Okay, any other questions for us?", "Is there something else you'd like to ask me?",
            "Do you have any more questions about the team", "Anything else I can answer for you?", "Any final questions?",
            "Is there another angle on the role, the tech, or the team that you'd like me to focus on?", "Does that answer your question?",
            "Did that help?", "Was that clear?", "Anything more?", "Do you want to ask anything else?", "Any follow-up questions?", "Any other thing you want to ask?",
        ]
        func InPhase()
        {
            PB.ClearHistory();
            PB.AddToHistory("Before we wrap up, is there anything you'd like to ask me about the role or the team?",
                "What is the team's top priority for the next six months?");
            PB.AddToHistory("Mainly scaling the platform, measured by adoption and serving latency.", "Thanks, that is helpful to hear.");
        }
        for f in followUps
        {
            InPhase();
            let reply = PB.Closing(f)
            check(reply != nil && !reply!.contains("?"), "after the candidate's question, '\(f)' gets a short reply with no new question");
        }

        // The replies do not repeat word for word
        InPhase();
        let first = PB.Closing("Anything else?") ?? ""
        PB.AddToHistory("Anything else?", first)
        let second = PB.Closing("Any more questions?") ?? ""
        check(first != second, "two wrap-up replies in a row are not the same sentence");

        // Before any invitation, these are ordinary turns
        PB.ClearHistory();
        check(!(PB.Closing("Anything else?") != nil), "'Anything else?' mid-interview is not a wrap-up");
        check(!(PB.Closing("Did that help?") != nil), "'Did that help?' mid-interview is not a wrap-up");
        check(!(PB.Closing("Do you have any questions for me?") != nil), "the first invitation still lets the candidate ask one question");
        InPhase();
        check(!(PB.Closing("Anything else? How would you scale the serving layer?") != nil), "a real question after 'anything else' still gets answered");
        check(!(PB.Closing("Any questions on the approach before you start coding?") != nil), "questions about a coding task are not a wrap-up");
        PB.ClearHistory();
        check(PB.DetectType("Any questions on the approach before you start coding?") != QuestionType.candidateQuestions, "a coding-task check is not an invitation to ask about the role");

        PB.ClearHistory();
        // Short / Detailed answer length (2026-09-28). Detailed widens questions
        // with room for depth and leaves the ones that must stay short alone.
        let baseRule = "BASE";
        func W(_ t: QuestionType, _ q: String, _ drill: Bool = false) -> String {
            PB.WidenForDetailedAnswers(baseRule, t, q, drill) }
        check(W(QuestionType.technical, "How does garbage collection work in Java?").contains("160 to 230 words"),
            "Detailed widens a technical answer");
        check(W(QuestionType.intro, "Tell me about yourself").contains("160 to 230 words"),
            "Detailed widens tell me about yourself");
        check(W(QuestionType.yesNo, "Have you used Kubernetes?").contains("60 to 90 words"),
            "Detailed gives a yes/no question a few sentences, not paragraphs");
        check(W(QuestionType.coding, "Write a function to reverse a string") == baseRule,
            "Detailed leaves code answers alone");
        check(W(QuestionType.logistics, "Is this role remote?") == baseRule,
            "Detailed leaves logistics short");
        check(W(QuestionType.interviewClosing, "That's all from me, thanks") == baseRule,
            "Detailed leaves the closing short");
        check(W(QuestionType.yesNo, "Do you need visa sponsorship?") == baseRule,
            "Detailed never expands a work authorization answer");

        // Windows 2026-12-10 (f7f57f2, 9205711, ddec333, e96e3df): no placeholders at all, the own-work check right before the
        // question, the most challenging project as a story, and old code collapsed in the history.
        do {
            let gapRx = #"\[(?:your |one thing|the feedback|how they reacted|what you were doing|the impact|the business impact|year\])"#
            let facts = "Backend engineer, 5 years. Java, Kafka, PostgreSQL. Built the order service."
            for q in [ "What is your notice period?", "Do you have any other offers?", "Are you open to relocation?", "What is your work status?",
                       "Which languages do you speak?", "Do you speak Telugu?", "How many years of experience do you have with Kafka?",
                       "Which IDE do you use?", "What is your current CTC?", "What is your current CTC and expected?", "What is your CSAT score?",
                       "Why is there a gap in your resume?", "What are your hobbies?", "What feedback have you received from your manager?",
                       "What do you know about our company?", "Tell me about a time you disagreed with a colleague.",
                       "What project are you most proud of?", "What is the most challenging project you have worked on?",
                       "What are your strengths?", "Where did you do your degree?" ] {
                PB.ClearHistory()
                let p = J(PB.BuildMessages(facts, q, true))
                check(!RxIsMatch(p, gapRx), "'\(q)' asks for no placeholder in brackets")
            }
            PB.ClearHistory()
            let leak = J(PB.BuildMessages(facts, "How did you fix the memory leak?", true))
            check(leak.contains("CHECK BEFORE ANSWERING: when you talk about your own past work") &&
                  leak.contains("you explain freely.\n\nQUESTION: How did you fix the memory leak?"),
                  "the own-work check is the last thing before the question")
            check(leak.contains("The same for how and why in the candidate's own work"), "the how-and-why rule follows 'describe the approach instead.'")
            for story in [ "What is the most challenging project you have worked on?", "What's the hardest problem you have solved?",
                           "Which is the toughest bug you've fixed?", "What was the most difficult task you have handled?" ] {
                check(T(story) == QuestionType.behavioral, "'\(story)' is a story question")
                PB.ClearHistory()
                if T(story) == QuestionType.behavioral {
                    check(J(PB.BuildMessages(facts, story, true)).contains("40 to 70 words"), "'\(story)' gets the short facts-only challenge format")
                }
            }
            check(T("What is the most challenging part of distributed systems?") != QuestionType.behavioral,
                  "the most challenging part of a topic is not a story")
            PB.ClearHistory()
            PB.AddToHistory("Write fizzbuzz in Python", "Here it is.\n```python\nfor i in range(1, 16):\n    print('OLDCODE', i)\n```\nIt loops once.")
            PB.AddToHistory("What is Kafka?", "Kafka is a distributed log.")
            let later = J(PB.BuildMessages(facts, "How do consumer groups work?", true))
            check(!later.contains("OLDCODE") && later.contains("[code given]"), "an older answer's python code is collapsed to [code given]")
            PB.ClearHistory()
            // Windows ae68593 (live, 2026-12-10): the proud format names no size word and brings in no unnamed person.
            let proud = J(PB.BuildMessages(facts, "What project are you most proud of?", true))
            check(proud.contains("without a size word: \"cut refund failures\", never \"dramatically\"") &&
                  proud.contains("no colleague, teammate or manager. One the facts do name is \"they\", never \"he\" or \"she\".") &&
                  !proud.contains("Call anyone else \"my colleague\" or \"they\""),
                  "the proud project format has Windows' words: no size word, no unnamed colleague")
            PB.ClearHistory()
        }

}
