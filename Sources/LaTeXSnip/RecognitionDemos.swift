import AppKit

/// One recognition behavior's before/after example, shown inside the settings
/// window so a switch can be understood without reading the README. Every pair
/// comes from a measured run (README: 굵은 글씨 복구 / 악센트 / 중첩 분수 /
/// 첨자 재읽기 / 2배 확대 / 교차 확인 / 워밍업 절).
public struct RecognitionDemo {
    public struct Cell {
        public let latex: String?
        public let text: String?
        public let note: String

        public init(latex: String? = nil, text: String? = nil, note: String) {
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
            off: Cell(latex: #"\frac{a}{\frac{b}{c}} = \frac{c}{d}"#,
                      note: "한 번만 읽어 없는 등식을 지어냄"),
            on: Cell(latex: #"\frac{\frac{a}{b}}{\frac{c}{d}}"#,
                     note: "두 번째 읽기가 달라 경고를 띄움")),
        RecognitionDemo(
            key: "scale",
            off: Cell(latex: #"\sum_{\mathbf{j}, \mathbf{j}}"#,
                      note: "작은 ∀j 를 잃음 (3회 중 3회)"),
            on: Cell(latex: #"\sum_{\forall j}"#,
                     note: "∀j 복원 (3회 중 3회)")),
        RecognitionDemo(
            key: "nest",
            off: Cell(latex: #"T_{i j}^{k l}"#, note: "중첩 깊이를 잃음"),
            on: Cell(latex: #"T_{ij}^{k^{l}}"#, note: "첨자 블록을 다시 읽어 복구")),
        RecognitionDemo(
            key: "frac",
            off: Cell(latex: #"\frac{a}{\frac{b}{c}} = \frac{d}{c}"#, note: "막대를 잘못 묶음"),
            on: Cell(latex: #"\frac{\frac{a}{b}}{\frac{c}{d}}"#, note: "그림에서 다시 조립")),
        RecognitionDemo(
            key: "bold",
            off: Cell(latex: #"\mathbf{A}\mathbf{x} = \lambda x"#, note: "굵기를 일부 잃음 (0/10 → 10/10)"),
            on: Cell(latex: #"\mathbf{A}\mathbf{x} = \lambda\mathbf{x}"#, note: "획 두께로 판정해 복구")),
        RecognitionDemo(
            key: "accent",
            off: Cell(latex: #"\hat{\mathbf{\dot{y}}}"#, note: "그림에 없는 점을 붙임"),
            on: Cell(latex: #"\hat{\mathbf{y}}"#, note: "악센트 수를 대조해 제거")),
        RecognitionDemo(
            key: "warmup",
            off: Cell(text: "첫 캡처 2.4 s", note: "모델을 그때 처음 올림"),
            on: Cell(text: "첫 캡처 1.3 s", note: "시작할 때 미리 올려 둠")),
    ]
}

/// Two side-by-side example cells; the one matching the switch's current state
/// is highlighted, the other fades back.
public final class BrandDemoStrip: NSView {

    private let offCell: BrandDemoCell
    private let onCell: BrandDemoCell
    private let current: RecognitionDemo

    public init(demo: RecognitionDemo) {
        offCell = BrandDemoCell(title: "끔", cell: demo.off)
        onCell = BrandDemoCell(title: "켬", cell: demo.on)
        current = demo
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        let stack = NSStackView(views: [offCell, onCell])
        stack.orientation = .horizontal
        stack.alignment = .top
        stack.distribution = .fillEqually
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        set(active: true)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    public func set(active isOn: Bool) {
        offCell.alphaValue = isOn ? 0.38 : 1
        onCell.alphaValue = isOn ? 1 : 0.38
        offCell.setHighlighted(!isOn)
        onCell.setHighlighted(isOn)
    }

    public var demoKey: String { current.key }
}

final class BrandDemoCell: NSView {

    private let titleLabel: NSTextField
    private let noteLabel: NSTextField
    private let badge = NSView()
    private var border = NSColor.clear

    init(title: String, cell: RecognitionDemo.Cell) {
        titleLabel = NSTextField(labelWithString: title)
        noteLabel = NSTextField(labelWithString: cell.note)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = Brand.Metric.controlRadius
        layer?.backgroundColor = Brand.surface.cgColor
        layer?.borderWidth = 1
        layer?.borderColor = Brand.stroke.cgColor

        titleLabel.font = Brand.Font.caption(10)
        titleLabel.textColor = Brand.textFaint
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        noteLabel.font = Brand.Font.caption(10)
        noteLabel.textColor = Brand.textFaint
        noteLabel.lineBreakMode = .byTruncatingTail
        noteLabel.translatesAutoresizingMaskIntoConstraints = false

        addSubview(titleLabel)
        addSubview(noteLabel)

        var contentBottom = titleLabel.bottomAnchor
        if let latex = cell.latex {
            // The sample sits on a white "paper" chip, like the crop it came from.
            let paper = NSView()
            paper.wantsLayer = true
            paper.layer?.cornerRadius = 6
            paper.layer?.backgroundColor = NSColor.white.cgColor
            paper.translatesAutoresizingMaskIntoConstraints = false
            let imageView = NSImageView()
            imageView.image = BrandDemoCell.render(latex)
            imageView.imageScaling = .scaleProportionallyDown
            imageView.translatesAutoresizingMaskIntoConstraints = false
            paper.addSubview(imageView)
            addSubview(paper)
            NSLayoutConstraint.activate([
                paper.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
                paper.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 4),
                paper.heightAnchor.constraint(equalToConstant: 52),
                imageView.leadingAnchor.constraint(equalTo: paper.leadingAnchor, constant: 8),
                imageView.trailingAnchor.constraint(equalTo: paper.trailingAnchor, constant: -8),
                imageView.topAnchor.constraint(equalTo: paper.topAnchor, constant: 6),
                imageView.bottomAnchor.constraint(equalTo: paper.bottomAnchor, constant: -6),
            ])
            contentBottom = paper.bottomAnchor
        } else if let text = cell.text {
            let label = NSTextField(labelWithString: text)
            label.font = Brand.Font.mono(13)
            label.textColor = Brand.text
            label.translatesAutoresizingMaskIntoConstraints = false
            addSubview(label)
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
                label.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 4),
            ])
            contentBottom = label.bottomAnchor
        }

        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            noteLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            noteLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            noteLabel.topAnchor.constraint(equalTo: contentBottom, constant: 4),
            noteLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func setHighlighted(_ highlighted: Bool) {
        border = highlighted ? Brand.accent : Brand.stroke
        layer?.borderColor = border.cgColor
        layer?.backgroundColor = (highlighted ? Brand.accent.withAlphaComponent(0.08) : Brand.surface).cgColor
    }

    static func render(_ latex: String) -> NSImage? {
        let output = MiniLatexRenderer.render(latex, baseSize: 22, maxWidth: 240, scale: 2)
        guard let image = output.image else { return nil }
        // The 2x pixels are kept as points so the sample stays crisp at this size.
        return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    }
}
