import Foundation

/// One thing that really happened, in the candidate's own words: a project, a conflict, a failure, a win.
struct Story: Codable, Equatable, Identifiable {
    var id: String
    var title: String
    var text: String
    var updatedUtc: Date

    static func new(title: String, text: String) -> Story {
        Story(id: UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased(),
              title: title.trimmedWS, text: text.trimmedWS, updatedUtc: Date())
    }
}

struct StoryHit { let story: Story; let score: Float }

/// The candidate's stories, kept on this Mac, and the search that picks the one or two that fit a question. Ported from
/// Windows StoryBank.cs (2026-11-29, owner: "hybrid RAG"): a dense meaning score (StoryEmbedder, per sentence and for the
/// whole story) and a sparse interview-theme score together, with the same weights and threshold, so both apps pick the
/// same story. Without a typed story, the resume's own pieces of work are searched the same way.
///
/// Everything runs in memory in well under a millisecond for a few dozen stories. Nothing here touches the network.
enum StoryBank {
    static let maxStories = 60
    static let maxStoryChars = 2_000
    /// The most story text one question can carry: the prompt's size is part of the answer's speed.
    static let maxPromptChars = 1_600
    static let minScore: Float = 0.32

    private static let gate = NSLock()
    nonisolated(unsafe) private static var stories: [Story] = []
    nonisolated(unsafe) private static var index = StoryIndex.build([], embedder: nil)
    nonisolated(unsafe) private static var resumeIndex = StoryIndex.build([], embedder: nil)
    nonisolated(unsafe) private static var resumeText = ""
    /// The file the stories live in (the app's data folder). nil: nothing is read or written (the regression).
    nonisolated(unsafe) static var fileURL: URL?
    // Whether the saved stories have been read yet. Until they have, what is in memory is not the candidate's stories, so
    // nothing may be saved (Windows overnight round 1: an early window wrote an empty list over the real file).
    nonisolated(unsafe) private(set) static var isLoaded = false

    static var all: [Story] { gate.lock(); defer { gate.unlock() }; return stories }

    /// Reads the saved stories and builds the index off the main thread, so the first question pays for nothing.
    static func load(completion: (@Sendable () -> Void)? = nil) {
        DispatchQueue.global(qos: .utility).async { loadNow(); completion?() }
    }

    /// The same read, on the caller's thread (tests).
    static func loadNow() {
        do {
            var loaded: [Story] = []
            if let url = fileURL, FileManager.default.fileExists(atPath: url.path) {
                do {
                    let data = try Data(contentsOf: url)
                    let file = try JSONDecoder.storyBank.decode(StoryFile.self, from: data)
                    loaded = Array(file.stories.filter { !$0.text.trimmedWS.isEmpty }.prefix(maxStories))
                } catch {
                    // Cannot be read: kept aside under another name rather than overwritten by the next save.
                    let stamp = DateFormatter()
                    stamp.locale = Locale(identifier: "en_US_POSIX")
                    stamp.dateFormat = "yyyyMMdd-HHmmss"
                    let aside = url.deletingLastPathComponent()
                        .appendingPathComponent("story-bank.unreadable-\(stamp.string(from: Date())).json")
                    try? FileManager.default.moveItem(at: url, to: aside)
                }
            }
            apply(loaded, save: false)
            gate.lock(); isLoaded = true; gate.unlock()
        }
    }

    /// Saves the stories, refused until the saved ones have been read.
    @discardableResult
    static func save(_ list: [Story]) -> Bool {
        gate.lock(); let ready = isLoaded; gate.unlock()
        guard ready else { return false }
        apply(list, save: true)
        return true
    }

    /// For tests: use these stories, and write to this file instead of the real one.
    static func useForTests(_ list: [Story], fileURL url: URL? = nil, loaded: Bool = true) {
        fileURL = url
        apply(list, save: false)
        gate.lock(); isLoaded = loaded; gate.unlock()
    }

    private static func apply(_ list: [Story], save: Bool) {
        let clean = Array(list.filter { !$0.text.trimmedWS.isEmpty }.map { s -> Story in
            var c = s
            c.title = cap(s.title, 120)
            c.text = cap(s.text, maxStoryChars)
            return c
        }.prefix(maxStories))
        let built = StoryIndex.build(clean, embedder: StoryEmbedder.default)
        gate.lock(); stories = clean; index = built; gate.unlock()
        if save, let url = fileURL, let data = try? JSONEncoder.storyBank.encode(StoryFile(version: 1, stories: clean)) {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        }
    }

    /// The stories that fit this question, best first; none when nothing fits well enough. The person's own stories come
    /// first; when none fits, the work described in their resume is searched the same way.
    static func search(_ question: String) -> [StoryHit] {
        gate.lock(); let own = index; let resume = resumeIndex; gate.unlock()
        let hits = own.search(question)
        return hits.isEmpty ? resume.search(question) : hits
    }

    /// The resume's pieces of work as stories (Windows 2026-11-29): most people never type a story.
    static func setResume(_ text: String) {
        gate.lock()
        if text == resumeText { gate.unlock(); return }
        gate.unlock()
        let built = StoryIndex.build(resumeStories(text), embedder: StoryEmbedder.default)
        gate.lock(); resumeText = text; resumeIndex = built; gate.unlock()
    }

    private static let bulletRx = #"^\s*(?:[•●▪◦\-\*–·]|\d{1,2}[.)])\s*"#

    /// The pieces of work a resume describes: its bullet points (a line wrapped by the PDF is joined back on), each under the
    /// heading above it. A resume with no bullets gives its longer sentences that say what was done.
    static func resumeStories(_ resume: String) -> [Story] {
        var items: [(heading: String, text: String)] = []
        var heading = ""
        var current: String?
        func flush() { if let c = current { items.append((heading, c.trimmedWS)); current = nil } }
        for raw in resume.replacingOccurrences(of: "\r", with: "").components(separatedBy: "\n") {
            let line = raw.trimmedWS
            if line.isEmpty { flush(); continue }
            if line.rxHas(bulletRx) && line.utf16Length > 2 {
                flush()
                current = line.rxReplace(bulletRx, "")
                continue
            }
            let words = line.split(separator: " ").count
            let looksLikeHeading = words <= 8 && !line.hasSuffix(".")
            if let c = current, !looksLikeHeading, !c.trimmingCharacters(in: .whitespaces).hasSuffix(".") {
                current = c + " " + line   // the PDF wrapped this bullet onto the next line
                continue
            }
            flush()
            if looksLikeHeading { heading = line.utf16Length > 70 ? line.utf16Prefix(70) : line } else { items.append((heading, line)) }
        }
        flush()
        let hadBullets = items.filter { wordCount($0.text) >= 8 }.count >= 3
        var out: [Story] = []
        for (h, t) in items {
            let n = wordCount(t)
            if n < 8 || n > 90 { continue }
            if !hadBullets && !t.rxHas(#"\b\w{3,}ed\b"#, .caseInsensitive) { continue }
            out.append(Story(id: "resume-\(out.count + 1)", title: h.trimmedWS.isEmpty ? "From the resume" : h, text: t,
                             updatedUtc: Date(timeIntervalSince1970: 0)))
            if out.count >= 40 { break }
        }
        return out
    }

    private static func wordCount(_ s: String) -> Int { s.split(separator: " ").count }

    private static func cap(_ s: String, _ max: Int) -> String {
        let t = s.trimmedWS
        return t.utf16Length <= max ? t : t.utf16Prefix(max).trimmingCharacters(in: .whitespaces)
    }

    private struct StoryFile: Codable { var version: Int; var stories: [Story] }

    /// Pieces of a typed or imported text, split at blank lines; a short line above text becomes its title (Windows import).
    static func splitImported(_ text: String) -> [Story] {
        var out: [Story] = []
        for block in text.replacingOccurrences(of: "\r", with: "").rxSplit(#"\n\s*\n"#) {
            var lines = block.components(separatedBy: "\n").map { $0.trimmedWS }.filter { !$0.isEmpty }
            guard !lines.isEmpty else { continue }
            var title = ""
            if lines.count > 1, lines[0].split(separator: " ").count <= 10, !lines[0].hasSuffix(".") { title = lines.removeFirst() }
            let body = lines.joined(separator: " ")
            if body.split(separator: " ").count >= 5 { out.append(Story.new(title: cap(title, 120), text: cap(body, maxStoryChars))) }
            if out.count >= maxStories { break }
        }
        return out
    }
}

private extension JSONEncoder {
    static var storyBank: JSONEncoder {
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.prettyPrinted, .sortedKeys]; return e
    }
}

private extension JSONDecoder {
    static var storyBank: JSONDecoder { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }
}

/// The searchable form of the stories. Built once per change; read-only afterwards, so it is safe to share.
final class StoryIndex {
    private struct Entry { let story: Story; let whole: [Float]?; let sentences: [[Float]]; let themes: [String: Int] }

    private let entries: [Entry]
    private let embedder: StoryEmbedder?
    private let words: [Set<String>]

    private init(_ entries: [Entry], words: [Set<String>], embedder: StoryEmbedder?) {
        self.entries = entries; self.words = words; self.embedder = embedder
    }

    var count: Int { entries.count }

    static func build(_ stories: [Story], embedder: StoryEmbedder?) -> StoryIndex {
        var entries: [Entry] = []
        var words: [Set<String>] = []
        for s in stories {
            let full = s.title.trimmedWS.isEmpty ? s.text : s.title + ". " + s.text
            let sentences = embedder.map { e in sentencesOf(full).map { e.embed($0) } } ?? []
            entries.append(Entry(story: s, whole: embedder?.embed(full), sentences: sentences, themes: themes(full)))
            words.append(contentWords(full))
        }
        return StoryIndex(entries, words: words, embedder: embedder)
    }

    func search(_ question: String) -> [StoryHit] {
        if entries.isEmpty || question.trimmedWS.isEmpty { return [] }
        let q = embedder?.embed(question)
        let qThemes = Self.themes(question)
        let qWords = Self.contentWords(question)
        // Weights and threshold tuned on Windows over 18 recorded question and story pairs (2026-11-29), all 18 right.
        var scored: [StoryHit] = []
        for (i, e) in entries.enumerated() {
            let theme = Self.themeCosine(qThemes, e.themes)
            let score: Float
            if let q, let whole = e.whole {
                let w = StoryEmbedder.cosine(q, whole)
                let best = e.sentences.isEmpty ? w : e.sentences.map { StoryEmbedder.cosine(q, $0) }.max()!
                score = 0.5 * best + 0.5 * w + 0.45 * theme
            } else {
                // No model file: themes and shared words, scaled to the same threshold.
                let shared = qWords.isEmpty ? 0 : Float(qWords.filter { words[i].contains($0) }.count) / Float(qWords.count)
                score = 0.6 * theme + 0.4 * shared
            }
            scored.append(StoryHit(story: e.story, score: score))
        }
        // Best first; ties broken by the story id so the same question always builds the same prompt.
        scored.sort { $0.score != $1.score ? $0.score > $1.score : $0.story.id < $1.story.id }
        var hits: [StoryHit] = []
        guard scored[0].score >= StoryBank.minScore else { return hits }
        hits.append(scored[0])
        // A second story only when it fits nearly as well: two half-fitting examples make a muddled answer.
        if scored.count > 1 && scored[1].score >= StoryBank.minScore + 0.15 && scored[1].score >= 0.9 * scored[0].score {
            hits.append(scored[1])
        }
        return hits
    }

    // ── Interview themes: the families of words a behavioural question and a story about it tend to use ───────────
    private static let themeWords: [(String, Set<String>)] = [
        ("conflict", set("conflict conflicts disagree disagreed disagreement disagreements argument argued argue pushback tension clash clashed difficult coworker colleague colleagues teammate teammates stakeholder stakeholders")),
        ("failure", set("failure failures fail failed mistake mistakes error errors incident incidents outage outages downtime broke broken bug bugs postmortem rollback regret wrong")),
        ("leadership", set("lead led leading leader leadership mentor mentored mentoring managed manage managing owned ownership drove")),
        ("learning", set("learn learned learnt learning quickly new technology picked ramp taught studied course")),
        ("pressure", set("deadline deadlines pressure tight urgent stress stressful overtime crunch")),
        ("success", set("proud achievement accomplishment accomplished impact success successful win result results")),
        ("change", set("migration migrate migrated migrating moved cloud aws azure gcp eks kubernetes modernize modernized rewrite rewrote upgrade upgraded")),
        ("performance", set("performance latency slow faster optimize optimized optimise optimised speed throughput lag scale scaled scaling bottleneck")),
        ("teamwork", set("team teams collaborate collaborated collaboration together cross-functional helped support supported")),
        ("customer", set("customer customers client clients user users complaint complaints escalation escalated")),
        ("ambiguity", set("ambiguous ambiguity unclear uncertain uncertainty vague requirements changing")),
        ("initiative", set("initiative proactive volunteered beyond improved improve improvement automated automate")),
        ("feedback", set("feedback criticism criticised criticized review reviews constructive")),
        ("communication", set("explain explained communicate communicated communication presentation presented non-technical")),
        ("priorities", set("prioritize prioritise prioritized priorities priority tradeoff trade-off tradeoffs juggle juggled")),
        ("debugging", set("debug debugged debugging root cause investigate investigated troubleshoot troubleshooting diagnose diagnosed fixed fix leak leaks crash crashed crashes heap dump dumps profiled profiling traced")),
    ]

    private static func set(_ words: String) -> Set<String> { Set(words.split(separator: " ").map(String.init)) }

    private static func wordsOf(_ text: String) -> [String] {
        text.lowercased().rxMatches(#"[a-z0-9][a-z0-9+#.\-]*"#).map { m in
            var w = Substring(m.value)
            while let l = w.last, l == "." || l == "-" { w = w.dropLast() }
            return String(w)
        }
    }

    static func themes(_ text: String) -> [String: Int] {
        var found: [String: Int] = [:]
        for w in wordsOf(text) {
            for (theme, words) in themeWords where words.contains(w) { found[theme, default: 0] += 1 }
        }
        return found
    }

    private static func themeCosine(_ a: [String: Int], _ b: [String: Int]) -> Float {
        if a.isEmpty || b.isEmpty { return 0 }
        var dot = 0.0, na = 0.0, nb = 0.0
        for (k, v) in a { na += Double(v * v); if let w = b[k] { dot += Double(v * w) } }
        for v in b.values { nb += Double(v * v) }
        return Float(dot / (na.squareRoot() * nb.squareRoot()))
    }

    // Words that say nothing about which story fits: question scaffolding and everyday glue.
    private static let stopWords = set(
        "the a an and or but of to in on for with that this these those it its is are was were be been being am " +
        "i me my we us our you your they them their he she his her from at by as so if then than there here out up " +
        "about tell describe give example examples can could would should will do does did done have has had how what " +
        "why when where which who whom time times one two any some more most much very just also like get got make made " +
        "please explain walk through share talk experience worked work working into over again ever")

    static func contentWords(_ text: String) -> Set<String> {
        var out = Set<String>()
        for w in wordsOf(text) {
            if w.count < 3 && !w.contains(where: { $0.isNumber }) && w != "go" && w != "c#" { continue }
            if stopWords.contains(w) { continue }
            out.insert(stem(w))
        }
        return out
    }

    private static func stem(_ w: String) -> String {
        if w.count > 5 && w.hasSuffix("ing") { return String(w.dropLast(3)) }
        if w.count > 4 && w.hasSuffix("ed") { return String(w.dropLast(2)) }
        if w.count > 4 && w.hasSuffix("es") { return String(w.dropLast(2)) }
        if w.count > 3 && w.hasSuffix("s") && !w.hasSuffix("ss") { return String(w.dropLast()) }
        return w
    }

    static func sentencesOf(_ text: String) -> [String] {
        text.rxSplit(#"(?<=[.!?])\s+|\n+"#).map { $0.trimmedWS }.filter { !$0.isEmpty }
    }
}
