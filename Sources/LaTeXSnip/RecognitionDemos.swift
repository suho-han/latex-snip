import AppKit

/// One recognition behavior's before/after example, shown inside the settings
/// window so a switch can be understood without reading the README. Every pair
/// comes from a measured run (README: 굵은 글씨 복구 / 악센트 / 중첩 분수 /
/// 첨자 재읽기 / 2배 확대 / 교차 확인 / 워밍업 절).
public struct RecognitionDemo {
    public struct Cell {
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
    public let off: Cell
    public let on: Cell

    public init(key: String, off: Cell, on: Cell) {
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
            off: Cell(crop: "verify", latex: #"f(\mathbf{x}_{i}, \mathbf{x}_{j}) = e^{\theta(\mathbf{x}_{i})^{T} \phi(\mathbf{x}_{j})}"#,
                      note: "한 번만 읽어 다른 해석이 있었는지 모름"),
            on: Cell(crop: "verify", latex: #"\epsilon^{\theta(\mathbf{x}_{i})^{T}} \phi(\mathbf{x}_{j})"#,
                     note: "반전해서 다시 읽은 결과 — 불일치 경고")),
        RecognitionDemo(
            key: "scale",
            off: Cell(crop: "scale", latex: #"\sum_{\mathbf{j}, \mathbf{j}}"#,
                      note: "작은 ∀j 를 잃음 (3회 중 3회)"),
            on: Cell(crop: "scale", latex: #"\sum_{\forall j}"#,
                     note: "∀j 복원 (3회 중 3회)")),
        RecognitionDemo(
            key: "nest",
            off: Cell(input: #"T_{ij}^{k^{l}}"#, latex: #"T_{i j}^{k l}"#, note: "중첩 깊이를 잃음"),
            on: Cell(input: #"T_{ij}^{k^{l}}"#, latex: #"T_{ij}^{k^{l}}"#, note: "첨자 블록을 다시 읽어 복구")),
        RecognitionDemo(
            key: "frac",
            off: Cell(input: #"\frac{\frac{a}{b}}{\frac{c}{d}}"#, latex: #"\frac{a}{\frac{b}{c}} = \frac{d}{c}"#,
                      note: "막대를 잘못 묶어 없는 등식을 만듦"),
            on: Cell(input: #"\frac{\frac{a}{b}}{\frac{c}{d}}"#, latex: #"\frac{\frac{a}{b}}{\frac{c}{d}}"#,
                     note: "그림에서 다시 조립")),
        RecognitionDemo(
            key: "bold",
            off: Cell(input: #"\mathbf{A}\mathbf{x} = \lambda\mathbf{x}"#, latex: #"\mathbf{A}\mathbf{x} = \lambda x"#,
                      note: "굵기를 일부 잃음 (0/10 → 10/10)"),
            on: Cell(input: #"\mathbf{A}\mathbf{x} = \lambda\mathbf{x}"#, latex: #"\mathbf{A}\mathbf{x} = \lambda\mathbf{x}"#,
                     note: "획 두께로 판정해 복구")),
        RecognitionDemo(
            key: "accent",
            off: Cell(input: #"\hat{\mathbf{y}}"#, latex: #"\hat{\mathbf{\dot{y}}}"#, note: "그림에 없는 점을 붙임"),
            on: Cell(input: #"\hat{\mathbf{y}}"#, latex: #"\hat{\mathbf{y}}"#, note: "악센트 수를 대조해 제거")),
        RecognitionDemo(
            key: "warmup",
            off: Cell(text: "첫 캡처 2.4 s", note: "모델을 그때 처음 올림"),
            on: Cell(text: "첫 캡처 1.3 s", note: "시작할 때 미리 올려 둠")),
    ]

    static func resource(named name: String) -> NSImage? {
        guard let url = Bundle.main.resourceURL?
            .appendingPathComponent("Demos")
            .appendingPathComponent(name + ".png") else { return nil }
        return NSImage(contentsOf: url)
    }
}

/// Two side-by-side example cells. The cell matching the switch state carries
/// a "지금" badge; unless the animation is off, a mint spotlight walks between
/// the two cells so the difference is visible without touching anything.
/// Clicking the strip replays the walk immediately.
public final class BrandDemoStrip: NSView {

    /// Demo harness snapshots must not catch the strip mid-animation.
    public static var ambientEnabled = true

    private let offCell: BrandDemoCell
    private let onCell: BrandDemoCell
    private let hint: NSTextField
    private var timer: Timer?
    private var spotlight = 0
    private var isOn = true
    private var isReplaying = false
    private var fastTicks = 0

    public init(demo: RecognitionDemo) {
        offCell = BrandDemoCell(title: "끔", cell: demo.off)
        onCell = BrandDemoCell(title: "켬", cell: demo.on)
        hint = NSTextField(labelWithString: "클릭하면 다시 재생")
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        hint.font = Brand.Font.caption(10)
        hint.textColor = Brand.textFaint
        hint.translatesAutoresizingMaskIntoConstraints = false

        let stack = NSStackView(views: [offCell, onCell])
        stack.orientation = .horizontal
        stack.alignment = .top
        stack.distribution = .fillEqually
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        addSubview(hint)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            hint.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            hint.topAnchor.constraint(equalTo: stack.bottomAnchor, constant: 4),
            hint.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        set(active: true)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            stopTimer()
        } else {
            startTimer()
        }
    }

    public func set(active isOn: Bool) {
        self.isOn = isOn
        offCell.setCurrent(!isOn)
        onCell.setCurrent(isOn)
        pinToCurrentState()
    }

    private func pinToCurrentState() {
        spotlight = isOn ? 1 : 0
        applySpotlight()
    }

    private func applySpotlight() {
        offCell.setSpotlight(spotlight == 0)
        onCell.setSpotlight(spotlight == 1)
    }

    // MARK: - Animation

    private func startTimer() {
        guard BrandDemoStrip.ambientEnabled, timer == nil else { return }
        let timer = Timer(timeInterval: 2.2, repeats: true) { [weak self] _ in
            self?.tick()
        }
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
            spotlight = fastTicks % 2
            applySpotlight()
            if fastTicks >= 4 {
                isReplaying = false
                pinToCurrentState()
            }
            return
        }
        spotlight = spotlight == 0 ? 1 : 0
        applySpotlight()
    }

    public override func mouseDown(with event: NSEvent) {
        if isReplaying { return }
        // Replay immediately: flip a few times at the timer's pace, then settle
        // back on the state the switch is actually in.
        isReplaying = true
        fastTicks = 0
        stopTimer()
        let timer = Timer(timeInterval: 0.55, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
}

final class BrandDemoCell: NSView {

    private let titleLabel: NSTextField
    private let badge: NSTextField
    private let noteLabel: NSTextField

    init(title: String, cell: RecognitionDemo.Cell) {
        titleLabel = NSTextField(labelWithString: title)
        badge = NSTextField(labelWithString: "지금")
        noteLabel = NSTextField(labelWithString: cell.note)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = Brand.Metric.cardRadius
        layer?.backgroundColor = Brand.surface.cgColor
        layer?.borderWidth = 1
        layer?.borderColor = Brand.stroke.cgColor

        titleLabel.font = Brand.Font.caption(11)
        titleLabel.textColor = Brand.textMuted
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        badge.font = Brand.Font.caption(9)
        badge.textColor = Brand.accentInk
        badge.wantsLayer = true
        badge.layer?.cornerRadius = 7
        badge.layer?.backgroundColor = Brand.accent.cgColor
        badge.alignment = .center
        badge.isHidden = true
        badge.translatesAutoresizingMaskIntoConstraints = false

        noteLabel.font = Brand.Font.caption(10)
        noteLabel.textColor = Brand.textFaint
        noteLabel.lineBreakMode = .byTruncatingTail
        noteLabel.translatesAutoresizingMaskIntoConstraints = false

        addSubview(titleLabel)
        addSubview(badge)
        addSubview(noteLabel)

        let row = NSStackView()
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 8
        row.translatesAutoresizingMaskIntoConstraints = false
        if let name = cell.crop, let crop = RecognitionDemo.resource(named: name) {
            row.addArrangedSubview(BrandDemoCell.paper(crop, height: 44))
        } else if let input = cell.input, let picture = BrandDemoCell.render(input) {
            row.addArrangedSubview(BrandDemoCell.paper(picture, height: 40))
        }
        if let latex = cell.latex, let rendered = BrandDemoCell.render(latex) {
            row.addArrangedSubview(BrandDemoCell.paper(rendered, height: 40))
        } else if let text = cell.text {
            let label = NSTextField(labelWithString: text)
            label.font = Brand.Font.mono(13)
            label.textColor = Brand.text
            row.addArrangedSubview(label)
        }
        row.setHuggingPriority(.defaultLow, for: .horizontal)
        addSubview(row)

        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: 7),
            badge.leadingAnchor.constraint(equalTo: titleLabel.trailingAnchor, constant: 6),
            badge.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
            badge.widthAnchor.constraint(equalToConstant: 30),
            badge.heightAnchor.constraint(equalToConstant: 13),

            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            row.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -10),
            row.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 6),

            noteLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            noteLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            noteLabel.topAnchor.constraint(equalTo: row.bottomAnchor, constant: 6),
            noteLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -7),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Marks the state the switch is actually in.
    func setCurrent(_ current: Bool) {
        badge.isHidden = !current
    }

    func setSpotlight(_ lit: Bool) {
        layer?.borderColor = (lit ? Brand.accentAlpha(0.85) : Brand.stroke).cgColor
        layer?.backgroundColor = (lit ? Brand.accentAlpha(0.07) : Brand.surface).cgColor
    }

    private static func paper(_ image: NSImage, height: CGFloat) -> NSView {
        let container = NSView()
        container.wantsLayer = true
        container.layer?.cornerRadius = 6
        container.layer?.backgroundColor = NSColor.white.cgColor
        container.translatesAutoresizingMaskIntoConstraints = false
        let view = NSImageView()
        view.image = image
        view.imageScaling = .scaleProportionallyDown
        view.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(view)
        let scale = height / max(image.size.height, 1)
        NSLayoutConstraint.activate([
            container.heightAnchor.constraint(equalToConstant: height),
            view.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 5),
            view.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -5),
            view.topAnchor.constraint(equalTo: container.topAnchor, constant: 4),
            view.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -4),
        ])
        // Keep the paper close to the picture's aspect ratio instead of stretching.
        container.widthAnchor.constraint(equalToConstant: min(image.size.width * scale + 10, 260)).isActive = true
        return container
    }

    static func render(_ latex: String) -> NSImage? {
        let output = MiniLatexRenderer.render(latex, baseSize: 20, maxWidth: 230, scale: 2)
        guard let image = output.image else { return nil }
        // The 2x pixels are kept as points so the sample stays crisp at this size.
        return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    }
}
