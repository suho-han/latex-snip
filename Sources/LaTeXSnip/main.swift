import Foundation
import AppKit

// MARK: - small async bridge for a synchronous CLI entry point

func runBlocking<T>(_ body: @escaping () async throws -> T) -> Result<T, Error> {
    let semaphore = DispatchSemaphore(value: 0)
    var result: Result<T, Error>?
    Task.detached {
        do { result = .success(try await body()) }
        catch { result = .failure(error) }
        semaphore.signal()
    }
    semaphore.wait()
    return result ?? .failure(RecognizerError.failed("알 수 없는 오류"))
}

func debugString(_ latex: String, _ image: CGImage) -> String {
    BoldWrap.debug(latex: latex, around: image)
}

func printOut(_ string: String) {
    FileHandle.standardOutput.write(Data(string.utf8))
    if !string.hasSuffix("\n") { printOut("\n") }
}

func printErr(_ string: String) {
    FileHandle.standardError.write(Data((string + "\n").utf8))
}

func findScrollView(in view: NSView) -> NSScrollView? {
    if let scroll = view as? NSScrollView { return scroll }
    for subview in view.subviews {
        if let found = findScrollView(in: subview) { return found }
    }
    return nil
}

/// Renders a view to a PNG. Used by the demo modes so the custom surfaces can
/// be reviewed as images without needing screen-recording permission.
func writeViewSnapshot(_ view: NSView, to path: String) -> Bool {
    guard view.bounds.width > 0, view.bounds.height > 0,
          let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return false }
    view.cacheDisplay(in: view.bounds, to: rep)
    guard let data = rep.representation(using: .png, properties: [:]) else { return false }
    return (try? data.write(to: URL(fileURLWithPath: path))) != nil
}

let usage = """
LaTeXSnip — 화면의 수식을 LaTeX로 바꿔 클립보드에 복사합니다.

사용법:
  LaTeXSnip                      메뉴 막대 앱으로 실행 (단축키 ⌘⇧X, 설정에서 변경 가능)
  LaTeXSnip --recognize <png>    이미지 파일을 LaTeX로 변환해 표준출력 (--copy 로 클립보드 복사)
  LaTeXSnip --capture <png>      화면을 캡처해 PNG로 저장 (--display <id>)
  LaTeXSnip --backend <name> [--prompt "…"]     applemodel | pix2text | codex | openai (일회성 override, 기본은 applemodel)
  LaTeXSnip --no-fix           근호 범위 자동 교정 끄기 (이 실행에만)
  LaTeXSnip --no-upright-fix   \\mathrm 복구 끄기 (이 실행에만)
  LaTeXSnip --no-verify        두 번째 읽기(교차 확인) 끄기 (이 실행에만)
  LaTeXSnip --no-bold-fix      획 두께로 굵은 글씨 복구 끄기 (이 실행에만)
  LaTeXSnip --no-accent-fix    그림에 없는 악센트 제거 끄기 (이 실행에만)
  LaTeXSnip --no-delim-fix     그림에 없는 세로 막대(`\\left|…\\right|`) 제거 끄기
  LaTeXSnip --no-style-fix     읽기에서 잃은 \\mathcal·\\mathbb 스타일 복구 끄기 (이 실행에만)
  LaTeXSnip --frac-fix --tail-fix --nest-fix   각 교정 켜기 (기본값은 모두 켜짐)
  LaTeXSnip --scale <n>        읽기 전에 크롭을 n배 확대 (기본 2, 이 실행에만)
  LaTeXSnip --deadline <초>     모델 응답 데드라인 (기본 15초)
  LaTeXSnip --warmup           첫 호출(콜드)과 두 번째(웜) 시간 비교
  LaTeXSnip --no-warmup        이 실행에서 모델 미리 데우기 끄기
  LaTeXSnip --show-alt         두 번째 읽기를 일치할 때도 출력 (진단용)
  LaTeXSnip --ink-stats <png>  글리프별 잉크 두께 진단 (굵기 판정용)
  LaTeXSnip --bold-stats <png> [--latex "…"]  밴드 글리프의 굵기 지표와 bold 판정
  LaTeXSnip --accent-stats <png> [--latex "…"]  잉크 성분·악센트 표시 후보·복원 결과
  LaTeXSnip --upright-stats <png>  분수 분자·분모 글자의 기울기 진단 (\\mathrm 판정용)
  LaTeXSnip --radical-stats <png>  근호 막대 후보와 길이 진단
  LaTeXSnip --style-stats <png> [--latex "…"]   글리프 스타일 판정 진단 (\\mathcal·\\mathbb)
  LaTeXSnip --bold-debug <png>     굵기 복구 판정 과정을 출력
  LaTeXSnip --sanitize <latex>     모델 출력 정리기만 따로 실행
  LaTeXSnip --simulate-snip <screen> --rect x,y,w,h   앱과 같은 파이프라인으로 캡처 흉내
  LaTeXSnip --compose-screen <formula.png> <out.png> [--canvas WxH] [--place x,y]  캡처 테스트용 화면 합성
  LaTeXSnip --demo-overlay <formula.png> [--timeout 초]  선택 오버레이 스모크 테스트
  LaTeXSnip --demo-ui                                액션 바·미리보기 스모크 테스트
  LaTeXSnip --demo-list --snapshot <png>             여러 수식 목록을 PNG 로 저장 (--finished)
  LaTeXSnip --demo-menu --snapshot <png>             메뉴 패널을 PNG 로 저장 (--submenu)
  LaTeXSnip --demo-settings --snapshot <png>         설정 창을 PNG 로 저장 (--advanced · --scroll-bottom · --focus <동작> · --notes-file <md> · --engine <name>)
  LaTeXSnip --demo-first-run --snapshot <png>        첫 실행 안내 창을 PNG 로 저장 (--trusted)
  LaTeXSnip --demo-permission-help --snapshot <png>  권한 도우미 창을 PNG 로 저장
  LaTeXSnip --render <out.png> --latex "<latex>"     미리보기 렌더러
  LaTeXSnip --recognize <png> [--scale N]            한 장만 인식해 LaTeX 출력
  LaTeXSnip --upscale <png> [--scale N] [--out p]    모델에 보낼 확대본만 저장 (데모용)
  LaTeXSnip --backends         이 빌드가 제공하는 엔진 목록
  LaTeXSnip --download-model   Pix2Text MFR 1.5 모델 내려받기 (설치되면 exit 0)
  LaTeXSnip --update-check     공개 릴리스 피드에 새 버전이 있는지 확인 (--json: 기계용 출력)
  LaTeXSnip --update-apply     릴리스 zip 내려받기 → 서명·버전 검증 → 설치 → 재실행
  LaTeXSnip --release-feed <url>  업데이트 확인에 쓸 피드 (파일 경로나 http 주소)
  LaTeXSnip --install-dir <dir>   --update-apply 가 설치할 상위 폴더 (기본 /Applications)
  LaTeXSnip --relaunch            설치 후 앱을 다시 실행 (--install-dir 를 쓸 때 기본 꺼짐)
  LaTeXSnip --permission       서명(requirement)·화면 기록 권한 상태 진단
  LaTeXSnip --selftest         내장 셀프테스트 (exit 0/1)
  LaTeXSnip --version
  LaTeXSnip --help

환경 변수:
  LATEXSNIP_MODEL_DIR          Pix2Text 모델 폴더 바꾸기
"""

func value(for flag: String, in args: [String]) -> String? {
    guard let index = args.firstIndex(of: flag), index + 1 < args.count else { return nil }
    return args[index + 1]
}

/// Every value of a repeatable flag: --set scale=off --set verify=off
func values(for flag: String, in args: [String]) -> [String] {
    var found: [String] = []
    for (index, argument) in args.enumerated() where argument == flag && index + 1 < args.count {
        found.append(args[index + 1])
    }
    return found
}

let arguments = Array(CommandLine.arguments.dropFirst())
let settings = SettingsStore.shared

if arguments.contains("--help") || arguments.contains("-h") {
    printOut(usage)
    exit(0)
}

if arguments.contains("--version") {
    printOut("LaTeXSnip \(RecognizerBackend.version)")
    exit(0)
}

if let backendName = value(for: "--backend", in: arguments) {
    guard let backend = RecognizerBackend(rawValue: backendName) else {
        let names = RecognizerBackend.allCases.map { $0.rawValue }.joined(separator: " | ")
        printErr("알 수 없는 백엔드: \(backendName) (사용 가능: \(names))")
        exit(2)
    }
    SettingsStore.Overrides.backend = backend
}

if let prompt = value(for: "--prompt", in: arguments) {
    SettingsStore.Overrides.prompt = prompt
}

if let feedURL = value(for: "--release-feed", in: arguments) {
    SettingsStore.Overrides.updateFeedURL = feedURL
}

if let installDir = value(for: "--install-dir", in: arguments) {
    SettingsStore.Overrides.updateInstallDir = installDir
}

if arguments.contains("--no-fix") {
    SettingsStore.Overrides.radicalFix = false
}

if arguments.contains("--no-verify") {
    SettingsStore.Overrides.verifyRead = false
}

if let scale = value(for: "--scale", in: arguments), let factor = Int(scale) {
    SettingsStore.Overrides.scale = factor
}

if arguments.contains("--tail-fix") {
    SettingsStore.Overrides.tailFix = true
}

if arguments.contains("--nest-fix") {
    SettingsStore.Overrides.nestFix = true
}

if arguments.contains("--frac-fix") {
    SettingsStore.Overrides.fracFix = true
}

if let deadline = value(for: "--deadline", in: arguments), let seconds = Double(deadline) {
    SettingsStore.Overrides.modelTimeout = seconds
}

if let debugPath = value(for: "--bold-debug", in: arguments) {
    guard let image = NSImage(contentsOfFile: debugPath)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
        printErr("이미지를 열 수 없습니다: \(debugPath)")
        exit(2)
    }
    guard let png = try? ImageTools.png(image) else { exit(2) }
    let recognizer = RecognizerFactory.make(settings: SettingsStore.shared)
    let result = runBlocking { try await SnipPipeline.transcribe(png: png, image: image, recognizer: recognizer) }
    if case .success(let transcription) = result {
        printOut("first read: " + transcription.latex)
        printOut(debugString(transcription.latex, image))
    } else {
        printErr("인식 실패")
    }
    exit(0)
}

if let statsPath = value(for: "--ink-stats", in: arguments) {
    guard let image = NSImage(contentsOfFile: statsPath)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
        printErr("이미지를 열 수 없습니다: \(statsPath)")
        exit(2)
    }
    printOut(BoldInk.report(image))
    exit(0)
}

if let radicalPath = value(for: "--radical-stats", in: arguments) {
    guard let image = NSImage(contentsOfFile: radicalPath)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
        printErr("이미지를 열 수 없습니다: \(radicalPath)")
        exit(2)
    }
    let bars = RadicalDetector.bars(in: image)
    let summary = bars.map { "x\($0.x0)...\($0.x1) y\($0.y0) len\($0.length)" }.joined(separator: " | ")
    printOut("bars=\(bars.count) \(summary)")
    exit(0)
}

if let uprightPath = value(for: "--upright-stats", in: arguments) {
    guard let image = NSImage(contentsOfFile: uprightPath)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
        printErr("이미지를 열 수 없습니다: \(uprightPath)")
        exit(2)
    }
    printOut(UprightInk.report(image))
    exit(0)
}

if let boldPath = value(for: "--bold-stats", in: arguments) {
    guard let image = NSImage(contentsOfFile: boldPath)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
        printErr("이미지를 열 수 없습니다: \(boldPath)")
        exit(2)
    }
    printOut(BoldWrap.report(latex: value(for: "--latex", in: arguments) ?? "", around: image))
    exit(0)
}

if let accentPath = value(for: "--accent-stats", in: arguments) {
    guard let image = NSImage(contentsOfFile: accentPath)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
        printErr("이미지를 열 수 없습니다: \(accentPath)")
        exit(2)
    }
    let latex = value(for: "--latex", in: arguments) ?? ""
    var lines: [String] = []
    if let components = AccentAdd.components(of: image) {
        lines.append("components=\(components.count)")
        for component in components.sorted(by: { $0.y0 < $1.y0 }) {
            let shape = AccentAdd.shape(of: component)
            lines.append("  \(component.x0)...\(component.x1) y\(component.y0)...\(component.y1) "
                         + "w=\(component.width) h=\(component.height) "
                         + "density=\(String(format: "%.2f", component.density)) "
                         + "shape=\(shape?.rawValue ?? "-")")
        }
        if let marks = AccentAdd.marks(in: components) {
            lines.append("marks=\(marks.count) " + marks.map { "\($0.1.rawValue)@\($0.0.x0)" }.joined(separator: " "))
        } else {
            lines.append("marks=nil")
        }
    }
    if let components = AccentAdd.components(of: image) {
        lines.append(contentsOf: AccentAdd.markTrace(components))
    }
    let runList = ImageTools.columnRuns(image)
    lines.append("runs=\(runList.count) " + runList.map { "\($0.x0)...\($0.x1)y\($0.y0)...\($0.y1)" }.joined(separator: " "))
    if !latex.isEmpty {
        let tokens = StyleRepair.visualTokens(latex)
        lines.append("tokens=\(tokens?.count.description ?? "nil")")
        lines.append("added=\(AccentAdd.apply(latex: latex, around: image) ?? "-")")
    }
    printOut(lines.joined(separator: "\n"))
    exit(0)
}

if let stylePath = value(for: "--style-stats", in: arguments) {
    guard let image = NSImage(contentsOfFile: stylePath)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
        printErr("이미지를 열 수 없습니다: \(stylePath)")
        exit(2)
    }
    let runs = ImageTools.columnRuns(image)
    var lines = ["blocks=\(runs.count)"]
    if let buffer = ImageInk.inkOnLight(image) {
        var histogram = [Int](repeating: 0, count: 256)
        for value in buffer.pixels { histogram[Int(value)] += 1 }
        let mode = histogram.enumerated().max { $0.element < $1.element }?.offset ?? -1
        let ink = buffer.pixels.reduce(0) { $0 + ($1 < 140 ? 1 : 0) }
        let w = buffer.width, h = buffer.height
        func inkCount(_ points: [(Int, Int)]) -> Int {
            points.reduce(0) { $0 + (buffer.pixels[$1.1 * w + $1.0] < 140 ? 1 : 0) }
        }
        let leftCol = inkCount((0..<h).map { (0, $0) })
        let rightCol = inkCount((0..<h).map { (w - 1, $0) })
        let topRow = inkCount((0..<w).map { ($0, 0) })
        let bottomRow = inkCount((0..<w).map { ($0, h - 1) })
        lines.append("  buffer \(buffer.width)x\(buffer.height) background=\(mode) inkPixels=\(ink) "
                     + "edges l\(leftCol) r\(rightCol) t\(topRow) b\(bottomRow)")
    }
    for (index, run) in runs.enumerated() {
        guard let cells = ImageTools.glyphCells(image, box: run) else {
            lines.append("  \(index): x\(run.x0)...\(run.x1) y\(run.y0)...\(run.y1) no cells")
            continue
        }
        let nearest = GlyphStyle.nearestLetter(cells)
        lines.append("  \(index): x\(run.x0)...\(run.x1) y\(run.y0)...\(run.y1) nearest="
                     + "\(nearest.map { "\($0.letter):\($0.style.rawValue)" } ?? "-")")
    }
    if let letter = value(for: "--letter", in: arguments)?.first {
        if let verdict = runs.compactMap({ ImageTools.glyphCells(image, box: $0) })
            .compactMap({ GlyphStyle.verdict($0, letter: letter) }).first {
            lines.append("verdict \(letter): \(verdict.style.rawValue) "
                         + "styleMargin=\(Int(verdict.styleMargin)) letterMargin=\(Int(verdict.letterMargin))")
        }
    }
    printOut(lines.joined(separator: "\n"))
    exit(0)
}

if arguments.contains("--show-alt") {
    SettingsStore.Overrides.showAlternative = true
}

if arguments.contains("--no-accent-fix") {
    SettingsStore.Overrides.accent = false
}

if arguments.contains("--no-bold-fix") {
    SettingsStore.Overrides.bold = false
}

if arguments.contains("--no-upright-fix") {
    SettingsStore.Overrides.upright = false
}

if arguments.contains("--no-delim-fix") {
    SettingsStore.Overrides.delim = false
}

if arguments.contains("--no-style-fix") {
    SettingsStore.Overrides.style = false
}

if arguments.contains("--no-warmup") {
    SettingsStore.Overrides.warmup = false
}

if arguments.contains("--warmup") {
    // cold vs warm inside one process: the app warms once at launch, so this
    // shows what the first snip would have paid
    let recognizer = RecognizerFactory.make(settings: SettingsStore.shared)
    guard let image = Warmup.sampleImage(), let png = try? ImageTools.png(image) else {
        printErr("샘플 이미지를 만들 수 없습니다")
        exit(2)
    }
    let coldStart = Date()
    _ = runBlocking { try await recognizer.recognize(png: png) }
    let cold = Date().timeIntervalSince(coldStart)
    let warmStart = Date()
    _ = runBlocking { try await recognizer.recognize(png: png) }
    let warm = Date().timeIntervalSince(warmStart)
    printOut("cold=\(String(format: "%.2f", cold))s warm=\(String(format: "%.2f", warm))s")
    exit(0)
}

if arguments.contains("--permission") {
    let trusted = ScreenCapture.isTrusted
    printOut("cdhash: \(Diagnostics.cdhash())")
    printOut("requirement: \(Diagnostics.designatedRequirement())")
    Log.shared.write("cli permission: trusted=\(trusted) cdhash=\(Diagnostics.cdhash())")
    printOut("화면 기록 권한: \(trusted ? "허용됨" : "없음")")
    if !trusted {
        let granted = ScreenCapture.requestPermission()
        printOut("요청 결과: \(granted ? "허용" : "거부/대기")")
        if !granted {
            printOut("시스템 설정 > 개인정보 보호 및 보안 > 화면 기록 에서 앱을 켠 뒤 다시 실행하세요.")
        }
    }
    exit(trusted ? 0 : 3)
}

if arguments.contains("--backends") {
    printOut("backends: \(RecognizerBackend.allCases.count)")
    for backend in RecognizerBackend.allCases {
        let external = backend.usesExternalService ? "network" : "on-device"
        printOut("  \(backend.rawValue)\t\(external)\t\(backend.title)")
    }
    exit(0)
}

if arguments.contains("--download-model") {
    let store = Pix2TextModelStore.shared
    store.startDownload()
    var printed = -10
    // polled: the store's notifications need the main run loop, which is here
    while case .downloading(let done) = store.state {
        let step = Int(done * 10) * 10
        if step > printed {
            printErr("[latexsnip] download \(step)%")
            printed = step
        }
        Thread.sleep(forTimeInterval: 0.2)
    }
    switch store.state {
    case .installed:
        printErr("[latexsnip] model installed: \(store.directory.path)")
        exit(0)
    case .unsupported:
        printErr("Pix2Text 는 Apple Silicon Mac 에서만 쓸 수 있습니다")
    case .failed(let reason):
        printErr("내려받기 실패: " + reason)
    case .missing, .downloading:
        printErr("모델을 설치하지 못했습니다")
    }
    exit(1)
}

if arguments.contains("--selftest") {
    exit(SelfTest.run() ? 0 : 1)
}

if arguments.contains("--demo-settings") {
    // Opens the settings window; with --snapshot it also writes a PNG so the
    // custom chrome and controls can be reviewed without screen recording.
    // The example strips animate; a snapshot must not catch them mid-walk.
    BrandDemoStrip.ambientEnabled = arguments.contains("--animate")
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let controller = SettingsWindowController()
    controller.showWindow(nil)
    if let name = value(for: "--engine", in: arguments) {
        guard let engine = RecognizerBackend(rawValue: name) else {
            printErr("알 수 없는 백엔드: \(name)")
            exit(2)
        }
        controller.showEngine(engine)
    }
    Timer.scheduledTimer(withTimeInterval: 1.0, repeats: false) { _ in
        // --advanced opens the developer section before snapshotting it.
        if arguments.contains("--advanced") {
            controller.showAdvancedSection()
        }
        for pair in values(for: "--set", in: arguments) {
            let parts = pair.split(separator: "=")
            guard parts.count == 2 else { continue }
            controller.setSwitch(key: String(parts[0]), on: parts[1] == "on")
        }
        if let key = value(for: "--focus", in: arguments) {
            controller.scrollToDemo(key: key)
        }
        // --notes-file: 릴리스 노트 상자를 실제 확인 없이 그려 본다(스냅샷용).
        if let path = value(for: "--notes-file", in: arguments) {
            let file = path.hasPrefix("/") ? path : FileManager.default.currentDirectoryPath + "/" + path
            if let text = try? String(contentsOfFile: file, encoding: .utf8) {
                controller.showReleaseNotesForDemo(text)
            } else {
                printErr("demo-settings: 릴리스 노트 파일을 읽지 못했습니다: " + path)
            }
        }
        // --scroll-top renders the top of the form after opening a section
        // (고급을 열면 자동으로 아래로 스크롤되므로, 그 첫 묶음을 보려면 필요하다).
        if arguments.contains("--scroll-top"),
           let view = controller.window?.contentView,
           let scroll = findScrollView(in: view) {
            scroll.contentView.scroll(to: .zero)
            scroll.reflectScrolledClipView(scroll.contentView)
        }
        // --scroll-bottom renders the lower half of the form (업데이트 section).
        if arguments.contains("--scroll-bottom"),
           let view = controller.window?.contentView,
           let scroll = findScrollView(in: view),
           let document = scroll.documentView {
            let bottom = max(0, document.frame.height - scroll.contentView.bounds.height)
            scroll.contentView.scroll(to: NSPoint(x: 0, y: bottom))
            scroll.reflectScrolledClipView(scroll.contentView)
        }
        let shotDelay = Double(value(for: "--snapshot-delay", in: arguments) ?? "0.4") ?? 0.4
        Timer.scheduledTimer(withTimeInterval: shotDelay, repeats: false) { _ in
            var note = ""
            if let path = value(for: "--snapshot", in: arguments),
               let view = controller.window?.contentView {
                let ok = writeViewSnapshot(view, to: path)
                note = ok ? " snapshot=\(path)" : " snapshot=failed"
            }
            printOut("demo-settings: window opened without crashing" + note)
            exit(0)
        }
    }
    app.run()
}

if arguments.contains("--demo-menu") {
    // Renders the status dropdown with representative rows so the panel can be
    // reviewed (and screenshotted) without clicking the menu bar.
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let header = StatusMenuHeader(title: "수식 캡처",
                                  subtitle: "마지막 결과 · \\frac{-b \\pm \\sqrt{b^{2}-4ac}}{2a}",
                                  keys: ["\u{2318}", "\u{21E7}", "X"])
    let historyRows = ["\\mathbf{x}_{i}^{t}", "2^{n_{k}}", "e^{x^{2}}"].map { latex in
        StatusMenuRow(title: latex, formula: latex)
    }
    // --submenu: 서브메뉴(최근 변환)만 따로 렌더한다 — 수식 이미지 행 확인용.
    let submenuOnly = arguments.contains("--submenu")
    let groups: [[StatusMenuRow]] = submenuOnly
        ? [historyRows]
        : [
        [StatusMenuRow(title: "마지막 결과 복사", subtitle: "\\frac{-b \\pm \\sqrt{b^{2}-4ac}}{2a}"),
         StatusMenuRow(title: "마지막 결과 미리보기", trailing: "P")],
        [StatusMenuRow(title: "최근 변환", badge: "3", submenu: historyRows),
         StatusMenuRow(title: "업데이트 확인", subtitle: "최신 상태입니다 (e6868fe)")],
        [StatusMenuRow(title: "설정", trailing: "\u{2318},")],
        StatusMenuRow.appLifecycle(restart: {}, quit: {}),
    ]
    let content = StatusMenuContent(header: header, groups: groups,
                                    footer: "LaTeXSnip \(RecognizerBackend.version) · 단축키와 엔진은 설정에서 바꿉니다")
    let height = content.fittingHeight()
    content.frame = NSRect(x: 0, y: 0, width: Brand.Metric.menuWidth, height: height)

    let window = StatusMenuWindow(contentRect: content.frame, styleMask: [.borderless], backing: .buffered, defer: false)
    window.isOpaque = false
    window.backgroundColor = .clear
    window.contentView = content
    Brand.enforceDark(window)
    let stay = Double(value(for: "--stay", in: arguments) ?? "0.5") ?? 0.5
    let screenFrame = NSScreen.main?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
    window.setFrameOrigin(NSPoint(x: screenFrame.midX - content.frame.width / 2,
                                  y: screenFrame.midY - content.frame.height / 2))
    window.orderFront(nil)

    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
        content.layoutSubtreeIfNeeded()
        var note = ""
        if let path = value(for: "--snapshot", in: arguments) {
            let ok = writeViewSnapshot(content, to: path)
            note = ok ? " snapshot=\(path)" : " snapshot=failed"
        }
        printOut("demo-menu: \(Int(Brand.Metric.menuWidth))x\(Int(height)) window=\(window.frame)" + note)
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, stay - 0.5)) { exit(0) }
    }
    app.run()
}

if arguments.contains("--demo-list") {
    // 이어서 캡처한 수식 목록을 실제 패널로 띄우고 스냅샷한다(모델은 부르지 않는다).
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let screen = NSScreen.main?.frame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
    var states: [SnipQueue.State] = [
        .done(.init(latex: "\\vec{v} \\cdot \\vec{w}")),
        .done(.init(latex: "\\hat{y} = \\frac{1}{n} \\sum_{i=1}^{n} \\hat{y}_{i}",
                    note: "두 번 읽었을 때 결과가 다릅니다 — 확인 후 사용하세요")),
        .failed("선택한 영역이 비어 있습니다. 수식이 보이는 부분을 다시 선택해 주세요."),
    ]
    states += arguments.contains("--finished")
        ? [.done(.init(latex: "\\bar{x} + y"))]
        : [.converting, .waiting]
    let items = states.enumerated().map {
        SnipQueue.Item(id: $0.offset, png: Data(), engine: QueuedEngine(), rect: .zero, screen: screen, state: $0.element)
    }
    let list = SnipListPanel()
    list.show(items: items, copied: [arguments.contains("--finished") ? 3 : 1], on: screen, autoHideAfter: nil)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
        let size = list.contentView.bounds.size
        var note = "visible=\(list.isVisible) size=\(Int(size.width))x\(Int(size.height))"
        if let path = value(for: "--snapshot", in: arguments) {
            note += writeViewSnapshot(list.contentView, to: path) ? " snapshot=\(path)" : " snapshot=failed"
        }
        printOut("demo-list: " + note)
        exit(0)
    }
    app.run()
}

if arguments.contains("--demo-first-run") {
    // 첫 실행 안내를 실제 앱과 같은 창으로 띄우고 스냅샷한다(모달이 아니라는 것도
    // 같이 찍을 수 있다).
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let trusted = arguments.contains("--trusted")
    let guide = FirstRunGuideWindow.present(trusted: trusted,
                                            shortcut: "\u{21E7}\u{2318}X",
                                            engine: RecognizerBackend.applemodel.title,
                                            onPermission: {})
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
        var note = "modal=\(NSApp.modalWindow == nil ? "none" : "window") visible=\(guide.isVisible) size=\(Int(guide.frame.width))x\(Int(guide.frame.height))"
        if let path = value(for: "--snapshot", in: arguments),
           let view = guide.contentView {
            let ok = writeViewSnapshot(view, to: path)
            note += ok ? " snapshot=\(path)" : " snapshot=failed"
        }
        printOut("demo-first-run: " + note)
        exit(0)
    }
    app.run()
}

if arguments.contains("--demo-permission-help") {
    // 화면 기록 권한을 켤 때 시스템 설정 옆에 뜨는 "끌어다 놓기" 도우미 창.
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    PermissionDragPanel.present(force: arguments.contains("--force"))
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
        let panel = PermissionDragPanel.shared
        let settings = PermissionDragPanel.systemSettingsFrame()
        var note = "level=\(panel.level.rawValue) key=\(panel.canBecomeKey) visible=\(panel.isVisible) drag=\(PermissionDragPanel.dragFileURL.lastPathComponent)"
        note += " origin=(\(Int(panel.frame.minX)),\(Int(panel.frame.minY)))"
        note += " settings=" + (settings.map { "(\(Int($0.minX)),\(Int($0.minY)),\(Int($0.width))x\(Int($0.height)))" } ?? "none")
        if let path = value(for: "--snapshot", in: arguments),
           let view = panel.contentView {
            let ok = writeViewSnapshot(view, to: path)
            note += ok ? " snapshot=\(path)" : " snapshot=failed"
        }
        printOut("demo-permission-help: " + note)
        // 창을 눈으로 확인·드래그해 볼 수 있게 잠시 유지한다(--stay 초).
        let stay = Double(value(for: "--stay", in: arguments) ?? "20") ?? 20
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, stay)) { exit(0) }
    }
    app.run()
}

if arguments.contains("--demo-ui") {
    // Smoke test for the UI surfaces a snip goes through: the selection hint
    // drawn on the frozen screen, the 변환/다시 선택/취소 bar, and the rendered
    // result preview. They are shown for a couple of seconds; --snapshot writes
    // each surface to `path` (-actionbar / -hint / -preview suffixes).
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let latex = value(for: "--latex", in: arguments)
        ?? "\\frac{-b \\pm \\sqrt{b^{2} - 4ac}}{2a}"
    let screen = NSScreen.main?.frame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
    let rect = CGRect(x: screen.midX - 160, y: screen.midY - 60, width: 320, height: 120)

    let bar = SelectionActionBar()
    bar.show(near: rect, on: screen) { action in
        printOut("actionbar: chose \(action)")
        exit(0)
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
        if let path = value(for: "--snapshot", in: arguments) {
            if let view = bar.contentView,
               let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                view.cacheDisplay(in: view.bounds, to: rep)
                if let data = rep.representation(using: .png, properties: [:]) {
                    let actionBarPath = path.replacingOccurrences(of: ".png", with: "-actionbar.png")
                    try? data.write(to: URL(fileURLWithPath: actionBarPath))
                    printOut("snapshot: \(actionBarPath) \(rep.pixelsWide)x\(rep.pixelsHigh) alpha=\(rep.hasAlpha)")
                }
            }
            // The instruction the frozen screen shows before/while selecting.
            let sample = Warmup.sampleImage()
            let hintView = SelectionView(image: sample ?? CGContext(data: nil, width: 2, height: 2,
                                                                   bitsPerComponent: 8, bytesPerRow: 0,
                                                                   space: CGColorSpaceCreateDeviceRGB(),
                                                                   bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!,
                                         viewSize: CGSize(width: 640, height: 140))
            hintView.frame = CGRect(x: 0, y: 0, width: 640, height: 140)
            if let rep = hintView.bitmapImageRepForCachingDisplay(in: hintView.bounds) {
                hintView.cacheDisplay(in: hintView.bounds, to: rep)
                if let data = rep.representation(using: .png, properties: [:]) {
                    let hintPath = path.replacingOccurrences(of: ".png", with: "-hint.png")
                    try? data.write(to: URL(fileURLWithPath: hintPath))
                    printOut("snapshot: \(hintPath) \(rep.pixelsWide)x\(rep.pixelsHigh)")
                }
            }
        }
        bar.hide()
        let preview = PreviewPanel()
        let copyState: PreviewPanel.CopyState = arguments.contains("--copy-failed") ? .failed : .copied
        preview.show(latex: latex, near: rect, on: screen,
                     note: arguments.contains("--prose") ? "문장으로 보입니다 — 그대로 복사했으니, 수식만 필요하면 다시 선택하세요" : nil,
                     copyState: copyState,
                     autoHideAfter: 2.5)
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
            if let path = value(for: "--snapshot", in: arguments),
               let view = preview.contentView {
                view.layoutSubtreeIfNeeded()
                if let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                    view.cacheDisplay(in: view.bounds, to: rep)
                    if let data = rep.representation(using: .png, properties: [:]) {
                        let previewPath = path.replacingOccurrences(of: ".png", with: "-preview.png")
                        try? data.write(to: URL(fileURLWithPath: previewPath))
                        printOut("snapshot: \(previewPath) \(rep.pixelsWide)x\(rep.pixelsHigh)")
                    }
                }
            }
            preview.hide()
            printOut("demo-ui: selection hint, action bar and preview opened without crashing")
            exit(0)
        }
    }
    app.run()
}

if let path = value(for: "--render", in: arguments) {
    // Renders the mini-LaTeX preview of an expression to a PNG (used by tests
    // and by manual visual checks of the preview renderer).
    let latex = value(for: "--latex", in: arguments) ?? Clipboard.read() ?? ""
    guard !latex.isEmpty else {
        printErr("--latex <tex> 또는 클립보드에 LaTeX가 필요합니다")
        exit(2)
    }
    let output = MiniLatexRenderer.render(latex, baseSize: 32, maxWidth: 1200, scale: 2)
    guard let image = output.image else {
        printErr("렌더 실패")
        exit(1)
    }
    do {
        try ImageTools.writePNG(image, to: URL(fileURLWithPath: path))
        printOut("saved \(path) \(image.width)x\(image.height) unknown=\(output.unknownCommands.joined(separator: ","))")
        exit(0)
    } catch {
        printErr("저장 실패: " + error.localizedDescription)
        exit(1)
    }
}

if let path = value(for: "--upscale", in: arguments) {
    // Writes exactly the pixels the recogniser would receive with `--scale N`
    // (used by the demo GIFs, which must show the real enlarged crop).
    let factor = Int(value(for: "--scale", in: arguments) ?? "2") ?? 2
    guard let image = try? ImageTools.loadImage(URL(fileURLWithPath: path)) else {
        printErr("이미지를 열 수 없습니다: \(path)")
        exit(2)
    }
    guard let up = ImageTools.upscaled(image, factor: factor) else {
        printErr("확대 실패")
        exit(2)
    }
    let out = value(for: "--out", in: arguments) ?? "/tmp/upscaled.png"
    do {
        try ImageTools.writePNG(up, to: URL(fileURLWithPath: out))
        printOut("saved \(out) \(up.width)x\(up.height) factor=\(factor)")
        exit(0)
    } catch {
        printErr("저장 실패: " + error.localizedDescription)
        exit(1)
    }
}

if let path = value(for: "--recognize", in: arguments) {
    let url = URL(fileURLWithPath: path)
    guard let image = try? ImageTools.loadImage(url) else {
        printErr("이미지를 열 수 없습니다: \(path)")
        exit(2)
    }
    guard let base = try? ImageTools.crop(image, to: CGRect(origin: .zero, size: CGSize(width: image.width, height: image.height))) else {
        printErr("이미지를 자를 수 없습니다")
        exit(2)
    }
    let cropped = base
    guard let png = try? ImageTools.png(cropped) else {
        printErr("PNG 인코딩 실패")
        exit(2)
    }
    let recognizer = RecognizerFactory.make(settings: settings)
    printErr("[latexsnip] backend=\(recognizer.displayName) image=\(cropped.width)x\(cropped.height) scale=\(SettingsStore.shared.recognizeScale)")
    let started = Date()
    let result = runBlocking { try await SnipPipeline.transcribe(png: png, image: cropped, recognizer: recognizer) }
    switch result {
    case .success(let transcription):
        let latex = transcription.latex
        if let note = transcription.note { printErr("[latexsnip] note=\(note)") }
        if !SettingsStore.shared.verifyRead {
            printErr("[latexsnip] verify=off")
        } else if let alternative = transcription.alternative {
            printErr("[latexsnip] verify=diff")
            printErr("[latexsnip] alt=\(alternative)")
        } else {
            printErr("[latexsnip] verify=same")
            if SettingsStore.Overrides.showAlternative == true, let alternative = transcription.alternative {
                printErr("[latexsnip] alt=\(alternative)")
            }
        }
        if transcription.tailFlipped > 0 {
            printErr("[latexsnip] tail=flipped\(transcription.tailFlipped)")
        } else {
            printErr("[latexsnip] tail=none")
        }
        if transcription.raw != transcription.latex {
            printErr("[latexsnip] raw=\(transcription.raw)")
        }
        if let proseNote = transcription.proseNote {
            printErr("[latexsnip] prose=\(proseNote)")
        }
        printOut(latex)
        if arguments.contains("--copy") {
            let copied = Clipboard.copy(latex)
            printErr("[latexsnip] clipboard=\(copied ? "ok" : "failed") elapsed=\(String(format: "%.1f", Date().timeIntervalSince(started)))s")
        } else {
            printErr("[latexsnip] elapsed=\(String(format: "%.1f", Date().timeIntervalSince(started)))s")
        }
        settings.remember(latex)
        exit(0)
    case .failure(let error):
        printErr("인식 실패: " + (error.localizedDescription))
        exit(1)
    }
}

if let path = value(for: "--capture", in: arguments) {
    let outputURL = URL(fileURLWithPath: path)
    if let displayArgument = value(for: "--display", in: arguments), let requested = CGDirectDisplayID(displayArgument) {
        let result = runBlocking { try await ScreenCapture.captureDisplay(id: requested) }
        switch result {
        case .success(let image):
            try? ImageTools.writePNG(image, to: outputURL)
            printOut("saved \(outputURL.path) \(image.width)x\(image.height)")
            Log.shared.write("cli capture: saved \(outputURL.path) \(image.width)x\(image.height)")
            exit(0)
        case .failure(let error):
            printErr("캡처 실패: " + error.localizedDescription)
            Log.shared.write("cli capture failed: \(error.localizedDescription)")
            exit(1)
        }
    }
    let result = runBlocking {
        let images = await ScreenCapture.captureAllDisplays()
        guard let first = images.values.first else { throw CaptureError.permissionDenied }
        return first
    }
    switch result {
    case .success(let image):
        do {
            try ImageTools.writePNG(image, to: outputURL)
            printOut("saved \(outputURL.path) \(image.width)x\(image.height)")
            exit(0)
        } catch {
            printErr("저장 실패: " + error.localizedDescription)
            exit(1)
        }
    case .failure(let error):
        printErr("캡처 실패: " + error.localizedDescription)
        exit(1)
    }
}

if let text = value(for: "--sanitize", in: arguments) {
    printOut(LatexSanitizer.sanitize(text))
    exit(0)
}

if let path = value(for: "--demo-overlay", in: arguments) {
    // Opens the real selection overlay over a still image so the window layer
    // can be checked without screen-recording permission.
    guard let image = try? ImageTools.loadImage(URL(fileURLWithPath: path)) else {
        printErr("이미지를 열 수 없습니다: \(path)")
        exit(2)
    }
    let seconds = Double(value(for: "--timeout", in: arguments) ?? "3") ?? 3
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)

    let mainScreen = NSScreen.main
    let number = mainScreen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
    let displayID = number.map { CGDirectDisplayID($0.uint32Value) } ?? CGMainDisplayID()

    HUD.shared.show("오버레이 테스트 — " + String(Int(seconds)) + "초", spinning: false, near: nil, duration: seconds)
    let overlay = SelectionOverlayController()
    overlay.begin(captures: [displayID: image],
                  onSelect: { outcome in
                      printOut("overlay: selected \(outcome.selectionInPoints) on \(outcome.image.width)x\(outcome.image.height) capture")
                      exit(0)
                  },
                  onCancel: {
                      printOut("overlay: cancelled")
                      exit(0)
                  })
    DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
        HUD.shared.hide()
        printOut("overlay: opened without crashing — closing after " + String(Int(seconds)) + "s")
        exit(0)
    }
    app.run()
}

if let path = value(for: "--compose-screen", in: arguments) {
    // Test helper: draws a formula image onto a blank canvas so the snip path
    // (crop -> recognise) can be exercised without screen-recording permission.
    guard arguments.count > 5,
          let canvasWidth = Double(value(for: "--canvas", in: arguments)?.split(separator: "x").first ?? ""),
          let canvasHeight = Double(value(for: "--canvas", in: arguments)?.split(separator: "x").last ?? "") else {
        printErr("사용법: --compose-screen <formula.png> <out.png> --canvas WxH [--place x,y]")
        exit(2)
    }
    var place = CGPoint(x: 100, y: 100)
    if let placeArgument = value(for: "--place", in: arguments) {
        let parts = placeArgument.split(separator: ",").compactMap { Double($0) }
        if parts.count == 2 { place = CGPoint(x: parts[0], y: parts[1]) }
    }
    guard let formula = try? ImageTools.loadImage(URL(fileURLWithPath: path)) else {
        printErr("수식 이미지를 열 수 없습니다: \(path)")
        exit(2)
    }
    let width = Int(canvasWidth), height = Int(canvasHeight)
    guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        printErr("캔버스를 만들 수 없습니다")
        exit(2)
    }
    context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    context.draw(formula, in: CGRect(x: place.x,
                                     y: CGFloat(height) - place.y - CGFloat(formula.height),
                                     width: CGFloat(formula.width),
                                     height: CGFloat(formula.height)))
    guard let composed = context.makeImage(), arguments.count > 3 else {
        printErr("합성 실패")
        exit(2)
    }
    let outputURL = URL(fileURLWithPath: arguments[2])
    do {
        try ImageTools.writePNG(composed, to: outputURL)
        printOut("saved \(outputURL.path) \(composed.width)x\(composed.height)")
        exit(0)
    } catch {
        printErr("저장 실패: " + error.localizedDescription)
        exit(1)
    }
}

if let path = value(for: "--simulate-snip", in: arguments) {
    // Same crop -> recognise -> clipboard path as the app, with a file standing
    // in for the display capture.
    guard let screenImage = try? ImageTools.loadImage(URL(fileURLWithPath: path)) else {
        printErr("이미지를 열 수 없습니다: \(path)")
        exit(2)
    }
    let scale = Double(value(for: "--scale", in: arguments) ?? "2") ?? 2
    let rectParts = (value(for: "--rect", in: arguments) ?? "").split(separator: ",").compactMap { Double($0) }
    guard rectParts.count == 4 else {
        printErr("사용법: --simulate-snip <screen.png> --rect x,y,w,h [--scale 2] [--copy]")
        exit(2)
    }
    let viewSize = CGSize(width: Double(screenImage.width) / scale, height: Double(screenImage.height) / scale)
    let selection = CGRect(x: rectParts[0], y: rectParts[1], width: rectParts[2], height: rectParts[3])
    do {
        let cropped = try SnipPipeline.croppedImage(from: screenImage,
                                                    selectionInPoints: selection,
                                                    viewSize: viewSize,
                                                    margin: settings.expandMargin)
        let png = try ImageTools.png(cropped)
        printErr("[latexsnip] simulated crop \(cropped.width)x\(cropped.height) from screen \(screenImage.width)x\(screenImage.height) (selection \(selection) @\(scale)x)")
        let recognizer = RecognizerFactory.make(settings: settings)
        let started = Date()
        // Same call the app makes, so the prose flag and the copy decision here
        // are the ones a real snip takes.
        let result = runBlocking { try await SnipPipeline.transcribe(png: png, image: cropped, recognizer: recognizer) }
        switch result {
        case .success(let transcription):
            let latex = transcription.latex
            printOut(latex)
            if let note = transcription.note { printErr("[latexsnip] note=\(note)") }
            if let prose = transcription.proseNote { printErr("[latexsnip] prose=\(prose)") }
            if arguments.contains("--copy") {
                // Always copied — the app no longer skips the write for a result
                // that merely looks like a sentence.
                let copied = Clipboard.copy(latex)
                printErr("[latexsnip] copy=\(copied) prose=\(transcription.looksLikeProse) elapsed=\(String(format: "%.1f", Date().timeIntervalSince(started)))s")
                if !copied {
                    printErr("클립보드에 쓰지 못했습니다")
                    exit(1)
                }
            }
            settings.remember(latex)
            exit(0)
        case .failure(let error):
            printErr("인식 실패: " + error.localizedDescription)
            exit(1)
        }
    } catch {
        printErr("파이프라인 실패: " + error.localizedDescription)
        exit(1)
    }
}

if arguments.contains("--update-check") || arguments.contains("--update-apply") {
    let feedURL = SettingsStore.Overrides.updateFeedURL ?? settings.updateFeedURL
    let updater = Updater(feedURL: feedURL)
    let report = updater.check()
    if arguments.contains("--json") {
        printOut(report.json())
    } else {
        printOut("릴리스 피드: " + feedURL)
        printOut("설치본: " + (report.currentTag.isEmpty
                              ? "\(report.currentVersion) (개발 빌드)"
                              : "\(report.currentVersion) (\(report.currentTag))"))
        let latest = report.latestTag.isEmpty ? "없음" : report.latestTag
        printOut("최신 릴리스: " + latest + (report.assetName.isEmpty ? "" : " · " + report.assetName))
        printOut(report.summary)
        if let checked = report.checkedAt {
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
            printOut("확인 시각: " + formatter.string(from: checked))
        }
    }
    if arguments.contains("--update-apply") {
        guard report.canApply else {
            printErr("적용할 수 없습니다: " + report.summary)
            exit(3)
        }
        let installDir = SettingsStore.Overrides.updateInstallDir ?? "/Applications"
        let destination = URL(fileURLWithPath: installDir).appendingPathComponent("LaTeXSnip.app")
        // A scratch install (tests, drag-install elsewhere) is not relaunched
        // unless asked: only the /Applications copy is the running app.
        let relaunch = installDir == "/Applications" || arguments.contains("--relaunch")
        exit(updater.applySynchronously(report: report, installURL: destination, relaunch: relaunch))
    }
    if case .failed = report.state { exit(1) }
    exit(0)
}

// Default: run the menu bar app.
AppBootstrap.run()
