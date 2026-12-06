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
        guard let url = Bundle.main.resourceURL?
            .appendingPathComponent("Demos")
            .appendingPathComponent(name + ".png") else { return nil }
        return NSImage(contentsOf: url)
    }
}

/// A single card per switch: one big output — the formula the recogniser
/// returned — with no input picture. OFF and ON are not two panels: the same
/// card swaps its result and label, and the text slides in when it changes.
/// The walk runs by itself and replays on click.
public final class BrandDemoStrip: NSView {

    /// Demo harness snapshots must not catch the card mid-swap.
    public static var ambientEnabled = true

    private let demo: RecognitionDemo
    private let stateChip = NSTextField(labelWithString: "끔")
    private let noteLabel = NSTextField(labelWithString: "")
    private let hint = NSTextField(labelWithString: "클릭하면 다시 재생")
    private let verdict = NSTextField(labelWithString: "\u{2715}")
    private let stage = NSView()
    private let inputPaper = NSView()
    private let inputView = NSImageView()
    private let offPaper = NSView()
    private let onPaper = NSView()
    private let offImage = NSImageView()
    private let onImage = NSImageView()
    private let offText = NSTextField(labelWithString: "")
    private let onText = NSTextField(labelWithString: "")
    private var timer: Timer?
    private var showsOn = true
    private var isReplaying = false
    private var fastTicks = 0
    private var slideTimer: Timer?
    private var slideStep = 0
    private var slideFrom: NSView?
    private var slideTo: NSView?

    /// Steps of the slide (36 ms each) — a timer-driven animation instead of a
    /// Core Animation one, so the motion is part of the view state itself and
    /// a screenshot taken mid-transition shows what a person would see.
    private static let slideSteps = 10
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

        // Off reads as a red cross, on as a green check — at the top right.
        verdict.font = .systemFont(ofSize: 15, weight: .bold)
        verdict.textColor = Brand.danger
        verdict.alignment = .right
        verdict.translatesAutoresizingMaskIntoConstraints = false

        stage.translatesAutoresizingMaskIntoConstraints = false
        stage.wantsLayer = true
        stage.layer?.masksToBounds = true

        // Left half: the picture the recogniser worked on.
        inputPaper.wantsLayer = true
        inputPaper.layer?.cornerRadius = 8
        inputPaper.layer?.backgroundColor = NSColor.white.cgColor
        inputPaper.translatesAutoresizingMaskIntoConstraints = false
        inputView.imageScaling = .scaleProportionallyDown
        inputView.translatesAutoresizingMaskIntoConstraints = false
        inputPaper.addSubview(inputView)
        NSLayoutConstraint.activate([
            inputView.leadingAnchor.constraint(equalTo: inputPaper.leadingAnchor, constant: 10),
            inputView.trailingAnchor.constraint(equalTo: inputPaper.trailingAnchor, constant: -10),
            inputView.topAnchor.constraint(equalTo: inputPaper.topAnchor, constant: 8),
            inputView.bottomAnchor.constraint(equalTo: inputPaper.bottomAnchor, constant: -8),
        ])

        // Left picture: a real paper crop when one exists, otherwise the input
        // formula rendered. Built step by step; chaining this many optionals in
        // one expression makes the type checker give up.
        var picture: NSImage?
        if let name = demo.on.crop { picture = RecognitionDemo.resource(named: name) }
        if picture == nil, let name = demo.off.crop { picture = RecognitionDemo.resource(named: name) }
        if picture == nil, let input = demo.on.input { picture = BrandDemoStrip.render(input, baseSize: 26, maxWidth: 300) }
        if picture == nil, let input = demo.off.input { picture = BrandDemoStrip.render(input, baseSize: 26, maxWidth: 300) }
        inputView.image = picture
        inputPaper.isHidden = picture == nil

        build(paper: offPaper, image: offImage, text: offText, state: demo.off)
        build(paper: onPaper, image: onImage, text: onText, state: demo.on)

        addSubview(stateChip)
        addSubview(verdict)
        addSubview(inputPaper)
        addSubview(stage)
        addSubview(noteLabel)
        addSubview(hint)

        if demo.staticText != nil {
            // Timing-only card: no state chip, no split, no animation.
            for constraint in splitConstraints { constraint.isActive = false }
            fullWidthConstraint?.priority = .required
            inputPaper.isHidden = true
            stateChip.isHidden = true
            verdict.isHidden = true
            stage.topAnchor.constraint(equalTo: topAnchor, constant: 11).isActive = true
            noteLabel.font = Brand.Font.caption(11)
            hint.isHidden = true
        }

        // The split is the default; a timing-only card hides the left half and
        // lets the stage take the full width.
        let halfWidth = inputPaper.widthAnchor.constraint(equalTo: stage.widthAnchor)
        let stageAfterInput = stage.leadingAnchor.constraint(equalTo: inputPaper.trailingAnchor, constant: 12)
        let stageFullWidth = stage.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14)
        stageFullWidth.priority = .defaultLow
        splitConstraints = [halfWidth, stageAfterInput]
        fullWidthConstraint = stageFullWidth

        NSLayoutConstraint.activate([
            stateChip.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            stateChip.topAnchor.constraint(equalTo: topAnchor, constant: 11),
            stateChip.widthAnchor.constraint(equalToConstant: 30),
            stateChip.heightAnchor.constraint(equalToConstant: 15),

            verdict.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            verdict.centerYAnchor.constraint(equalTo: stateChip.centerYAnchor),
            verdict.widthAnchor.constraint(equalToConstant: 22),

            inputPaper.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            inputPaper.topAnchor.constraint(equalTo: stateChip.bottomAnchor, constant: 9),
            inputPaper.heightAnchor.constraint(equalToConstant: 96),
            halfWidth,
            stageAfterInput,
            stageFullWidth,

            stage.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            stage.topAnchor.constraint(equalTo: inputPaper.topAnchor),
            stage.heightAnchor.constraint(equalTo: inputPaper.heightAnchor),

            noteLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            noteLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            noteLabel.topAnchor.constraint(equalTo: inputPaper.bottomAnchor, constant: 8),

            hint.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            hint.topAnchor.constraint(equalTo: noteLabel.bottomAnchor, constant: 4),
            hint.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),
        ])
        set(active: true)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    public override func layout() {
        super.layout()
        let size = stage.bounds.size
        guard size.width > 1 else { return }
        for paper in [offPaper, onPaper] {
            var frame = paper.frame
            frame.size = size
            paper.frame = frame
            // The papers start life with a zero frame, so their contents are
            // sized here rather than once in build().
            for sub in paper.subviews {
                sub.frame = paper.bounds.insetBy(dx: 12, dy: 8)
            }
        }
    }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { stopTimer() } else { startTimer() }
    }

    // MARK: - Content

    private func build(paper: NSView, image: NSImageView, text: NSTextField, state: RecognitionDemo.State) {
        paper.wantsLayer = true
        paper.layer?.cornerRadius = 8
        paper.layer?.backgroundColor = NSColor.white.cgColor
        paper.autoresizingMask = [.width, .height]
        paper.frame = stage.bounds
        paper.alphaValue = 0

        image.imageScaling = .scaleProportionallyDown
        image.autoresizingMask = [.width, .height]
        image.frame = paper.bounds.insetBy(dx: 10, dy: 8)

        text.font = Brand.Font.mono(18)
        text.textColor = NSColor.black
        text.alignment = .center
        text.autoresizingMask = [.width, .height]
        text.frame = paper.bounds.insetBy(dx: 12, dy: 12)
        text.isHidden = true

        if let latex = state.latex, let rendered = BrandDemoStrip.render(latex) {
            image.image = rendered
        } else {
            image.isHidden = true
            text.isHidden = false
            text.stringValue = state.text ?? ""
        }
        paper.addSubview(image)
        paper.addSubview(text)
        stage.addSubview(paper)
    }

    /// Snaps the card to the state the switch is actually in (no animation).
    public func set(active isOn: Bool) {
        showsOn = isOn
        offPaper.alphaValue = isOn ? 0 : 1
        onPaper.alphaValue = isOn ? 1 : 0
        offPaper.frame = stage.bounds
        onPaper.frame = stage.bounds
        applyChrome(isOn: isOn)
    }

    private func applyChrome(isOn: Bool) {
        let state = isOn ? demo.on : demo.off
        stateChip.stringValue = isOn ? "켬" : "끔"
        stateChip.textColor = isOn ? Brand.accentInk : Brand.textMuted
        stateChip.layer?.backgroundColor = (isOn ? Brand.accent : Brand.strokeStrong).cgColor
        verdict.stringValue = isOn ? "\u{2713}" : "\u{2715}"
        verdict.textColor = isOn ? Brand.accent : Brand.danger
        noteLabel.stringValue = state.note
    }

    /// Moves the text: the incoming result slides up into place while the old
    /// one rises out and fades.
    private func transition(to isOn: Bool, animated: Bool) {
        let incoming = isOn ? onPaper : offPaper
        let outgoing = isOn ? offPaper : onPaper
        applyChrome(isOn: isOn)
        slideTimer?.invalidate()
        slideTimer = nil
        guard animated, window != nil else {
            outgoing.alphaValue = 0
            incoming.alphaValue = 1
            incoming.frame = stage.bounds
            return
        }
        let bounds = stage.bounds
        incoming.frame = bounds.offsetBy(dx: 0, dy: -14)
        incoming.alphaValue = 0
        slideFrom = outgoing
        slideTo = incoming
        slideStep = 0
        let timer = Timer(timeInterval: 0.036, repeats: true) { [weak self] _ in self?.stepSlide() }
        RunLoop.main.add(timer, forMode: .common)
        slideTimer = timer
    }

    private func stepSlide() {
        guard let incoming = slideTo, let outgoing = slideFrom else {
            slideTimer?.invalidate()
            slideTimer = nil
            return
        }
        slideStep += 1
        let raw = min(1, Double(slideStep) / Double(BrandDemoStrip.slideSteps))
        // ease-in-out
        let t = CGFloat(raw < 0.5 ? 2 * raw * raw : 1 - pow(-2 * raw + 2, 2) / 2)
        let bounds = stage.bounds
        incoming.alphaValue = t
        incoming.frame = bounds.offsetBy(dx: 0, dy: -14 * (1 - t))
        outgoing.alphaValue = 1 - t
        outgoing.frame = bounds.offsetBy(dx: 0, dy: 14 * t)
        if slideStep >= BrandDemoStrip.slideSteps {
            slideTimer?.invalidate()
            slideTimer = nil
            incoming.frame = bounds
            incoming.alphaValue = 1
            outgoing.alphaValue = 0
            outgoing.frame = bounds
            slideFrom = nil
            slideTo = nil
        }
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
