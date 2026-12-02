import Foundation

/// Small regex helpers so the question rules read like the Windows PromptBuilder they are ported from
/// (Regex.IsMatch, Regex.Match, Regex.Replace, Regex.Matches(...).Count). Compiled patterns are kept, because the
/// same few hundred patterns run for every heard update and every prompt (Windows guards the prompt build at 20 ms).
enum TextRx {
    private static var cache: [String: NSRegularExpression] = [:]
    private static let lock = NSLock()

    static func re(_ pattern: String, _ options: NSRegularExpression.Options = []) -> NSRegularExpression {
        let key = "\(options.rawValue)|" + pattern
        lock.lock(); defer { lock.unlock() }
        if let r = cache[key] { return r }
        let r = (try? NSRegularExpression(pattern: pattern, options: options))
            ?? (try! NSRegularExpression(pattern: "(?!)"))
        cache[key] = r
        return r
    }
}

/// One regex match, with its groups read back as strings (nil when a group took no part).
struct RxMatch {
    let result: NSTextCheckingResult
    let source: NSString
    var range: NSRange { result.range }
    var value: String { source.substring(with: result.range) }
    var start: Int { result.range.location }
    var end: Int { result.range.location + result.range.length }
    func group(_ i: Int) -> String? {
        guard i < result.numberOfRanges else { return nil }
        let r = result.range(at: i)
        return r.location == NSNotFound ? nil : source.substring(with: r)
    }
    func group(_ name: String) -> String? {
        let r = result.range(withName: name)
        return r.location == NSNotFound ? nil : source.substring(with: r)
    }
    /// The group's text, or "" when it took no part (C# Groups[i].Value).
    func g(_ i: Int) -> String { group(i) ?? "" }
    func g(_ name: String) -> String { group(name) ?? "" }
}

extension String {
    var utf16Length: Int { (self as NSString).length }

    func rxHas(_ pattern: String, _ options: NSRegularExpression.Options = []) -> Bool {
        let ns = self as NSString
        return TextRx.re(pattern, options).firstMatch(in: self, range: NSRange(location: 0, length: ns.length)) != nil
    }

    /// Searches from a UTF-16 offset (C# Regex.IsMatch(text, startat)).
    func rxHas(_ pattern: String, from: Int, _ options: NSRegularExpression.Options = []) -> Bool {
        let ns = self as NSString
        guard from <= ns.length else { return false }
        return TextRx.re(pattern, options).firstMatch(in: self, range: NSRange(location: from, length: ns.length - from)) != nil
    }

    func rxMatch(_ pattern: String, _ options: NSRegularExpression.Options = []) -> RxMatch? {
        let ns = self as NSString
        guard let m = TextRx.re(pattern, options).firstMatch(in: self, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return RxMatch(result: m, source: ns)
    }

    func rxMatches(_ pattern: String, _ options: NSRegularExpression.Options = []) -> [RxMatch] {
        let ns = self as NSString
        return TextRx.re(pattern, options).matches(in: self, range: NSRange(location: 0, length: ns.length))
            .map { RxMatch(result: $0, source: ns) }
    }

    func rxCount(_ pattern: String, _ options: NSRegularExpression.Options = []) -> Int {
        let ns = self as NSString
        return TextRx.re(pattern, options).numberOfMatches(in: self, range: NSRange(location: 0, length: ns.length))
    }

    func rxReplace(_ pattern: String, _ template: String, _ options: NSRegularExpression.Options = []) -> String {
        let ns = self as NSString
        return TextRx.re(pattern, options).stringByReplacingMatches(in: self, range: NSRange(location: 0, length: ns.length), withTemplate: template)
    }

    func rxSplit(_ pattern: String, _ options: NSRegularExpression.Options = []) -> [String] {
        let ns = self as NSString
        var parts: [String] = []
        var last = 0
        for m in TextRx.re(pattern, options).matches(in: self, range: NSRange(location: 0, length: ns.length)) {
            parts.append(ns.substring(with: NSRange(location: last, length: m.range.location - last)))
            last = m.range.location + m.range.length
        }
        parts.append(ns.substring(from: last))
        return parts
    }

    /// Words as Windows counts them: runs of letters, digits and apostrophes.
    var rxWordCount: Int { rxCount(#"[\p{L}\p{N}']+"#) }

    func utf16Prefix(_ n: Int) -> String {
        let ns = self as NSString
        return n >= ns.length ? self : ns.substring(to: max(0, n))
    }

    func utf16Suffix(from n: Int) -> String {
        let ns = self as NSString
        return n >= ns.length ? "" : ns.substring(from: max(0, n))
    }

    /// First character upper-cased, the rest as written (C# char.ToUpperInvariant(s[0]) + s[1..]).
    var capitalizedFirst: String {
        guard let f = first else { return self }
        return String(f).uppercased() + dropFirst()
    }

    var trimmedWS: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
