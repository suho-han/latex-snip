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

    public init(key: String, off: State, on: State) {
        self.key = key
        self.off = off
        self.on = on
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
            off: State(text: "첫 캡처 2.4 s", note: "모델을 그때 처음 올림"),
            on: State(text: "첫 캡처 1.3 s", note: "시작할 때 미리 올려 둠")),
    ]

    static func resource(named name: String) -> NSImage? {
        guard let url = Bundle.main.resourceURL?
            .appendingPathComponent("Demos")
            .appendingPathComponent(name + ".png") else { return nil }
        return NSImage(contentsOf: url)
    }
}

/// A single card per switch: the picture on the left, an arrow, and the result
/// the recogniser produced on the right. OFF and ON are not two panels — the
/// one card swaps its result and label between the two states, so what changes
/// stays in place. The walk runs by itself and replays on click.
public final class BrandDemoStrip: NSView {

    /// Demo harness snapshots must not catch the card mid-swap.
    public static var ambientEnabled = true

    private let demo: RecognitionDemo
    private let stateChip = NSTextField(labelWithString: "끔")
    private let noteLabel = NSTextField(labelWithString: "")
    private let hint = NSTextField(labelWithString: "클릭하면 다시 재생")
    private let pictureView = NSImageView()
    private let resultView = NSImageView()
    private let resultText = NSTextField(labelWithString: "")
    private var offResult: NSImage?
    private var onResult: NSImage?
    private var timer: Timer?
    private var showsOn = true
    private var isReplaying = false
    private var fastTicks = 0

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

        let arrow = NSTextField(labelWithString: "\u{2192}")
        arrow.font = .systemFont(ofSize: 15, weight: .semibold)
        arrow.textColor = Brand.textFaint
        arrow.translatesAutoresizingMaskIntoConstraints = false

        // Left: the picture (real paper crop, or the input formula rendered).
        // Left picture: a real paper crop when one exists, otherwise the input
        // formula rendered. Built step by step; chaining this many optionals in
        // one expression makes the type checker give up.
        var picture: NSImage?
        if let name = demo.on.crop { picture = RecognitionDemo.resource(named: name) }
        if picture == nil, let name = demo.off.crop { picture = RecognitionDemo.resource(named: name) }
        if picture == nil, let input = demo.on.input { picture = BrandDemoStrip.render(input) }
        if picture == nil, let input = demo.off.input { picture = BrandDemoStrip.render(input) }
        pictureView.image = picture
        pictureView.imageScaling = .scaleProportionallyDown
        pictureView.translatesAutoresizingMaskIntoConstraints = false

        // Right: the result of whichever state is showing.
        offResult = demo.off.latex.flatMap { BrandDemoStrip.render($0) }
        onResult = demo.on.latex.flatMap { BrandDemoStrip.render($0) }
        resultView.imageScaling = .scaleProportionallyDown
        resultView.translatesAutoresizingMaskIntoConstraints = false

        resultText.font = Brand.Font.mono(13)
        resultText.textColor = Brand.text
        resultText.isHidden = true
        resultText.translatesAutoresizingMaskIntoConstraints = false

        let picturePaper = BrandDemoStrip.paper(containing: pictureView, height: 46)
        let resultPaper = BrandDemoStrip.paper(containing: resultView, height: 42)
        addSubview(stateChip)
        addSubview(noteLabel)
        addSubview(picturePaper)
        addSubview(arrow)
        addSubview(resultPaper)
        addSubview(resultText)
        addSubview(hint)

        NSLayoutConstraint.activate([
            stateChip.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            stateChip.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            stateChip.widthAnchor.constraint(equalToConstant: 30),
            stateChip.heightAnchor.constraint(equalToConstant: 15),

            picturePaper.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            picturePaper.topAnchor.constraint(equalTo: stateChip.bottomAnchor, constant: 8),

            arrow.leadingAnchor.constraint(equalTo: picturePaper.trailingAnchor, constant: 12),
            arrow.centerYAnchor.constraint(equalTo: picturePaper.centerYAnchor),

            resultPaper.leadingAnchor.constraint(equalTo: arrow.trailingAnchor, constant: 12),
            resultPaper.centerYAnchor.constraint(equalTo: picturePaper.centerYAnchor),
            resultPaper.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -12),

            resultText.leadingAnchor.constraint(equalTo: resultPaper.leadingAnchor, constant: 12),
            resultText.centerYAnchor.constraint(equalTo: resultPaper.centerYAnchor),

            noteLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            noteLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            noteLabel.topAnchor.constraint(equalTo: picturePaper.bottomAnchor, constant: 8),

            hint.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            hint.topAnchor.constraint(equalTo: noteLabel.bottomAnchor, constant: 5),
            hint.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -9),
        ])
        set(active: true)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { stopTimer() } else { startTimer() }
    }

    /// Snaps the card to the state the switch is actually in.
    public func set(active isOn: Bool) {
        showsOn = isOn
        apply(showsOn: isOn)
    }

    private func apply(showsOn isOn: Bool) {
        let state = isOn ? demo.on : demo.off
        stateChip.stringValue = isOn ? "켬" : "끔"
        stateChip.textColor = isOn ? Brand.accentInk : Brand.textMuted
        stateChip.layer?.backgroundColor = (isOn ? Brand.accent : Brand.strokeStrong).cgColor
        noteLabel.stringValue = state.note
        if let latex = state.latex {
            resultView.image = isOn ? onResult : offResult
            resultView.isHidden = false
            resultText.isHidden = true
            _ = latex
        } else {
            resultView.isHidden = true
            resultText.isHidden = false
            resultText.stringValue = state.text ?? ""
        }
    }

    // MARK: - Animation

    private func startTimer() {
        guard BrandDemoStrip.ambientEnabled, timer == nil else { return }
        let timer = Timer(timeInterval: 2.4, repeats: true) { [weak self] _ in self?.tick() }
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
            apply(showsOn: showsOn)
            if fastTicks >= 4 {
                isReplaying = false
                restartAmbient()
            }
            return
        }
        showsOn.toggle()
        apply(showsOn: showsOn)
    }

    private func restartAmbient() {
        stopTimer()
        startTimer()
    }

    public override func mouseDown(with event: NSEvent) {
        guard !isReplaying else { return }
        isReplaying = true
        fastTicks = 0
        stopTimer()
        let timer = Timer(timeInterval: 0.7, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    // MARK: - Pieces

    private static func paper(containing view: NSView, height: CGFloat) -> NSView {
        let container = NSView()
        container.wantsLayer = true
        container.layer?.cornerRadius = 6
        container.layer?.backgroundColor = NSColor.white.cgColor
        container.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(view)
        NSLayoutConstraint.activate([
            container.heightAnchor.constraint(equalToConstant: height),
            view.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 6),
            view.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -6),
            view.topAnchor.constraint(equalTo: container.topAnchor, constant: 5),
            view.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -5),
        ])
        if let image = (view as? NSImageView)?.image {
            let scale = height / max(image.size.height, 1)
            container.widthAnchor.constraint(equalToConstant: min(image.size.width * scale + 12, 320)).isActive = true
        } else {
            container.widthAnchor.constraint(greaterThanOrEqualToConstant: 120).isActive = true
        }
        return container
    }

    static func render(_ latex: String) -> NSImage? {
        let output = MiniLatexRenderer.render(latex, baseSize: 20, maxWidth: 240, scale: 2)
        guard let image = output.image else { return nil }
        // The 2x pixels are kept as points so the sample stays crisp at this size.
        return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    }
}
