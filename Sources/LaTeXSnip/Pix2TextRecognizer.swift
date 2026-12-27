import CoreGraphics
import COnnxRuntime
import Foundation

/// Runs Pix2Text MFR 1.5 on this Mac through ONNX Runtime. The picture never
/// leaves the machine; the files come from `Pix2TextModelStore`.
///
/// The model reads one whole formula at a time, so what the repair stages of
/// `SnipPipeline` do for the Apple model does not apply here. It has one habit
/// of its own: body text cut off by the selection is read as part of the
/// formula, so `EdgeText` blanks it first.
public struct Pix2TextRecognizer: LatexRecognizing {
    let store: Pix2TextModelStore

    public var displayName: String { "pix2text-mfr-1.5" }
    public var readsOnce: Bool { true }

    public init(store: Pix2TextModelStore = .shared) {
        self.store = store
    }

    public func recognize(png: Data) async throws -> String {
        switch store.state {
        case .installed: break
        case .unsupported:
            throw RecognizerError.notConfigured("Pix2Text 는 Apple Silicon Mac 에서만 쓸 수 있습니다. 설정에서 다른 엔진을 고르세요.")
        case .downloading(let done):
            throw RecognizerError.notConfigured("Pix2Text 모델을 내려받는 중입니다 (\(Int(done * 100))%). 끝나면 다시 캡처하세요.")
        case .missing, .failed:
            throw RecognizerError.notConfigured("Pix2Text 모델이 없습니다. 설정에서 내려받으세요 (\(Pix2TextModelStore.downloadSizeText)).")
        }
        let image = try ImageTools.decoded(png)
        guard let pixels = Pix2TextInput.pixels(from: image) else {
            throw RecognizerError.failed("이미지를 준비할 수 없습니다.")
        }
        let store = self.store
        // The runtime blocks its thread for the whole read.
        let raw = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, Error>) in
            Pix2TextEngine.queue.async {
                continuation.resume(with: Result { try Pix2TextEngine.read(pixels, store: store) })
            }
        }
        let latex = LatexSanitizer.sanitize(Pix2TextOutput.withoutSingleRow(Pix2TextOutput.namedOperators(raw)))
        guard !latex.isEmpty else { throw RecognizerError.empty("모델이 빈 응답을 냈습니다.") }
        return latex
    }
}

/// The loaded model. Opening it costs a moment, so it stays for the next read.
/// Everything here runs on `queue`, one read at a time.
enum Pix2TextEngine {
    static let queue = DispatchQueue(label: "LaTeXSnip.pix2text", qos: .userInitiated)
    private static var loaded: (path: String, model: OpaquePointer, tokenizer: Pix2TextTokenizer)?

    private static let startToken: Int64 = 1
    private static let endToken: Int64 = 2
    /// A long aligned block is about 400 tokens; past this the model is looping.
    static let maximumTokens = 512

    static func read(_ pixels: [Float], store: Pix2TextModelStore) throws -> String {
        let (model, tokenizer) = try load(store)
        var message = [CChar](repeating: 0, count: 512)
        guard ls_ort_encode(model, pixels, Int64(Pix2TextInput.side), &message, message.count) == 0 else {
            throw failure(message)
        }
        var tokens = [startToken]
        while tokens.count <= maximumTokens {
            var next: Int64 = 0
            guard ls_ort_next(model, tokens, tokens.count, &next, &message, message.count) == 0 else {
                throw failure(message)
            }
            if next == endToken { return tokenizer.decode(tokens) }
            tokens.append(next)
        }
        throw RecognizerError.failed("Pix2Text 가 수식을 끝맺지 못했습니다. 수식 부분만 다시 선택해 주세요.")
    }

    private static func load(_ store: Pix2TextModelStore) throws -> (OpaquePointer, Pix2TextTokenizer) {
        let path = store.directory.path
        if let loaded, loaded.path == path { return (loaded.model, loaded.tokenizer) }
        let library = store.url(for: Pix2TextModelStore.runtimeName)
        // The library is code: check it again right before it is loaded.
        guard try Pix2TextModelStore.sha256(of: library) == Pix2TextModelStore.runtimeSHA256 else {
            throw RecognizerError.failed("Pix2Text 실행 라이브러리가 원본과 다릅니다. \(path) 폴더를 지우고 다시 내려받으세요.")
        }
        let tokenizer = try Pix2TextTokenizer(contentsOf: store.url(for: Pix2TextModelStore.tokenizerName))
        var message = [CChar](repeating: 0, count: 512)
        var model: OpaquePointer?
        let threads = Int32(max(1, min(4, ProcessInfo.processInfo.activeProcessorCount / 2)))
        guard ls_ort_open(library.path,
                          store.url(for: Pix2TextModelStore.encoderName).path,
                          store.url(for: Pix2TextModelStore.decoderName).path,
                          threads, &model, &message, message.count) == 0, let model else {
            throw failure(message)
        }
        if let old = loaded { ls_ort_close(old.model) }
        loaded = (path, model, tokenizer)
        return (model, tokenizer)
    }

    private static func failure(_ message: [CChar]) -> RecognizerError {
        .failed("Pix2Text 실행 실패: " + String(cString: message))
    }
}

/// Byte-level BPE vocabulary, decoding only.
struct Pix2TextTokenizer {
    private let pieces: [Int64: [UInt8]]

    init(contentsOf url: URL) throws {
        guard let root = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any],
              let model = root["model"] as? [String: Any],
              let vocabulary = model["vocab"] as? [String: Int] else {
            throw RecognizerError.failed("Pix2Text 토크나이저 형식이 예상과 다릅니다.")
        }
        self.init(vocabulary: vocabulary)
    }

    init(vocabulary: [String: Int]) {
        let bytes = Self.byteAlphabet
        var pieces: [Int64: [UInt8]] = [:]
        for (piece, id) in vocabulary {
            pieces[Int64(id)] = piece.unicodeScalars.compactMap { bytes[$0] }
        }
        self.pieces = pieces
    }

    /// Ids 0...4 are control tokens.
    func decode(_ tokens: [Int64]) -> String {
        String(decoding: tokens.filter { $0 > 4 }.flatMap { pieces[$0] ?? [] }, as: UTF8.self)
    }

    /// The printable stand-ins GPT-2 style vocabularies use for raw bytes.
    static let byteAlphabet: [Unicode.Scalar: UInt8] = {
        var table: [Unicode.Scalar: UInt8] = [:]
        var extra: UInt32 = 256
        for byte in UInt8.min...UInt8.max {
            if (33...126).contains(byte) || (161...172).contains(byte) || byte >= 174 {
                table[Unicode.Scalar(byte)] = byte
            } else {
                table[Unicode.Scalar(extra)!] = byte
                extra += 1
            }
        }
        return table
    }()
}

enum Pix2TextInput {
    static let side = 384

    /// Dark ink on a light page, squeezed to the square the model was trained on,
    /// as three equal planes in -1...1.
    static func pixels(from image: CGImage) -> [Float]? {
        guard let page = EdgeText.removed(from: image),
              let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side,
                                      space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(page, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let data = context.data else { return nil }
        let gray = UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: side * side)
        let plane = gray.map { Float($0) / 127.5 - 1 }
        return plane + plane + plane
    }
}

/// Body text above or below the formula that the selection cut through.
enum EdgeText {

    /// The picture with dark ink on white, without the lines of text that run
    /// into its top or bottom edge.
    static func removed(from image: CGImage) -> CGImage? {
        guard var (pixels, width, height) = ImageInk.inkOnLight(image) else { return nil }
        for row in rows(pixels: pixels, width: width, height: height) {
            for index in (row * width)..<((row + 1) * width) { pixels[index] = 255 }
        }
        return CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                         space: CGColorSpaceCreateDeviceGray(),
                         bitmapInfo: CGImageAlphaInfo.none.rawValue)?.makeImage()
    }

    /// Rows to blank: the inked rows that touch an edge, up to the first empty
    /// one, when they look like a cut line of text. A formula selected tightly
    /// reaches the edge too, and its numerator or a limit must stay.
    static func rows(pixels: [UInt8], width: Int, height: Int) -> [Int] {
        func strokes(_ row: Int) -> Int {
            var count = 0
            var inside = false
            for index in (row * width)..<((row + 1) * width) {
                let ink = pixels[index] < inkLevel
                if ink, !inside { count += 1 }
                inside = ink
            }
            return count
        }
        func strip(from edge: [Int]) -> [Int] {
            let strip = Array(edge.prefix { strokes($0) > 0 })
            // ink all the way across: there is nothing to separate
            guard strip.count < height, let outermost = strip.first,
                  strokes(outermost) >= minimumStrokes else { return [] }
            return strip
        }
        let found = strip(from: Array(0..<height)) + strip(from: (0..<height).reversed())
        let blank = Set(found)
        let remains = (0..<height).contains { !blank.contains($0) && strokes($0) > 0 }
        return remains ? found : []
    }

    private static let inkLevel: UInt8 = 200
    /// Strokes the picture's edge row cuts through. Measured: 15 or more for a
    /// line of body text (81 of 82 edges, the other a six-row fragment), 10 or
    /// fewer for 240 formulas trimmed to their own ink.
    static let minimumStrokes = 12
}

enum Pix2TextOutput {
    private static let names: Set<String> = [
        "arccos", "arcsin", "arctan", "arg", "cos", "cosh", "cot", "coth", "csc", "deg", "det", "dim", "exp",
        "gcd", "hom", "inf", "ker", "lg", "lim", "liminf", "limsup", "ln", "log", "max", "min", "Pr", "sec",
        "sin", "sinh", "sup", "tan", "tanh",
    ]

    /// `\operatorname { l o g }` is how this model writes `\log`.
    static func namedOperators(_ text: String) -> String {
        let pattern = try! NSRegularExpression(pattern: #"\\operatorname\s*\*?\s*\{([A-Za-z ]+)\}"#)
        var output = text
        for match in pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let whole = Range(match.range, in: text), let inner = Range(match.range(at: 1), in: text) else { continue }
            let name = text[inner].filter { $0 != " " }
            guard names.contains(name) else { continue }
            output.replaceSubrange(whole, with: "\\" + name + " ")
        }
        return output
    }

    /// A one-line formula sometimes comes back as an `aligned` block of one row,
    /// `\begin{aligned} { D } & { { } = x } \\ \end{aligned}`. Drop the block.
    static func withoutSingleRow(_ text: String) -> String {
        let open = "\\begin{aligned}", close = "\\end{aligned}"
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix(open), trimmed.hasSuffix(close) else { return text }
        var body = trimmed.dropFirst(open.count).dropLast(close.count).trimmingCharacters(in: .whitespaces)
        if body.hasSuffix("\\\\") { body = body.dropLast(2).trimmingCharacters(in: .whitespaces) }
        guard !body.contains("\\\\"), !body.contains("\\begin") else { return text }
        let cells = body.replacingOccurrences(of: "\\&", with: "\u{0}").components(separatedBy: "&").map { cell -> String in
            var cell = cell.trimmingCharacters(in: .whitespaces)
            if cell.hasPrefix("{"), let end = LatexSanitizer.matchingBrace(cell, from: cell.startIndex),
               cell.index(after: end) == cell.endIndex {
                cell = cell.dropFirst().dropLast().trimmingCharacters(in: .whitespaces)
            }
            if let empty = cell.range(of: #"^\{\s*\}"#, options: .regularExpression) { cell.removeSubrange(empty) }
            return cell.trimmingCharacters(in: .whitespaces)
        }
        return cells.joined(separator: " ").replacingOccurrences(of: "\u{0}", with: "\\&")
    }
}
