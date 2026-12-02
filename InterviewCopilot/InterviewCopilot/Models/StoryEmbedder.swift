import Foundation

/// Turns a piece of text into 256 numbers that describe what it is about, so a question and a story can be compared by
/// meaning rather than by shared words. Ported from Windows StoryEmbedder.cs (2026-11-29). The model is
/// minishlab/potion-base-8M (MIT, see Resources/MODEL-README-potion-base-8M.md), a "static" model: every word piece has a
/// fixed vector and a text is their average. No neural network runs, so it takes microseconds, works offline, and the
/// story text never leaves the Mac for this.
///
/// The tokenizer reproduces the model's own (BERT uncased WordPiece) exactly; the regression checks the word piece ids and
/// the vectors against Windows' golden values (tools/regression/storybank-golden.json). The file is the model shrunk to
/// 8-bit numbers with one scale per row: 7.7 MB instead of 30. The same file as Windows, byte for byte.
final class StoryEmbedder {
    static let dims = 256

    private let vocab: [String: Int]
    private let scales: [Float]
    private let weights: [Int8]
    private let unk: Int

    private init(vocab: [String: Int], scales: [Float], weights: [Int8]) {
        self.vocab = vocab; self.scales = scales; self.weights = weights
        unk = vocab["[UNK]"] ?? -1
    }

    /// Where the model files are when they are not in the app bundle (the regression points this at the source folder).
    nonisolated(unsafe) static var folderOverride: URL?

    nonisolated(unsafe) private static var loaded = false
    nonisolated(unsafe) private static var shared: StoryEmbedder?
    private static let lock = NSLock()

    /// The model shipped with the app, or nil if its files are missing (the search then uses words alone).
    static var `default`: StoryEmbedder? {
        lock.lock(); defer { lock.unlock() }
        if loaded { return shared }
        loaded = true
        if let folder = folderOverride {
            shared = try? load(vocab: folder.appendingPathComponent("story-vocab.txt"), model: folder.appendingPathComponent("story-model.bin"))
        } else if let v = Bundle.main.url(forResource: "story-vocab", withExtension: "txt"),
                  let m = Bundle.main.url(forResource: "story-model", withExtension: "bin") {
            shared = try? load(vocab: v, model: m)
        }
        return shared
    }

    enum LoadError: Error { case notAModel, unknownVersion, mismatch, cutShort }

    static func load(vocab vocabURL: URL, model modelURL: URL) throws -> StoryEmbedder {
        let text = try String(contentsOf: vocabURL, encoding: .utf8)
        var vocab: [String: Int] = [:]
        vocab.reserveCapacity(32_000)
        var lines = text.components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        for (i, raw) in lines.enumerated() {
            let line = raw.hasSuffix("\r") ? String(raw.dropLast()) : raw
            vocab[line] = i
        }
        let data = try Data(contentsOf: modelURL)
        guard data.count >= 16, String(data: data.prefix(4), encoding: .ascii) == "RXSB" else { throw LoadError.notAModel }
        func u32(_ at: Int) -> UInt32 { data.subdata(in: at..<at + 4).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }.littleEndian }
        guard u32(4) == 1 else { throw LoadError.unknownVersion }
        let rows = Int(u32(8)), dims = Int(u32(12))
        guard dims == Self.dims, rows == lines.count else { throw LoadError.mismatch }
        let scaleStart = 16, weightStart = 16 + rows * 4
        guard data.count >= weightStart + rows * dims else { throw LoadError.cutShort }
        var scales = [Float](repeating: 0, count: rows)
        data.withUnsafeBytes { raw in
            for r in 0..<rows {
                scales[r] = Float(bitPattern: raw.loadUnaligned(fromByteOffset: scaleStart + r * 4, as: UInt32.self).littleEndian)
            }
        }
        let weights = data.subdata(in: weightStart..<weightStart + rows * dims).withUnsafeBytes { Array($0.bindMemory(to: Int8.self)) }
        return StoryEmbedder(vocab: vocab, scales: scales, weights: weights)
    }

    /// The average of the text's word piece vectors, scaled to length 1. All zeros for text with no known pieces.
    func embed(_ text: String) -> [Float] {
        var v = [Float](repeating: 0, count: Self.dims)
        let ids = tokenIds(text)
        if ids.isEmpty { return v }
        weights.withUnsafeBufferPointer { w in
            for t in ids {
                let s = scales[t]
                let o = t * Self.dims
                for d in 0..<Self.dims { v[d] += Float(w[o + d]) * s }
            }
        }
        var norm: Double = 0
        for d in 0..<Self.dims { norm += Double(v[d]) * Double(v[d]) }
        norm = norm.squareRoot()
        if norm > 0 { for d in 0..<Self.dims { v[d] = Float(Double(v[d]) / norm) } }
        return v
    }

    static func cosine(_ a: [Float], _ b: [Float]) -> Float {
        var s: Double = 0
        for d in 0..<min(a.count, b.count) { s += Double(a[d]) * Double(b[d]) }
        return Float(s)
    }

    /// Word piece ids, no special tokens, unknown pieces dropped: what model2vec averages.
    func tokenIds(_ text: String) -> [Int] {
        var ids: [Int] = []
        for word in Self.preTokenize(Self.normalize(text)) { wordPiece(word, &ids) }
        return ids
    }

    // ── BertNormalizer: clean_text, handle_chinese_chars, strip accents (follows lowercase), lowercase ──────────────
    static func normalize(_ text: String) -> String {
        var out = String.UnicodeScalarView()
        for c in text.unicodeScalars {
            if c.value == 0 || c.value == 0xFFFD || isControl(c) { continue }
            if isWhitespace(c) { out.append(" "); continue }
            if isChinese(c) { out.append(" "); out.append(c); out.append(" "); continue }
            out.append(c)
        }
        let decomposed = String(out).decomposedStringWithCanonicalMapping
        var stripped = String.UnicodeScalarView()
        for c in decomposed.unicodeScalars where c.properties.generalCategory != .nonspacingMark { stripped.append(c) }
        return String(stripped).lowercased()
    }

    // ── BertPreTokenizer: split on whitespace, and every punctuation character is a word of its own ────────────────
    static func preTokenize(_ text: String) -> [String] {
        var words: [String] = []
        var cur = String.UnicodeScalarView()
        func flush() { if !cur.isEmpty { words.append(String(cur)); cur = String.UnicodeScalarView() } }
        for c in text.unicodeScalars {
            if c.properties.isWhitespace { flush(); continue }
            if isPunctuation(c) { flush(); words.append(String(c)); continue }
            cur.append(c)
        }
        flush()
        return words
    }

    // ── WordPiece: greedy longest match, "##" for pieces inside a word, a word with no match is one [UNK] ─────────────
    private func wordPiece(_ word: String, _ ids: inout [Int]) {
        let chars = Array(word.unicodeScalars)
        if chars.count > 100 { return }   // [UNK], which is dropped
        var pieces: [Int] = []
        var start = 0
        while start < chars.count {
            var end = chars.count
            var found = -1
            while start < end {
                var sub = String(String.UnicodeScalarView(chars[start..<end]))
                if start > 0 { sub = "##" + sub }
                if let pid = vocab[sub] { found = pid; break }
                end -= 1
            }
            if found < 0 { return }   // the whole word is [UNK], which is dropped
            pieces.append(found)
            start = end
        }
        for p in pieces where p != unk { ids.append(p) }
    }

    private static func isWhitespace(_ c: Unicode.Scalar) -> Bool {
        c == " " || c == "\t" || c == "\n" || c == "\r" || c.properties.generalCategory == .spaceSeparator
    }

    private static func isControl(_ c: Unicode.Scalar) -> Bool {
        if c == "\t" || c == "\n" || c == "\r" { return false }
        let cat = c.properties.generalCategory
        return cat == .control || cat == .format
    }

    private static func isPunctuation(_ c: Unicode.Scalar) -> Bool {
        let v = c.value
        if (33...47).contains(v) || (58...64).contains(v) || (91...96).contains(v) || (123...126).contains(v) { return true }
        switch c.properties.generalCategory {
        case .connectorPunctuation, .dashPunctuation, .openPunctuation, .closePunctuation,
             .initialPunctuation, .finalPunctuation, .otherPunctuation: return true
        default: return false
        }
    }

    private static func isChinese(_ c: Unicode.Scalar) -> Bool {
        let v = c.value
        return (0x4E00...0x9FFF).contains(v) || (0x3400...0x4DBF).contains(v) || (0xF900...0xFAFF).contains(v)
    }
}
