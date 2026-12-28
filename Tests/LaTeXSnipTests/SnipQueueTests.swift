import XCTest
@testable import LaTeXSnip

/// The capture queue with a scripted model: the test decides when each
/// conversion ends, so the order and the clipboard can be checked exactly.
@MainActor
final class SnipQueueTests: XCTestCase {

    private struct Refused: LocalizedError {
        var errorDescription: String? { "못 읽음" }
    }

    /// Holds every conversion until `finish` is called for it.
    @MainActor
    private final class Model {
        private(set) var started: [String] = []
        private var pending: [String: CheckedContinuation<SnipQueue.Reading, Error>] = [:]

        func convert(_ name: String) async throws -> SnipQueue.Reading {
            started.append(name)
            return try await withCheckedThrowingContinuation { pending[name] = $0 }
        }

        func isPending(_ name: String) -> Bool { pending[name] != nil }

        func finish(_ name: String, failing: Bool = false) {
            pending.removeValue(forKey: name)?
                .resume(with: failing ? .failure(Refused()) : .success(.init(latex: name)))
        }
    }

    private let model = Model()
    private var clipboard: [String] = []
    private var clipboardWorks = true
    private var clock = Date(timeIntervalSince1970: 0)
    private lazy var queue: SnipQueue = {
        let model = self.model
        return SnipQueue(convert: { png, _ in try await model.convert(String(decoding: png, as: UTF8.self)) },
                         copy: { [unowned self] in
                             if self.clipboardWorks { self.clipboard.append($0) }
                             return self.clipboardWorks
                         },
                         now: { [unowned self] in self.clock })
    }()

    @discardableResult
    private func capture(_ name: String) -> Int {
        queue.enqueue(png: Data(name.utf8), engine: QueuedEngine(), rect: .zero, screen: .zero)
    }

    private func wait(_ what: String, until condition: () -> Bool) async throws {
        for _ in 0..<500 {
            if condition() { return }
            try await Task.sleep(nanoseconds: 2_000_000)
        }
        XCTFail("timed out: " + what)
    }

    private func finish(_ name: String, failing: Bool = false) async throws {
        try await wait("\(name) started") { model.isPending(name) }
        let before = queue.items.filter { $0.state.isFinished }.count
        model.finish(name, failing: failing)
        try await wait("\(name) recorded") { queue.items.filter { $0.state.isFinished }.count == before + 1 }
    }

    func testACaptureDuringAConversionWaitsInsteadOfBeingRefused() async throws {
        capture("a")
        capture("b")
        XCTAssertEqual(queue.items.map(\.state), [.converting, .waiting])
        try await wait("a started") { model.isPending("a") }
        XCTAssertEqual(model.started, ["a"], "the model answers one request at a time")
        XCTAssertTrue(queue.hasUnfinished)
    }

    func testTheQueueIsReadInCaptureOrder() async throws {
        ["a", "b", "c"].forEach { capture($0) }
        for name in ["a", "b", "c"] { try await finish(name) }
        XCTAssertEqual(model.started, ["a", "b", "c"])
        XCTAssertEqual(queue.finishedLatex, ["a", "b", "c"])
        XCTAssertEqual(clipboard, ["a", "b", "c"], "the last result ends up on the clipboard")
        XCTAssertEqual(queue.copied, [queue.items[2].id])
        XCTAssertFalse(queue.hasUnfinished)
    }

    func testAFailureDoesNotStopTheRest() async throws {
        capture("a")
        capture("b")
        try await finish("a", failing: true)
        try await finish("b")
        XCTAssertEqual(queue.items.map(\.state), [.failed("못 읽음"), .done(.init(latex: "b"))])
        XCTAssertEqual(clipboard, ["b"])
    }

    func testCapturesFarApartDoNotShareAList() async throws {
        capture("a")
        try await finish("a")
        clock += SnipQueue.batchWindow + 1
        capture("b")
        XCTAssertEqual(queue.items.count, 1)
        XCTAssertTrue(queue.copied.isEmpty)
    }

    func testCapturesCloseTogetherShareAList() async throws {
        capture("a")
        clock += 60
        capture("b")
        XCTAssertEqual(queue.items.count, 2, "still converting, however long it takes")
        try await finish("a")
        try await finish("b")
        clock += SnipQueue.batchWindow - 1
        capture("c")
        XCTAssertEqual(queue.items.count, 3)
    }

    func testAPickIsNotOverwrittenByWhatWasAlreadyWaiting() async throws {
        let first = capture("a")
        capture("b")
        try await finish("a")
        XCTAssertTrue(queue.pick(first))
        try await finish("b")
        XCTAssertEqual(clipboard, ["a", "a"])
        XCTAssertEqual(queue.copied, [first])

        capture("c")
        try await finish("c")
        XCTAssertEqual(clipboard.last, "c", "a capture made after the pick is copied as usual")
    }

    func testCopyAllJoinsTheFinishedOnesInOrder() async throws {
        ["a", "b", "c"].forEach { capture($0) }
        XCTAssertFalse(queue.pickAll(), "nothing to copy yet")
        try await finish("a")
        try await finish("b", failing: true)
        try await finish("c")
        XCTAssertTrue(queue.pickAll())
        XCTAssertEqual(clipboard.last, "a\nc")
        XCTAssertEqual(queue.copied, [queue.items[0].id, queue.items[2].id])
    }

    func testAResultAfterCopyAllIsNotShownAsCopied() async throws {
        ["a", "b", "c"].forEach { capture($0) }
        try await finish("a")
        try await finish("b")
        XCTAssertTrue(queue.pickAll())
        try await finish("c")
        XCTAssertEqual(clipboard.last, "a\nb", "the user's copy stays on the clipboard")

        let view = SnipListContentView()
        view.update(items: queue.items, copied: queue.copied)
        XCTAssertEqual(view.rows.map(\.status), ["✓ 복사됨", "✓ 복사됨", nil])
        XCTAssertEqual(view.title, "수식 3개 · 눌러서 복사")
        XCTAssertTrue(queue.pickAll())
        view.update(items: queue.items, copied: queue.copied)
        XCTAssertEqual(view.title, "수식 3개 · 모두 복사됨")
    }

    func testARefusedCopyIsReported() async throws {
        clipboardWorks = false
        let id = capture("a")
        try await finish("a")
        XCTAssertTrue(queue.items[0].copyFailed)
        XCTAssertTrue(queue.copied.isEmpty)
        clipboardWorks = true
        XCTAssertTrue(queue.pick(id))
        XCTAssertFalse(queue.items[0].copyFailed)
    }

    func testCopyAllReportsItsOwnOutcomeOnEveryRow() async throws {
        clipboardWorks = false
        capture("a")
        capture("b")
        try await finish("a")
        try await finish("b")
        XCTAssertFalse(queue.pickAll())
        XCTAssertEqual(queue.items.map(\.copyFailed), [true, true])
        clipboardWorks = true
        XCTAssertTrue(queue.pickAll())
        XCTAssertEqual(queue.items.map(\.copyFailed), [false, false], "a retry that worked clears the failure")
    }

    func testTheListShowsWhatEachCaptureIsDoing() {
        let states: [SnipQueue.State] = [.done(.init(latex: "x", note: "확인")), .failed("못 읽음"), .converting, .waiting]
        let items = states.enumerated().map {
            SnipQueue.Item(id: $0.offset, png: Data(), engine: QueuedEngine(), rect: .zero, screen: .zero, state: $0.element)
        }
        let view = SnipListContentView()
        view.update(items: items, copied: [0])
        XCTAssertEqual(view.title, "변환 중 · 4개 중 2개 완료")
        XCTAssertEqual(view.rows.map(\.status), ["✓ 복사됨", "실패", "변환 중…", "대기 중"])
        XCTAssertEqual(view.rows.map(\.detail), ["확인", "못 읽음", nil, nil])

        var picked: [Int] = []
        view.onPick = { picked.append($0) }
        view.rows.forEach { _ = $0.accessibilityPerformPress() }
        XCTAssertEqual(picked, [0], "only a finished formula can be copied")
    }

    func testALongListKeepsTheNewestRows() {
        let items = (0..<11).map {
            SnipQueue.Item(id: $0, png: Data(), engine: QueuedEngine(), rect: .zero, screen: .zero, state: .waiting)
        }
        let view = SnipListContentView()
        view.update(items: items, copied: [])
        XCTAssertEqual(view.rows.map(\.item.id), Array(3..<11))
    }
}
