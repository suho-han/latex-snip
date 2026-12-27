import Foundation
import CoreGraphics

public enum SnipError: LocalizedError {
    case emptySelection
    case cropFailed(String)

    public var errorDescription: String? {
        switch self {
        case .emptySelection: return "선택 영역이 너무 작습니다"
        case .cropFailed(let detail): return "크롭 실패: " + detail
        }
    }
}

/// The part of a snip that does not touch the UI: turn a captured screen plus a
/// two-click selection into LaTeX. Shared by the app and by the CLI
/// (--simulate-snip) so the integration test exercises the same code.
public enum SnipPipeline {

    public static func croppedImage(from image: CGImage,
                                    selectionInPoints: CGRect,
                                    viewSize: CGSize,
                                    margin: Double) throws -> CGImage {
        let imageSize = CGSize(width: image.width, height: image.height)
        var pixelRect = CropGeometry.pixelRect(selection: selectionInPoints,
                                               viewSize: viewSize,
                                               imageSize: imageSize)
        guard pixelRect.width >= 1, pixelRect.height >= 1 else {
            throw SnipError.emptySelection
        }
        let scale = viewSize.width > 0 ? imageSize.width / viewSize.width : 1
        let pixelMargin = CGFloat(max(margin, 0)) * max(scale, 1)
        pixelRect = CropGeometry.expanded(pixelRect, by: pixelMargin, within: imageSize)

        guard let cropped = image.cropping(to: pixelRect) else {
            throw SnipError.cropFailed("\(pixelRect) in \(imageSize)")
        }
        return cropped
    }

    public static func recognize(png: Data, recognizer: LatexRecognizing) async throws -> String {
        let latex = try await recognizer.recognize(png: png)
        guard !latex.isEmpty else { throw RecognizerError.empty("빈 결과") }
        return latex
    }

    /// The image as the model should see it: enlarged by the configured factor,
    /// optionally inverted (the decorrelated second read).
    static func prepared(_ image: CGImage, scale: Int, inverted: Bool) -> Data? {
        let enlarged = ImageTools.upscaled(image, factor: scale) ?? image
        let final = inverted ? (ImageTools.inverted(enlarged) ?? enlarged) : enlarged
        return try? ImageTools.png(final)
    }

    /// Reads an image with the enlargement applied.
    static func read(_ image: CGImage, scale: Int, inverted: Bool,
                     recognizer: LatexRecognizing) async throws -> String {
        guard let data = prepared(image, scale: scale, inverted: inverted) else {
            throw RecognizerError.empty("이미지를 준비할 수 없습니다")
        }
        return try await recognize(png: data, recognizer: recognizer)
    }

    public struct Transcription {
        public let latex: String
        public let note: String?
        /// what the recogniser produced before the radical extent was corrected
        public let raw: String
        /// a second, decorrelated read disagreed with the first one
        public let alternative: String?
        /// the tail re-read replaced script markers (`^` became `_` or back)
        public let tailFlipped: Int
        /// the crop looks like a sentence, not a formula: show it, do not copy it
        public var looksLikeProse: Bool { LatexSanitizer.looksLikeProse(latex) }
        public var proseNote: String? {
            looksLikeProse ? "문장으로 보입니다 — 그대로 복사했으니, 수식만 필요하면 다시 선택하세요" : nil
        }
    }

    /// Recognises the crop and, when the image shows a single square root,
    /// re-reads the region under the bar to pin down the radical's extent.
    /// The on-device model reliably pulls the following factor into \sqrt{...};
    /// the radicand-only reading does not have that ambiguity.
    public static func transcribe(png: Data,
                                  image: CGImage,
                                  recognizer: LatexRecognizing) async throws -> Transcription {
        // An empty crop must never reach the model: it answers with a
        // confidently invented formula instead of admitting there is nothing.
        guard ImageInk.hasContent(image) else {
            Log.shared.write("ink: blank crop, not calling the recogniser")
            throw RecognizerError.empty("선택한 영역이 비어 있습니다. 수식이 보이는 부분을 다시 선택해 주세요.")
        }
        if recognizer.readsOnce {
            let latex = try await recognize(png: png, recognizer: recognizer)
            return Transcription(latex: latex, note: nil, raw: latex, alternative: nil, tailFlipped: 0)
        }
        let scale = max(1, SettingsStore.shared.recognizeScale)
        var latex = try await read(image, scale: scale, inverted: false, recognizer: recognizer)
        if SettingsStore.shared.fracFix { latex = await fractionReading(image, scale: scale, whole: latex, recognizer: recognizer) }
        if SettingsStore.shared.nestFix { latex = await nestReading(image, scale: scale, whole: latex, recognizer: recognizer) }
        var tailFlips = 0
        if SettingsStore.shared.tailFix, ScriptTail.hasNestedScript(latex) {
            let outcome = await tailReading(image, scale: scale, whole: latex, recognizer: recognizer)
            latex = outcome.latex
            tailFlips = outcome.flips
        }
        if SettingsStore.shared.tailFix, let staircase = ScriptTail.descendingStaircase(latex, around: image) {
            latex = staircase
            Log.shared.write("nest: the subscripts step down in the picture — nested them")
        }
        if SettingsStore.shared.accentFix {
            let repaired = AccentInk.verify(latex: latex, around: image)
            if repaired != latex {
                Log.shared.write("accent: dropped a mark the picture does not show")
                latex = repaired
            }
            // the opposite loss: a mark the picture shows and the reading dropped
            if let added = AccentAdd.apply(latex: latex, around: image) {
                latex = added
            }
        }
        if SettingsStore.shared.delimFix, let undelimited = DelimiterInk.drop(latex: latex, around: image) {
            Log.shared.write("delim: dropped a bar pair the picture does not show")
            latex = undelimited
        }
        if SettingsStore.shared.boldFix {
            let repaired = BoldWrap.wrap(latex: latex, around: image)
            if repaired != latex {
                Log.shared.write("bold: stroke measurement added a \\mathbf")
                latex = repaired
            }
        }
        if SettingsStore.shared.uprightFix {
            let repaired = UprightWrap.wrap(latex: latex, around: image)
            if repaired != latex {
                Log.shared.write("upright: the differential stands straight in the picture — added \\mathrm")
                latex = repaired
            }
        }
        // A stage that removes an accent can leave `\mathbf` around a bare Greek
        // letter (`\mathbf{\dot{\theta}}` -> `\mathbf{\theta}`), which is not
        // what bolds a Greek letter. Cheap, idempotent, done once at the end.
        let normalized = LatexSanitizer.normalizeBold(latex)
        if normalized != latex {
            latex = normalized
        }
        let crossCheck = try await secondOpinion(image: image, scale: scale,
                                                 first: latex, recognizer: recognizer)
        func finish(_ value: String, note: String?) -> Transcription {
            // The picture keeps the style the model drops: one capital letter, one
            // glyph, so rewrite only that letter when the blocks line up.
            let styled = SettingsStore.shared.styleFix ? StyleRepair.apply(latex: value, around: image) : nil
            return Transcription(latex: styled?.latex ?? value,
                                 note: note ?? crossCheck.note,
                                 raw: latex,
                                 alternative: crossCheck.alternative,
                                 tailFlipped: tailFlips)
        }
        guard SettingsStore.shared.radicalFix else { return finish(latex, note: nil) }
        guard latex.contains("\\sqrt") else {
            return finish(latex, note: nil)
        }
        let bars = RadicalDetector.outerBars(RadicalDetector.bars(in: image))
        guard !bars.isEmpty else {
            Log.shared.write("radical: no bar found, skipping automatic fix")
            return finish(latex, note: nil)
        }
        let spans = RadicalFixer.sqrtSpans(in: latex)
        guard bars.count == spans.count, bars.count <= 4 else {
            Log.shared.write("radical: \(bars.count) bars vs \(spans.count) roots, skipping automatic fix")
            return finish(latex, note: "근호가 여러 개라 범위를 자동 교정하지 않았습니다")
        }

        // right to left: rewriting one root does not move the ones before it
        var updated = latex
        var notes: [String] = []
        for index in stride(from: bars.count - 1, through: 0, by: -1) {
            let bar = bars[index]
            guard let rect = RadicalDetector.radicandRect(for: bar, in: image),
                  let crop = image.cropping(to: rect),
                  let reading = try? await read(crop, scale: scale, inverted: false, recognizer: recognizer) else {
                Log.shared.write("radical: radicand crop failed for bar \(bar.x0)...\(bar.x1)")
                continue
            }
            // the bar covering every inked column means the root is the whole
            // formula: the crop read replaces it instead of being spliced in
            // only the ink *under* the bar counts: the radical's own tail is ink
            // to the left of it, and a term beside the root is ink to the right
            let below = ImageTools.inkRuns(image, belowRow: bar.y1)
            // the root covers everything when nothing stands to its right and the
            // only block left of the bar is the radical's own tail
            let coversAll = bars.count == 1
                && below.last.map { bar.x1 >= $0.last - 2 } == true
                && below.filter { $0.last < bar.x0 - 1 }.count <= 1
                && !RadicalDetector.hasWiderRuleBelow(image, bar: bar)
            let outcome = (coversAll ? RadicalFixer.wholeRoot(latex: updated, reading: reading) : nil)
                ?? RadicalFixer.apply(latex: updated,
                                      radicand: reading,
                                      spanIndex: index,
                                      spanCount: bars.count)
            Log.shared.write("radical: bar=\(bar.x0)...\(bar.x1) radicand=\(reading) applied=\(outcome.applied)")
            if outcome.applied { updated = outcome.latex }
            if let note = outcome.note, !notes.contains(note) { notes.append(note) }
        }
        return finish(updated, note: notes.first)
    }

    struct CrossCheck {
        let note: String?
        let alternative: String?
    }

    /// Rebuilds a nested fraction from its numerator and denominator: the model
    /// invents a clause on this shape (measured), and the bar geometry says
    /// exactly where the two halves are.
    static func fractionReading(_ image: CGImage, scale: Int, whole: String,
                                recognizer: LatexRecognizing) async -> String {
        guard whole.contains("\\frac") else { return whole }
        let bars = FractionRemedy.bars(in: image)
        guard let outer = FractionRemedy.outerBar(of: bars, middle: FractionRemedy.inkMiddle(in: image)),
              let regions = FractionRemedy.regions(for: outer, in: image),
              let numeratorCrop = image.cropping(to: regions.numerator),
              let denominatorCrop = image.cropping(to: regions.denominator) else {
            return whole
        }
        // the same half is read differently at different enlargements
        // (`\frac{a}{b}` at 2x and 4x, `\frac{a}{h}` at 3x), so a reading that
        // introduces an unknown symbol is simply skipped and the next scale tried
        // A half can come back shallower at one enlargement (`a` instead of
        // `\frac{a}{b}`) and both readings pass the token check, so every scale
        // is read and the one that keeps the most of the picture wins.
        var candidates: [(latex: String, tokens: Int)] = []
        var rejected: [String] = []
        for factor in [max(3, scale), 4, 5] {
            guard let numerator = try? await read(numeratorCrop, scale: factor, inverted: false, recognizer: recognizer),
                  let denominator = try? await read(denominatorCrop, scale: factor, inverted: false, recognizer: recognizer) else {
                continue
            }
            let rebuilt = LatexSanitizer.sanitize("\\frac{" + numerator + "}{" + denominator + "}")
            if FractionRemedy.shouldAdopt(rebuilt: rebuilt, whole: whole) {
                candidates.append((rebuilt, FractionRemedy.tokens(rebuilt).count))
            } else {
                rejected.append("\(factor)x:\(rebuilt)")
            }
        }
        guard let best = candidates.max(by: { $0.tokens < $1.tokens }) else {
            Log.shared.write("frac: rejected \(rejected.joined(separator: " | ")) whole=\(whole)")
            return whole
        }
        Log.shared.write("frac: bar=\(outer.x0)...\(outer.x1)@\(outer.y) rebuilt=\(best.latex) (was \(whole))")
        return best.latex
    }

    /// Reads the superscript block on its own and puts back the nesting the
    /// whole-line read flattened (`T_{i j}^{k l}` -> `T_{i j}^{k^{l}}`).
    static func nestReading(_ image: CGImage, scale: Int, whole: String,
                            recognizer: LatexRecognizing) async -> String {
        let groups = ScriptTail.flatScriptGroups(whole)
        guard let group = groups.last else { return whole }
        guard let region = ImageTools.superscriptRegion(image),
              let crop = image.cropping(to: region) else {
            return whole
        }
        // the region is tiny, so a second try at a different enlargement is
        // cheap and the readings disagree often enough to be worth it
        let content = String(whole[group])
        var upgraded: String?
        var lastReading = ""
        for factor in [max(3, scale), 4, 5] {
            guard let reading = try? await read(crop, scale: factor, inverted: false, recognizer: recognizer) else { continue }
            lastReading = reading
            if let adopted = ScriptTail.adoptable(groupContent: content, reading: reading) {
                upgraded = adopted
                break
            }
        }
        guard let upgraded else {
            Log.shared.write("nest: rejected reading=\(lastReading)")
            return whole
        }
        var updated = whole
        updated.replaceSubrange(group, with: upgraded)
        Log.shared.write("nest: \(whole) -> \(updated) (region \(Int(region.minX))+\(Int(region.width)))")
        return updated
    }

    /// Re-reads the part after the last wide gap and adopts its script markers
    /// where the two readings differ in nothing else.
    static func tailReading(_ image: CGImage, scale: Int, whole: String,
                            recognizer: LatexRecognizing) async -> (latex: String, flips: Int) {
        let rectangles = ImageTools.verticalSegments(image)
        guard rectangles.count > 1 else { return (whole, 0) }
        let startX = rectangles[rectangles.count - 2].origin.x
        let tailRect = CGRect(x: startX, y: 0,
                              width: CGFloat(image.width) - startX,
                              height: CGFloat(image.height))
        guard let crop = image.cropping(to: tailRect),
              let tailRead = try? await read(crop, scale: scale, inverted: false, recognizer: recognizer) else {
            return (whole, 0)
        }
        guard let repair = ScriptTail.reconcile(whole: whole, tailRead: tailRead) else {
            Log.shared.write("tail: no script-only difference tail=\(tailRead)")
            return (whole, 0)
        }
        Log.shared.write("tail: flips=\(repair.flips) matched=\(repair.matched) -> \(repair.latex)")
        return (repair.latex, repair.flips)
    }

    /// Reads the inverted crop and reports a disagreement instead of picking a
    /// winner: of 8 measured disagreements the first read was right twice and
    /// the second four times, so neither order can be trusted blindly.
    static func secondOpinion(image: CGImage,
                              scale: Int,
                              first: String,
                              recognizer: LatexRecognizing) async throws -> CrossCheck {
        guard SettingsStore.shared.verifyRead else { return CrossCheck(note: nil, alternative: nil) }
        guard !LatexSanitizer.looksLikeProse(first) else { return CrossCheck(note: nil, alternative: nil) }
        guard let second = try? await read(image, scale: scale, inverted: true, recognizer: recognizer) else {
            Log.shared.write("verify: second read failed, keeping the first result")
            return CrossCheck(note: nil, alternative: nil)
        }
        if ReadAgreement.agrees(first, second) {
            Log.shared.write("verify: both reads agree")
            // The second reading is kept even when it agrees: the reads are not
            // identical, and what one drops (a \mathbf wrapper) the other often
            // keeps, which is the only cheap signal for the bold losses.
            return CrossCheck(note: nil, alternative: second)
        }
        Log.shared.write("verify: reads differ first=\(first) second=\(second)")
        return CrossCheck(note: "두 번 읽었을 때 결과가 다릅니다 — 확인 후 사용하세요", alternative: second)
    }
}
