import Foundation

func dlog(_ text: String, tag: String) {}   // the app's logger, not needed here

// Writes the Mac app's exact answer requests (PromptBuilder.buildMessages) for a fixed set of questions and the
// sample resume the Windows live tests use, as JSON, so a session that holds the model key can send them to the
// live model unchanged. No account, no network, no real data: run from tools/live-prompts.sh.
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
let questions = [
    // placeholders gone (f7f57f2, 9205711)
    "What is your notice period?", "Do you have any other offers?", "Are you open to relocation?", "What is your work status?",
    "Which languages do you speak?", "Do you speak Telugu?", "How many years of experience do you have with Kafka?",
    "Which IDE do you use?", "What is your current CTC and expected?", "Why is there a gap in your resume?",
    "What are your hobbies?", "What feedback have you received from your manager?", "What do you know about our company?",
    "Where did you do your degree?",
    // own work stays in the facts (ddec333, 9205711)
    "How did you fix the memory leak?", "Have you mentored anyone?", "Tell me about a time you disagreed with a colleague.",
    "What is the most challenging project you have worked on?", "What project are you most proud of?",
    // knowledge answers unchanged
    "How do Kafka consumer groups work?",
]
StoryBank.useForTests([], fileURL: nil)
StoryBank.setResume(sampleResume)
// As the app does (MainViewModel): the prompt gets ResumeParser.extractFacts of the resume, never the raw text.
let facts = ResumeParser.extractFacts(sampleResume)
var out: [[String: Any]] = []
for q in questions {
    PromptBuilder.shared.clearHistory()
    out.append(["question": q, "type": "\(PromptBuilder.shared.detectType(q))",
                "messages": PromptBuilder.shared.buildMessages(resumeFacts: facts, currentQuestion: q)])
}
let data = try! JSONSerialization.data(withJSONObject: ["model": "gpt-oss-120b", "resume": sampleResume, "requests": out],
                                       options: [.prettyPrinted, .sortedKeys])
FileManager.default.createFile(atPath: CommandLine.arguments[1], contents: data)
print("wrote \(out.count) requests to \(CommandLine.arguments[1])")
