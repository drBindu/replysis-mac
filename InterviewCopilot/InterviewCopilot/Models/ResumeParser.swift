import Foundation
import PDFKit

struct ResumeParser {
    static let noResumeMarker = "[NO RESUME]"

    // MARK: - File reading (PDF / DOCX / TXT → plain text)

    /// Extracts readable text from a resume file based on its type.
    /// .docx is a ZIP (text lives in word/document.xml), PDF needs PDFKit — reading
    /// either as a raw String gives binary garbage, which is the bug this fixes.
    static func readResumeFile(_ url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "pdf":  return readPDF(url)
        case "docx": return readDOCX(url)
        default:
            if let s = try? String(contentsOf: url, encoding: .utf8) { return s }
            if let s = try? String(contentsOf: url, encoding: .isoLatin1) { return s }
            return ""
        }
    }

    private static func readPDF(_ url: URL) -> String {
        guard let doc = PDFDocument(url: url) else { return "" }
        return (doc.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func readDOCX(_ url: URL) -> String {
        // Stream word/document.xml out of the .docx ZIP via `unzip -p`, then strip XML.
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        proc.arguments = ["-p", url.path, "word/document.xml"]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = Pipe()
        do { try proc.run() } catch { return "" }
        // Bounded on both axes, because this is a file the user chose and neither the app
        // nor the user knows what is really inside a .docx. readDataToEndOfFile() with an
        // unbounded waitUntilExit() will happily grow until the process is killed for
        // memory — a nested-zip document does that on purpose, and an ordinary corrupt one
        // can do it by accident. A resume that will not fit in 8 MB of XML is not a resume.
        let cap = 8 * 1024 * 1024
        let handle = pipe.fileHandleForReading
        var data = Data()
        let deadline = Date().addingTimeInterval(10)
        while data.count < cap, Date() < deadline {
            let chunk = handle.availableData
            if chunk.isEmpty { break }          // EOF
            data.append(chunk)
        }
        if proc.isRunning { proc.terminate() }  // hit a limit, or unzip wedged
        proc.waitUntilExit()
        guard let xml = String(data: data, encoding: .utf8) else { return "" }
        return stripWordXML(xml)
    }

    private static func stripWordXML(_ xml: String) -> String {
        var s = xml
        // Preserve structure: paragraph ends, line breaks, tabs → real whitespace
        s = s.replacingOccurrences(of: "</w:p>", with: "\n")
        s = s.replacingOccurrences(of: "<w:br/>", with: "\n")
        s = s.replacingOccurrences(of: "<w:br />", with: "\n")
        s = s.replacingOccurrences(of: "<w:tab/>", with: "  ")
        // Drop all remaining tags, keeping the text between them
        s = s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        // Decode XML entities. ORDER MATTERS: &amp; must be decoded LAST, otherwise text
        // like "&amp;lt;" wrongly collapses to "<" instead of the literal "&lt;". A
        // Dictionary's iteration order is random (this was nondeterministic) — use an
        // ordered list with &amp; at the end.
        let entities: [(String, String)] = [
            ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&apos;", "'"), ("&amp;", "&")
        ]
        for (e, c) in entities { s = s.replacingOccurrences(of: e, with: c) }
        // Collapse runaway blank lines
        while s.contains("\n\n\n") { s = s.replacingOccurrences(of: "\n\n\n", with: "\n\n") }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Facts for the prompt (Windows ResumeParser.ExtractFacts, ported 2026-12-10)
    //
    // The Mac sent the raw resume since the Swift rewrite. Windows' live test of the Mac's prompts (CHANNEL 2026-12-10 16:47)
    // found this the one prompt difference: on "What project are you most proud of?" the Mac answers added "millions of
    // shoppers", "stopped" for "cut" and "dramatically" in 5 of 8 runs, Windows' in 2 of 8. Windows labels the resume as the
    // candidate's own wording, adds a computed summary (name, total experience or a plain "could not be read", the date lines,
    // the skills), and takes out email addresses, links and phone numbers, which no answer needs and which should not leave
    // the Mac. Same text, line for line, as Windows.
    private static let maxResumeEvidenceChars = 9_000
    private static let factsLock = NSLock()
    nonisolated(unsafe) private static var cachedResumeText: String?
    nonisolated(unsafe) private static var cachedFacts: String?

    private static func rx(_ p: String, _ o: NSRegularExpression.Options = []) -> NSRegularExpression {
        try! NSRegularExpression(pattern: p, options: o)
    }
    private static let emailPattern = rx(#"\b[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}\b"#, .caseInsensitive)
    private static let urlPattern = rx(#"\b(?:https?://|www\.|linkedin\.com/|github\.com/)\S+"#, .caseInsensitive)
    private static let phonePattern = rx(#"(?<!\d)(?:\+?\d[\s().-]*){10,15}(?!\d)"#)
    private static let repeatedWhitespace = rx(#"[ \t]+"#)
    private static let hasYear = rx(#"(19|20)\d{2}"#)
    private static let startsWithDigit = rx(#"^\d"#)
    private static let emailOrUrlChar = rx(#"[@|/\\]"#)
    private static let monthNames =
        "Jan(?:uary)?|Feb(?:ruary)?|Mar(?:ch)?|Apr(?:il)?|May|Jun(?:e)?|Jul(?:y)?|" +
        "Aug(?:ust)?|Sep(?:t)?(?:ember)?|Oct(?:ober)?|Nov(?:ember)?|Dec(?:ember)?"
    private static let datePattern = rx("(\(monthNames))\\s*(\\d{4})\\s*[-–—]\\s*(Present|Till\\s*Date|(?:\(monthNames))\\s*\\d{4})", .caseInsensitive)
    private static let monthMap: [String: Int] = [
        "jan": 1, "january": 1, "feb": 2, "february": 2, "mar": 3, "march": 3, "apr": 4, "april": 4, "may": 5,
        "jun": 6, "june": 6, "jul": 7, "july": 7, "aug": 8, "august": 8, "sep": 9, "sept": 9, "september": 9,
        "oct": 10, "october": 10, "nov": 11, "november": 11, "dec": 12, "december": 12,
    ]
    private static let notAnEmployer = ["responsibilit", "environment", "duties", "description", "project",
                                        "client", "technolog", "skills", "achievement", "summary", "role:"]

    private static func replace(_ re: NSRegularExpression, _ s: String, _ with: String) -> String {
        re.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: with)
    }
    private static func has(_ re: NSRegularExpression, _ s: String) -> Bool {
        re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
    }
    private static func trimmed(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }

    static func extractFacts(_ text: String) -> String {
        let resume = text
        if trimmed(resume).isEmpty || resume.count < 50 { return noResumeMarker }
        factsLock.lock(); defer { factsLock.unlock() }
        if cachedResumeText == resume, let c = cachedFacts { return c }

        var out = "RESUME EVIDENCE (candidate's own wording; do not add facts):\n"
        out += buildResumeEvidence(resume) + "\n\n"
        out += "COMPUTED SUMMARY (use only when consistent with the evidence above):\n"
        let lines = resume.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")

        // 1. Name: the first short line that is not a label or a header.
        let nameSkip = ["resume", "curriculum vitae", "cv", "profile", "summary", "objective", "contact", "address", "phone", "email", "linkedin"]
        for line in lines {
            let t = trimmed(line), tl = t.lowercased()
            if t.count > 2 && t.count < 50 && !t.contains(":") && !t.hasPrefix("•")
                && !nameSkip.contains(where: { tl.contains($0) }) && !has(startsWithDigit, t) && !has(emailOrUrlChar, t) {
                out += "Name: \(t)\n"; break
            }
        }

        // 2. Jobs and durations; a total only when the dates were understood.
        let jobs = extractJobs(lines)
        if !jobs.isEmpty {
            let total = totalMonths(jobs)
            out += "Total Experience: \(total / 12) years \(total % 12) months\n"
            out += "Work History:\n"
            for j in jobs { out += "  - \(j.label) | \(j.dateRange) (\(j.months) months)\n" }
        } else {
            out += "Total Experience: could not be read from this resume.\n"
            out += "Do not state a number of years. Describe the roles below instead,\n"
            out += "and if asked directly for a total, give the range of years covered.\n"
            out += "Lines mentioning dates:\n"
            for line in lines {
                let t = trimmed(line)
                if t.count > 4 && t.count < 200 && has(hasYear, t) { out += "  \(t)\n" }
            }
        }

        // 3. Skills
        out += "Skills:\n"
        var inSkills = false
        for line in lines {
            let t = trimmed(line), lower = t.lowercased()
            if lower.contains("skill") || lower.contains("expertise") || lower.contains("key skill") { inSkills = true }
            else if inSkills && (lower.contains("experience") || lower.contains("education") || lower.contains("employment")) { inSkills = false }
            if inSkills && t.count > 5 && !lower.contains("skill") && !lower.contains("expertise") {
                var u = Substring(t)
                while let f = u.first, "•- \t".contains(f) { u = u.dropFirst() }
                out += "  - \(u)\n"
            }
        }
        cachedResumeText = resume
        cachedFacts = out
        return out
    }

    static func buildResumeEvidence(_ resume: String) -> String {
        var output = ""
        var seen = Set<String>()
        let raw = resume.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        for rawLine in raw.components(separatedBy: "\n") {
            var line = replace(repeatedWhitespace, trimmed(rawLine), " ")
            if line.isEmpty { continue }
            line = replace(emailPattern, line, " ")
            line = replace(urlPattern, line, " ")
            line = replace(phonePattern, line, " ")
            line = replace(repeatedWhitespace, line, " ").trimmingCharacters(in: CharacterSet(charactersIn: " |,;-"))
            if line.isEmpty || !seen.insert(line.lowercased()).inserted { continue }
            if output.count + line.count + 1 > maxResumeEvidenceChars {
                output += "[remaining resume text omitted for length]\n"
                break
            }
            output += line + "\n"
        }
        let t = output.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? "No readable resume evidence." : t
    }

    struct JobEntry { var label = ""; var dateRange = ""; var months = 0; var startIdx = 0; var endIdx = 0 }

    static func extractJobs(_ lines: [String]) -> [JobEntry] {
        var jobs: [JobEntry] = []
        var lastHeader = ""
        for i in lines.indices {
            let t = trimmed(lines[i])
            let m = datePattern.firstMatch(in: t, range: NSRange(t.startIndex..., in: t))
            if let m, var entry = parseMatch(m, in: t) {
                var label = t.replacingOccurrences(of: entry.dateRange, with: "")
                label = trimmed(label)
                while let l = label.last, "|- ".contains(l) { label.removeLast() }
                if label.count < 3 { label = lastHeader }
                let below = nextLineIfEmployer(lines, i)
                if !below.isEmpty { label = label.isEmpty ? below : label + " | " + below }
                entry.label = label
                jobs.append(entry)
            }
            if t.count > 3 && m == nil { lastHeader = t }
        }
        return jobs
    }

    private static func nextLineIfEmployer(_ lines: [String], _ at: Int) -> String {
        var j = at + 1
        while j < lines.count && j <= at + 2 {
            let next = trimmed(lines[j]); j += 1
            if next.isEmpty { continue }
            if next.count > 80 { return "" }
            if let f = next.first, "•-*●".contains(f) { return "" }
            let lower = next.lowercased()
            if notAnEmployer.contains(where: { lower.hasPrefix($0) }) { return "" }
            if has(datePattern, next) { return "" }
            var n = next
            while let l = n.last, ". ,".contains(l) { n.removeLast() }
            return n
        }
        return ""
    }

    private static func parseMatch(_ m: NSTextCheckingResult, in s: String) -> JobEntry? {
        guard let all = Range(m.range, in: s), let g1 = Range(m.range(at: 1), in: s),
              let g2 = Range(m.range(at: 2), in: s), let g3 = Range(m.range(at: 3), in: s),
              let startMonth = monthMap[s[g1].lowercased()], let startYear = Int(s[g2]) else { return nil }
        let endStr = trimmed(String(s[g3])), endLower = endStr.lowercased()
        let startIdx = startYear * 12 + (startMonth - 1)
        let endIdx: Int
        if endLower.contains("present") || endLower.replacingOccurrences(of: " ", with: "").contains("tilldate") {
            let c = Calendar.current.dateComponents([.year, .month], from: Date())
            endIdx = (c.year ?? 2026) * 12 + ((c.month ?? 1) - 1)
        } else {
            let parts = endStr.split(separator: " ")
            guard parts.count >= 2, let em = monthMap[parts[0].lowercased()], let ey = Int(parts[1]) else { return nil }
            endIdx = ey * 12 + (em - 1)
        }
        return JobEntry(dateRange: String(s[all]), months: max(0, endIdx - startIdx + 1), startIdx: startIdx, endIdx: endIdx)
    }

    private static func totalMonths(_ jobs: [JobEntry]) -> Int {
        let iv = jobs.map { ($0.startIdx, $0.endIdx) }.sorted { $0.0 < $1.0 }
        guard var cur = iv.first else { return 0 }
        var merged: [(Int, Int)] = []
        for x in iv.dropFirst() {
            if x.0 <= cur.1 { cur = (cur.0, max(cur.1, x.1)) } else { merged.append(cur); cur = x }
        }
        merged.append(cur)
        return merged.reduce(0) { $0 + $1.1 - $1.0 + 1 }
    }

    static func extractName(_ text: String) -> String {
        let lines = text.components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        for line in lines.prefix(5) {
            let words = line.split(separator: " ")
            if words.count >= 2 && words.count <= 5 {
                let allCapOrTitle = words.allSatisfy { w in
                    let s = String(w)
                    return s.first?.isUppercase == true &&
                           !s.contains("@") && !s.contains(".") && s.count > 1
                }
                if allCapOrTitle { return line }
            }
        }
        return lines.first ?? "Candidate"
    }
}
