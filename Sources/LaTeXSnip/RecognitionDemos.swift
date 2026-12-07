import AppKit

/// One recognition behavior's before/after example, shown inside the settings
/// window so a switch can be understood without reading the README. Every pair
/// comes from a measured run (README: 굵은 글씨 복구 / 악센트 / 중첩 분수 /
/// 첨자 재읽기 / 2배 확대 / 교차 확인 / 워밍업 절).
public struct RecognitionDemo {
    public struct State {
        /// Bundled real paper crop (Contents/Resources/Demos/<name>.png).
        public let crop: String?
        /// The formula as it appears in the picture, rendered (used when no
        /// real paper crop exists for this behavior).
        public let input: String?
        /// The formula the recogniser returned for this state.
        public let latex: String?
        /// For behaviors that change timing instead of the formula.
        public let text: String?
        public let note: String

        public init(crop: String? = nil, input: String? = nil, latex: String? = nil,
                    text: String? = nil, note: String) {
            self.crop = crop
            self.input = input
            self.latex = latex
            self.text = text
            self.note = note
        }
    }

    public let key: String
    public let off: State
    public let on: State
    /// A behavior that changes timing, not the formula: one static line and no
    /// animation ("첫 캡처 2.4 s → 1.3 s").
    public let staticText: String?

    public init(key: String, off: State, on: State) {
        self.key = key
        self.off = off
        self.on = on
        self.staticText = nil
    }

    public init(key: String, staticText: String, note: String) {
        self.key = key
        self.off = State(text: staticText, note: note)
        self.on = State(text: staticText, note: note)
        self.staticText = staticText
    }

    public static func demo(for key: String) -> RecognitionDemo? {
        all.first { $0.key == key }
    }

    public static let all: [RecognitionDemo] = [
        RecognitionDemo(
            key: "verify",
            off: State(crop: "verify", latex: #"f(\mathbf{x}_{i}, \mathbf{x}_{j}) = e^{\theta(\mathbf{x}_{i})^{T} \phi(\mathbf{x}_{j})}"#,
                       note: "한 번만 읽어 다른 해석이 있었는지 모름"),
            on: State(crop: "verify", latex: #"\epsilon^{\theta(\mathbf{x}_{i})^{T}} \phi(\mathbf{x}_{j})"#,
                      note: "반전해서 다시 읽은 결과 — 불일치 경고")),
        RecognitionDemo(
            key: "scale",
            off: State(crop: "scale", latex: #"\sum_{\mathbf{j}, \mathbf{j}}"#,
                       note: "작은 ∀j 를 잃음 (3회 중 3회)"),
            on: State(crop: "scale", latex: #"\sum_{\forall j}"#,
                      note: "∀j 복원 (3회 중 3회)")),
        RecognitionDemo(
            key: "nest",
            off: State(input: #"T_{ij}^{k^{l}}"#, latex: #"T_{i j}^{k l}"#, note: "중첩 깊이를 잃음"),
            on: State(input: #"T_{ij}^{k^{l}}"#, latex: #"T_{ij}^{k^{l}}"#, note: "첨자 블록을 다시 읽어 복구")),
        RecognitionDemo(
            key: "frac",
            off: State(input: #"\frac{\frac{a}{b}}{\frac{c}{d}}"#, latex: #"\frac{a}{\frac{b}{c}} = \frac{d}{c}"#,
                       note: "막대를 잘못 묶어 없는 등식을 만듦"),
            on: State(input: #"\frac{\frac{a}{b}}{\frac{c}{d}}"#, latex: #"\frac{\frac{a}{b}}{\frac{c}{d}}"#,
                      note: "그림에서 다시 조립")),
        RecognitionDemo(
            key: "bold",
            off: State(input: #"\mathbf{A}\mathbf{x} = \lambda\mathbf{x}"#, latex: #"\mathbf{A}\mathbf{x} = \lambda x"#,
                       note: "굵기를 일부 잃음 (0/10 → 10/10)"),
            on: State(input: #"\mathbf{A}\mathbf{x} = \lambda\mathbf{x}"#, latex: #"\mathbf{A}\mathbf{x} = \lambda\mathbf{x}"#,
                      note: "획 두께로 판정해 복구")),
        RecognitionDemo(
            key: "accent",
            off: State(input: #"\hat{\mathbf{y}}"#, latex: #"\hat{\mathbf{\dot{y}}}"#, note: "그림에 없는 점을 붙임"),
            on: State(input: #"\hat{\mathbf{y}}"#, latex: #"\hat{\mathbf{y}}"#, note: "악센트 수를 대조해 제거")),
        RecognitionDemo(
            key: "warmup",
            staticText: "첫 캡처 2.4 s → 1.3 s",
            note: "시작할 때 모델을 미리 올려 두면 첫 캡처가 빨라짐"),
    ]

    static func resource(named name: String) -> NSImage? {
        // 찾는 순서: 앱 번들 → (swift build 실행 파일은 번들 Resources가 없어서)
        // 실행 파일 옆 Resources/ → 소스 트리의 Resources/. 개발 중 CLI·스냅샷·테스트
        // 실행에서도 실제 크롭이 보이도록 뒤의 두 단계가 있다.
        var candidates: [URL] = []
        if let resourceURL = Bundle.main.resourceURL {
            candidates.append(resourceURL.appendingPathComponent("Demos").appendingPathComponent(name + ".png"))
        }
        if let executableURL = Bundle.main.executableURL?.deletingLastPathComponent() {
            candidates.append(executableURL.appendingPathComponent("Resources/Demos").appendingPathComponent(name + ".png"))
        }
        // 소스 트리: RecognitionDemos.swift에서 저장소 루트를 거슬러 올라간다.
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()           // …/Sources/LaTeXSnip
            .deletingLastPathComponent()           // …/Sources
            .deletingLastPathComponent()           // 저장소 루트
            .appendingPathComponent("Resources/Demos")
            .appendingPathComponent(name + ".png")
        candidates.append(sourceURL)
        for url in candidates where FileManager.default.fileExists(atPath: url.path) {
            if let image = NSImage(contentsOf: url) { return image }
        }
        for url in candidates {
            Log.shared.write("demo resource miss: \(url.path) exists=\(FileManager.default.fileExists(atPath: url.path))")
        }
        return nil
    }
}

/// One card per switch. The card is split in half: the picture the recogniser
/// worked on (입력) on the left, and the formula it returned (출력) on the right.
/// When the switch changes, the returned formula does not slide in as a whole —
/// the parts that differ change **in place** (see `MorphFormulaView`), so a
/// missing `\forall` appears where the subscript is and `x` turns bold where the
/// `x` stands. The walk runs by itself and replays on click.
public final class BrandDemoStrip: NSView {

    /// Demo harness snapshots must not catch the card mid-swap.
    public static var ambientEnabled = true

    private let demo: RecognitionDemo
    private let stateChip = NSTextField(labelWithString: "적용 안 함")
    private let noteLabel = NSTextField(labelWithString: "")
    private let hint = NSTextField(labelWithString: "클릭하면 다시 재생")
    private let inputPaper = NSView()
    private let inputView = CenteredImageView()
    private let inputTag = NSTextField(labelWithString: "입력")
    private let outputPaper = NSView()
    private let outputTag = NSTextField(labelWithString: "출력")
    private let outputMark = NSTextField(labelWithString: "\u{2715}")
    private var morph: MorphFormulaView?
    private let staticText = NSTextField(labelWithString: "")
    private var timer: Timer?
    private var showsOn = true
    private var isReplaying = false
    private var fastTicks = 0
    private var slideTimer: Timer?
    private var slideStep = 0

    /// Steps of the in-place transition (32 ms each) — a timer-driven animation
    /// instead of a Core Animation one, so the motion is part of the view state
    /// itself and a screenshot taken mid-transition shows what a person sees.
    private static let slideSteps = 11
    private var splitConstraints: [NSLayoutConstraint] = []
    private var fullWidthConstraint: NSLayoutConstraint?

    public init(demo: RecognitionDemo) {
        self.demo = demo
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = Brand.Metric.cardRadius
        layer?.backgroundColor = Brand.surface.cgColor
        layer?.borderWidth = 1
        layer?.borderColor = Brand.accentAlpha(0.35).cgColor

        stateChip.font = Brand.Font.caption(10)
        stateChip.textColor = Brand.accentInk
        stateChip.wantsLayer = true
        stateChip.layer?.cornerRadius = 7
        stateChip.layer?.backgroundColor = Brand.accent.cgColor
        stateChip.alignment = .center
        stateChip.translatesAutoresizingMaskIntoConstraints = false

        noteLabel.font = Brand.Font.caption(10)
        noteLabel.textColor = Brand.textFaint
        noteLabel.lineBreakMode = .byTruncatingTail
        noteLabel.translatesAutoresizingMaskIntoConstraints = false

        hint.font = Brand.Font.caption(10)
        hint.textColor = Brand.textFaint
        hint.translatesAutoresizingMaskIntoConstraints = false

        // Both halves are plain white paper; the tags sit inside, top right.
        for paper in [inputPaper, outputPaper] {
            paper.wantsLayer = true
            paper.layer?.cornerRadius = 8
            paper.layer?.backgroundColor = NSColor.white.cgColor
            paper.translatesAutoresizingMaskIntoConstraints = false
            addSubview(paper)
        }
        for tag in [inputTag, outputTag] {
            tag.font = Brand.Font.caption(9)
            tag.textColor = NSColor(white: 0.45, alpha: 1)
            tag.alignment = .right
            tag.translatesAutoresizingMaskIntoConstraints = false
        }
        outputMark.font = Brand.Font.caption(10)
        outputMark.alignment = .right
        outputMark.translatesAutoresizingMaskIntoConstraints = false

        inputView.translatesAutoresizingMaskIntoConstraints = false
        inputPaper.addSubview(inputView)
        inputPaper.addSubview(inputTag)
        outputPaper.addSubview(outputTag)
        outputPaper.addSubview(outputMark)

        // Left picture: a real paper crop when one exists, otherwise the input
        // formula rendered. Built step by step; chaining this many optionals in
        // one expression makes the type checker give up.
        var picture: NSImage?
        if let name = demo.on.crop { picture = RecognitionDemo.resource(named: name) }
        if picture == nil, let name = demo.off.crop { picture = RecognitionDemo.resource(named: name) }
        if picture == nil, let input = demo.on.input { picture = BrandDemoStrip.render(input, baseSize: 24, maxWidth: 300) }
        if picture == nil, let input = demo.off.input { picture = BrandDemoStrip.render(input, baseSize: 24, maxWidth: 300) }
        inputView.image = picture

        if demo.staticText == nil,
           let view = MorphFormulaView(off: demo.off.latex, on: demo.on.latex,
                                       baseSize: 30, maxWidth: 300) {
            outputPaper.addSubview(view)
            morph = view
        }

        staticText.font = .monospacedDigitSystemFont(ofSize: 15, weight: .medium)
        staticText.textColor = NSColor(white: 0.15, alpha: 1)
        staticText.alignment = .center
        staticText.stringValue = demo.staticText ?? ""
        staticText.translatesAutoresizingMaskIntoConstraints = false
        outputPaper.addSubview(staticText)

        addSubview(stateChip)
        addSubview(noteLabel)
        addSubview(hint)

        // The split is the default; a timing-only card hides the left half and
        // lets the output take the full width.
        let halfWidth = inputPaper.widthAnchor.constraint(equalTo: outputPaper.widthAnchor)
        let outputAfterInput = outputPaper.leadingAnchor.constraint(equalTo: inputPaper.trailingAnchor, constant: 12)
        let outputFullWidth = outputPaper.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14)
        outputFullWidth.priority = .defaultLow
        splitConstraints = [halfWidth, outputAfterInput]
        fullWidthConstraint = outputFullWidth

        NSLayoutConstraint.activate([
            stateChip.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            stateChip.topAnchor.constraint(equalTo: topAnchor, constant: 11),
            stateChip.widthAnchor.constraint(equalToConstant: 30),
            stateChip.heightAnchor.constraint(equalToConstant: 15),

            inputPaper.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            inputPaper.topAnchor.constraint(equalTo: stateChip.bottomAnchor, constant: 9),
            inputPaper.heightAnchor.constraint(equalToConstant: 100),
            halfWidth,
            outputAfterInput,
            outputFullWidth,

            outputPaper.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            outputPaper.topAnchor.constraint(equalTo: inputPaper.topAnchor),
            outputPaper.heightAnchor.constraint(equalTo: inputPaper.heightAnchor),

            noteLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            noteLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            noteLabel.topAnchor.constraint(equalTo: inputPaper.bottomAnchor, constant: 8),

            hint.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            hint.topAnchor.constraint(equalTo: noteLabel.bottomAnchor, constant: 4),
            hint.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),
        ])

        if demo.staticText != nil {
            // Timing-only card: no state chip, no split, no animation.
            for constraint in splitConstraints { constraint.isActive = false }
            fullWidthConstraint?.priority = .required
            inputPaper.isHidden = true
            stateChip.isHidden = true
            outputTag.isHidden = true
            outputMark.isHidden = true
            outputPaper.topAnchor.constraint(equalTo: topAnchor, constant: 11).isActive = true
            noteLabel.font = Brand.Font.caption(11)
            hint.isHidden = true
        }

        set(active: true)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    public override func layout() {
        super.layout()
        for paper in [inputPaper, outputPaper] where !paper.isHidden {
            let bounds = paper.bounds
            guard bounds.width > 1 else { continue }
            // Contents fill the paper and each one centres itself inside that
            // box, so a formula sits in the middle both ways; the tags are a
            // small overlay in the corner.
            let inset: CGFloat = 9
            inputView.frame = bounds.insetBy(dx: inset, dy: inset)
            morph?.frame = bounds.insetBy(dx: inset, dy: inset)
            staticText.frame = NSRect(x: 0, y: (bounds.height - 18) / 2, width: bounds.width, height: 18)
            inputTag.frame = NSRect(x: bounds.width - 60, y: bounds.height - 17, width: 52, height: 12)
            outputTag.frame = NSRect(x: bounds.width - 60, y: bounds.height - 17, width: 34, height: 12)
            outputMark.frame = NSRect(x: bounds.width - 24, y: bounds.height - 18, width: 16, height: 14)
        }
    }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { stopTimer() } else { startTimer() }
    }

    /// Snaps the card to the state the switch is actually in (no animation).
    public func set(active isOn: Bool) {
        showsOn = isOn
        slideTimer?.invalidate()
        slideTimer = nil
        morph?.progress = isOn ? 1 : 0
        applyChrome(isOn: isOn)
    }

    /// The card compares two readings of the same picture — with the behaviour
    /// (what the app does now) and without it — so the two states are labelled
    /// by the reading, not by a switch that no longer exists.
    private func applyChrome(isOn: Bool) {
        let state = isOn ? demo.on : demo.off
        stateChip.stringValue = isOn ? "지금" : "빼면"
        stateChip.textColor = isOn ? Brand.accentInk : Brand.textMuted
        stateChip.layer?.backgroundColor = (isOn ? Brand.accent : Brand.strokeStrong).cgColor
        outputMark.stringValue = isOn ? "\u{2713}" : "\u{2715}"
        outputMark.textColor = isOn ? Brand.accent : Brand.danger
        noteLabel.stringValue = state.note
    }

    /// Steps the morph from the current formula to the other one: identical
    /// parts stay still, the changed parts cross over where they stand.
    private func transition(to isOn: Bool, animated: Bool) {
        applyChrome(isOn: isOn)
        slideTimer?.invalidate()
        slideTimer = nil
        guard let morph else { return }
        guard animated, window != nil else {
            morph.progress = isOn ? 1 : 0
            return
        }
        slideStep = 0
        let timer = Timer(timeInterval: 0.032, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.slideStep += 1
            let raw = min(1, Double(self.slideStep) / Double(BrandDemoStrip.slideSteps))
            // ease-in-out
            let t = CGFloat(raw < 0.5 ? 2 * raw * raw : 1 - pow(-2 * raw + 2, 2) / 2)
            morph.progress = isOn ? t : 1 - t
            if self.slideStep >= BrandDemoStrip.slideSteps {
                self.slideTimer?.invalidate()
                self.slideTimer = nil
                morph.progress = isOn ? 1 : 0
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        slideTimer = timer
    }

    // MARK: - Animation

    private func startTimer() {
        guard demo.staticText == nil, BrandDemoStrip.ambientEnabled, timer == nil else { return }
        let timer = Timer(timeInterval: 2.6, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        if isReplaying {
            fastTicks += 1
            showsOn.toggle()
            transition(to: showsOn, animated: true)
            if fastTicks >= 4 {
                isReplaying = false
                restartAmbient()
            }
            return
        }
        showsOn.toggle()
        transition(to: showsOn, animated: true)
    }

    private func restartAmbient() {
        stopTimer()
        startTimer()
    }

    public override func mouseDown(with event: NSEvent) {
        guard demo.staticText == nil, !isReplaying else { return }
        isReplaying = true
        fastTicks = 0
        stopTimer()
        let timer = Timer(timeInterval: 0.9, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    static func render(_ latex: String, baseSize: CGFloat = 24, maxWidth: CGFloat = 280) -> NSImage? {
        let output = MiniLatexRenderer.render(latex, baseSize: baseSize, maxWidth: maxWidth, scale: 2)
        guard let image = output.image else { return nil }
        // The 2x pixels are kept as points so the sample stays crisp at this size.
        return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    }
}


/// Draws a picture so that the **ink** — not the white box around it — sits in
/// the middle of the bounds. The ink centroid (not the bounding box) is used so
/// a speck from the line above cannot pull the picture off centre.
final class CenteredImageView: NSView {
    var image: NSImage? {
        didSet {
            ink = image.flatMap(CenteredImageView.inkOf)
            needsDisplay = true
        }
    }

    private struct Ink {
        var centroid: CGPoint
        var extent: CGSize
        var imageSize: CGSize
    }

    private var ink: Ink?

    private static var inkCache: [String: Ink] = [:]

    private static func inkOf(_ image: NSImage) -> Ink? {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let key = "\(ObjectIdentifier(image).hashValue)-\(cgImage.width)x\(cgImage.height)"
        if let cached = inkCache[key] { return cached }
        let rep = NSBitmapImageRep(cgImage: cgImage)
        let width = rep.pixelsWide
        let height = rep.pixelsHigh
        guard width > 2, height > 2 else { return nil }
        var sumX = 0.0, sumY = 0.0, count = 0.0
        var minX = width, maxX = -1, minY = height, maxY = -1
        for y in 0..<height {
            for x in 0..<width {
                guard let color = rep.colorAt(x: x, y: y) else { continue }
                guard color.alphaComponent > 0.2 else { continue }
                let brightness = (color.redComponent + color.greenComponent + color.blueComponent) / 3
                guard brightness < 0.6 else { continue }
                sumX += Double(x); sumY += Double(y); count += 1
                minX = min(minX, x); maxX = max(maxX, x)
                minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard count > 0, maxX >= minX, maxY >= minY else { return nil }
        let ink = Ink(centroid: CGPoint(x: CGFloat(minX + maxX) / 2, y: CGFloat(minY + maxY) / 2),
                      extent: CGSize(width: maxX - minX + 1, height: maxY - minY + 1),
                      imageSize: CGSize(width: width, height: height))
        inkCache[key] = ink
        return ink
    }

    override func draw(_ dirtyRect: NSRect) {
        // 종이(흰 바탕)는 이 뷰가 칠한다: 크롭된 수식 이미지가 박스보다 작아도
        // 남는 영역이 투명으로 비치지 않게 한다.
        NSColor.white.setFill()
        bounds.fill()
        guard bounds.width > 1, bounds.height > 1,
              let image, let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        let source = CGSize(width: CGFloat(cgImage.width), height: CGFloat(cgImage.height))
        var drawRect: CGRect
        var payload = cgImage
        if let ink {
            // 잉크 부분만 골라 박스에 맞춘다. 그림 전체를 잉크 크기에 맞춰
            // 확대하면 흰 여백이 박스를 덮고 잉크가 화면 밖으로 밀려났고,
            // 그림 전체를 박스에 맞추면 잉크가 너무 작아 보였다. 잉크만
            // 크롭하면 두 문제가 함께 사라진다.
            // inkOf는 아래가 원점(bottom-up), cgImage.cropping(to:)은 위가
            // 원점(top-left)이므로 y를 뒤집어 준다.
            let padding: CGFloat = 6
            let bottomLeft = CGRect(x: ink.centroid.x - ink.extent.width / 2,
                                    y: ink.centroid.y - ink.extent.height / 2,
                                    width: ink.extent.width,
                                    height: ink.extent.height)
                .insetBy(dx: -padding, dy: -padding)
                .intersection(CGRect(origin: .zero, size: source))
            let crop = CGRect(x: bottomLeft.minX,
                              y: source.height - bottomLeft.maxY,
                              width: bottomLeft.width,
                              height: bottomLeft.height)
            guard crop.width > 1, crop.height > 1 else { return }
            let factor = min((bounds.width - 12) / crop.width,
                             (bounds.height - 12) / crop.height)
            let drawSize = CGSize(width: crop.width * factor, height: crop.height * factor)
            drawRect = CGRect(x: (bounds.width - drawSize.width) / 2,
                              y: (bounds.height - drawSize.height) / 2,
                              width: drawSize.width,
                              height: drawSize.height)
            guard let cropped = cgImage.cropping(to: crop) else { return }
            payload = cropped
        } else {
            let factor = min(bounds.width / max(source.width, 1), bounds.height / max(source.height, 1))
            let drawSize = CGSize(width: source.width * factor, height: source.height * factor)
            drawRect = CGRect(x: (bounds.width - drawSize.width) / 2,
                              y: (bounds.height - drawSize.height) / 2,
                              width: drawSize.width, height: drawSize.height)
        }
        drawBitmap(payload, in: drawRect)
    }

    private func drawBitmap(_ cgImage: CGImage, in drawRect: CGRect) {
        let scale = window?.backingScaleFactor ?? 2
        guard let context = CGContext(data: nil,
                                      width: Int(bounds.width * scale),
                                      height: Int(bounds.height * scale),
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        context.scaleBy(x: scale, y: scale)
        context.interpolationQuality = .high
        context.draw(cgImage, in: drawRect)
        guard let output = context.makeImage() else { return }
        NSImage(cgImage: output, size: bounds.size).draw(in: bounds)
    }
}
