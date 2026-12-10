# Windows answer changes, 2026-12-10

These four Windows commits are LOCAL on the Windows laptop (release gate: Windows main is not pushed until both
platforms sign off), so they are not on GitHub in replysis-windows yet. Everything Mac needs is here: the notes below
and the full PromptBuilder.cs / ScreenAnalyzer.cs diff in WINDOWS_CHANGES_2026_12_10.diff.

Commits: ddec333, 9205711, e96e3df, f7f57f2.

## Answers: no placeholders at all (2026-12-10, Windows)

Owner: "I don't want any placeholders." Every rule that asked the model for a bracketed gap now gives a plain, true,
general line instead (PromptBuilder.cs; mirror each in PromptBuilder.swift):
- Notice period unknown: "I'll confirm my exact notice period" + happy to agree a start date. Fresher/not working: can join on a date that suits the team.
- Other offers: "This role is the one I'm most interested in right now", nothing about other offers.
- Relocation unknown: open to talking about location, happy to discuss details. Work status unknown: can share work authorization details with HR.
- Current CTC unknown: happy to share it with HR (not working: share the last one with HR). Expected unknown: a fair raise in line with the role and market.
- Spoken languages: "I speak English" + languages the facts give. "Do you speak Telugu?" with nothing given: "Let me tell you honestly where I stand with Telugu." only.
- Years with one skill: "I've worked with Kafka" + the role, never a number of years. Which tool/IDE: "I'm comfortable with the usual tools for this and I work in whatever the team uses" (live named IntelliJ before).
- Reaction after a story: never describe it, one "I"/"We" line on what you did next. Impact not given: say what the earlier answer gives and stop.
- Company knowledge: "reading up on the company, would like to hear more about the team's work". Own metric: track it closely, happy to share the latest figure.
- Career gap: took some time away from work, no reason. Hobbies: "Outside work, I make time to switch off and recharge", no activity.
- Feedback: exactly "The feedback I get, I act on quickly. I ask for it after each piece of work and change how I work the next time." (3 of 3 invented praise otherwise).
- Degree/college/company/city/year: "my degree", "my college"... or left out; asked for that very detail: it is on my resume, happy to go through it.
- ScreenAnalyzer: [your example] replaced by "keep it general, never a placeholder in brackets".
- WidenForDetailedAnswers keeps any rule containing "Never write a placeholder in brackets." short; language check looks for "where I stand with ".
Tests: 20 new ResumeGroundingTests ("no placeholder asked for"), InterviewTurnTests point at the new wording; all pass.
Live (gpt-oss-120b, 14 questions + 3 reruns): no brackets in any answer, first words 0.15 to 0.48 s.

## Prompt history: old code was never collapsed (2026-12-10, Windows)

PromptBuilder.HistoryCodeBlock was written with real line breaks inside a verbatim string, and the file is CRLF, so the
pattern needed "\r\n?\r\n" after the fence. Cleaned answers have plain "\n", so an older answer's code was never
replaced by "[code given]" and every later prompt carried it (longer prompts, slower first words after a coding
question). Now `\r?\n`. ResumeGroundingTests: older code collapses, the latest answer's code is kept for "optimise it".
Found by the phone parity port (C:\rx 5e2e180, phone now identical to Windows on 70 turns). Mac: check the Swift
pattern collapses "```python\n...```" in an older turn.

## Answers: no placeholders, disagreement and challenging project stay in the facts (2026-12-10, Windows)

Follows the section below (ddec333). Owner, 2026-12-10: "I don't want any placeholders".

1. Number placeholders are gone from the answer rules: every "write [your number]" now says to say the sentence without a
   number (general rule: "say the sentence without a number rather than choosing one, and never write a placeholder in
   brackets"; "a team of [your number]" became "my team"; the MORE TO SAY section, behavioural, technical, achievement,
   follow-up and screen-free formats likewise). Still left, waiting on the owner: the personal-fact gaps (notice period,
   CTC, years with a skill, degree, college, city, other offers, relocation, work status, languages, hobbies, tool).
2. OwnWorkCheck text is stronger (copy it exactly from PromptBuilder.cs): every step, person, reason, cause, finding,
   difficulty and result must be in the facts; a view with no reason given is just "I thought my way was better"; no
   obstacle, risk, rollback, downtime or trade-off the facts do not give; tie to a project only if the facts do.
3. StoryRequest also matches "What is / What's / Which is the most challenging project / hardest problem / toughest bug
   you have worked on / solved / fixed / faced". These were Technical, whose format asks for "one example or trade-off",
   and every run invented one. Now Behavioral.
4. New Behavioral branch before the "proud" one, for challeng*/hardest/toughest/most difficult: one paragraph, 40 to 70
   words, one piece of work from the facts, what you did, what made it challenging only from the facts.
5. The Behavioral format ends with: when a facts line is the work asked about, tell it and stop, shorter than 90 words.
6. Tests: InterviewTurnTests (4 story phrasings + "the most challenging part of distributed systems" stays non-story),
   ResumeGroundingTests (no [your number] in the request, the challenging format). All CleanerTests pass.

Live (sample resume, real prompts, style-check.ps1 -ResumeMode with): disagreement 5 of 5 clean ("I thought separate
schemas would be safer", no invented cause or project); challenging project 4 of 4 told the real resume line with the
peak sales load as the challenge, no invented colleague, manager or downtime; no "[your number]" in any answer;
knowledge answers unchanged; first words 0.24 to 0.62 s.

Mac: port 1 to 5 into PromptBuilder.swift.

## Answers: never add how or why the resume does not give (2026-12-10, Windows)

Measured on the live answer model (gpt-oss-120b on Cerebras, the app's real prompts, a sample resume whose lines say
only WHAT was done). "How did you fix the memory leak?" got a collection that was never cleared, a bounded cache and an
eviction policy in every run; "Have you mentored anyone?" got alerts the candidate set up; "Tell me about a time you
disagreed" got a reason (contention) and a result. The existing rules name things (tools, numbers, employers) but said
nothing about how and why, which is what the model was filling in.

1. PromptBuilder.BuildMessages: the "describe the approach instead." rule now goes on: "The same for how and why in the
   candidate's own work: a fact says what was done, so never add how it was done, what caused it, what was found, what
   was changed, what anyone said or what it led to, unless the facts say it. When asked how, tell the steps the facts
   name in plain spoken words and the result they give, then stop: a short true answer beats a full invented one, and
   the candidate adds the rest themselves."
2. New PromptBuilder.OwnWorkCheck, placed right before "QUESTION: " (the model reads it last). Copy the text exactly from
   PromptBuilder.cs. Its last sentence ("General knowledge, such as how a tool works, you explain freely") keeps
   knowledge questions as full as before: "How do Kafka consumer groups work?" was unchanged.
3. BuildStoryBlock: the list of things not to supply when a story is silent now also names a fix, a code change, a
   reason, what anyone said and an outcome.
4. No new placeholder anywhere (owner: no placeholders).
5. tests/CleanerTests/ResumeGroundingTests.cs: 4 new cases. All CleanerTests pass.

Live result, 2 to 3 runs per question: memory leak fix stayed generic (heap dumps, load test, released the references)
instead of an invented cause; mentoring stayed to the resume line in every run; knowledge answers unchanged; first words
0.19 to 0.43 s, same as before. Still not perfect: "disagreed with a colleague" names a reason (contention) in about 2
of 3 runs, and "most challenging project" can still name difficulties. Better, not solved.

Mac: port 1 to 3 into PromptBuilder.swift (same strings). The phone app (C:\rx src/core/prompt.ts) has 1 and 2.
