import Foundation
import CoreGraphics
import Vision

/// Reads the words on a screen with the Vision framework that ships with macOS.
///
/// Why it exists: on a weak connection a screenshot takes seconds to upload, and the speech already uses much
/// of what the line has. The words on the screen are a few kilobytes, so they can go ahead of the question on
/// any line and the question is answered from a screen that was read before it was asked. Nothing is installed
/// and nothing is sent anywhere to do the reading; it happens on this Mac.
///
/// A fast line keeps sending the picture, which carries what text cannot (a diagram, colour, a chart). This is
/// for the lines where the picture is the thing that makes the answer late.
nonisolated enum ScreenOcr {
    /// Longest side read. A 5K display is 14 megapixels; reading it whole costs seconds and buys nothing, since
    /// body text is already well above what the reader needs at this size.
    private static let maxSide = 3200

    /// The words on a capture, laid out for reading, or nil when there are none worth sending or the reader
    /// failed. Takes a second or so on a busy screen: call it off the main thread.
    static func read(_ image: CGImage) -> String? {
        let source = scaledIfLarge(image)
        let width = Double(source.width), height = Double(source.height)
        guard width > 0, height > 0 else { return nil }

        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        // Code is not prose: "correcting" an identifier or a bracket is how a wrong answer is born.
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["en-US"]

        let handler = VNImageRequestHandler(cgImage: source, options: [:])
        do { try handler.perform([request]) } catch {
            dlog("SCREEN: reading the screen's words failed: \(error.localizedDescription)", tag: "SCREEN")
            return nil
        }
        guard let observations = request.results else { return nil }

        var words: [OcrWord] = []
        for observation in observations {
            guard let candidate = observation.topCandidates(1).first else { continue }
            let line = candidate.string
            // One box per word, so the layout can tell a gutter between panels from a space between words.
            var index = line.startIndex
            while index < line.endIndex {
                if line[index].isWhitespace { index = line.index(after: index); continue }
                var end = index
                while end < line.endIndex, !line[end].isWhitespace { end = line.index(after: end) }
                let range = index..<end
                if let box = try? candidate.boundingBox(for: range)?.boundingBox {
                    // Vision's boxes are 0 to 1 from the BOTTOM left; the layout reads pixels from the top left.
                    words.append(OcrWord(text: String(line[range]),
                                         x: box.minX * width, y: (1 - box.maxY) * height,
                                         w: box.width * width, h: box.height * height))
                }
                index = end
            }
        }

        let text = OcrLayout.fit(OcrLayout.toText(words))
        let letters = text.reduce(0) { $0 + ($1.isWhitespace ? 0 : 1) }
        return letters < OcrLayout.minUsefulChars ? nil : text
    }

    /// Loads the text reader before the first screen read needs it. The first read of a run pays for loading the
    /// recognizer (measured about 100 ms more than every read after it), and the first read of an interview is
    /// the one most often asked for. Runs once per launch, in the background, on a small picture of a few words.
    static func warmUp() {
        guard !warmed.swap(true) else { return }
        Task.detached(priority: .utility) {
            let started = Date()
            guard let image = warmUpImage() else { return }
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            request.recognitionLanguages = ["en-US"]
            try? VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
            dlog("SCREEN: text reader ready in \(Int(Date().timeIntervalSince(started) * 1000))ms", tag: "SCREEN")
        }
    }

    private static let warmed = OnceFlag()

    /// A few dark bars on white, the shape of a line of text: enough for the recognizer to load and run.
    static func warmUpImage() -> CGImage? {
        let w = 320, h = 48
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
        for i in 0..<12 { ctx.fill(CGRect(x: 12 + i * 24, y: 16, width: 14 + (i % 3) * 3, height: 16)) }
        return ctx.makeImage()
    }

    /// The size a capture is scaled to before it is uploaded. The words read in place of a picture are read at
    /// this same size, so sending words instead never means reading a different picture. Nil for an empty image.
    /// Never upscales; a window is capped by its longest edge, a whole screen by both edges (the reasons are with
    /// the caps in MainViewModel).
    static func uploadSize(width: Int, height: Int, wholeScreen: Bool,
                           maxEdge: Double = 1536, maxShortEdgeWhole: Double = 1100,
                           maxLongEdgeWhole: Double = 2560) -> (width: Int, height: Int)? {
        let w = Double(width), h = Double(height)
        guard w > 0, h > 0 else { return nil }
        let shortEdge = min(w, h), longEdge = max(w, h)
        // A capture as big as a screen gets the whole-screen caps whatever key took it: a maximised window on a 1080p
        // display (1920x1050) was cut to 1536 wide, the size at which a red Compile Error was once lost. Decided from the
        // pixels, so no earlier capture can leave a setting behind (Windows screen read fix 7, 2026-12-01).
        let roomy = wholeScreen || shortEdge >= screenSizedShortEdge
        let scale = roomy ? min(1.0, maxShortEdgeWhole / shortEdge, maxLongEdgeWhole / longEdge)
                                : min(1.0, maxEdge / longEdge)
        return (max(1, Int((w * scale).rounded())), max(1, Int((h * scale).rounded())))
    }

    /// A capture this tall on its short side is a screen's worth of content: 900 covers 1600x900 and up.
    static let screenSizedShortEdge: Double = 900

    private static func scaledIfLarge(_ image: CGImage) -> CGImage {
        let longest = max(image.width, image.height)
        guard longest > maxSide else { return image }
        let scale = Double(maxSide) / Double(longest)
        let w = max(1, Int(Double(image.width) * scale)), h = max(1, Int(Double(image.height) * scale))
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return image }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage() ?? image
    }
}

/// A flag that is set once, safely from any thread.
nonisolated final class OnceFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    /// Sets the flag and returns what it was.
    func swap(_ newValue: Bool) -> Bool {
        lock.lock(); defer { lock.unlock() }
        let old = value; value = newValue; return old
    }
}
