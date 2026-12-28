import Foundation
import CoreGraphics

/// Selections waiting for the model, converted one at a time in capture order.
///
/// The model answers one request at a time and takes a second or more, so a new
/// capture must not wait for the last one. Captures made close together form one
/// batch, which the UI shows as a list instead of one preview replacing another.
///
/// No UI and no model in here: `convert`, `copy` and `now` are passed in. Used on
/// the main thread only.
final class SnipQueue {

    struct Reading: Equatable {
        let latex: String
        var note: String? = nil
        var alternative: String? = nil
    }

    enum State: Equatable {
        case waiting
        case converting
        case done(Reading)
        case failed(String)

        var isFinished: Bool {
            switch self {
            case .waiting, .converting: return false
            case .done, .failed: return true
            }
        }
    }

    struct Item {
        let id: Int
        /// dropped once the item is read
        fileprivate(set) var png: Data
        /// fixed when queued: a later settings change must not send it elsewhere
        let engine: QueuedEngine
        /// where the selection was, for the single-result preview
        let rect: CGRect
        let screen: CGRect
        fileprivate(set) var state: State = .waiting
        /// the clipboard refused the latest write, and this result was in it
        fileprivate(set) var copyFailed = false

        var latex: String? {
            if case .done(let reading) = state { return reading.latex }
            return nil
        }
    }

    /// A capture this soon after the last activity joins the same batch.
    static let batchWindow: TimeInterval = 20

    private(set) var items: [Item] = []
    /// The items in the queue's last clipboard write. Ids, not "all": a formula
    /// that finishes after "copy all" is not on the clipboard.
    private(set) var copied: Set<Int> = []

    /// Any state change; the UI redraws from `items`.
    var onChange: () -> Void = {}
    /// One item finished, before `onChange`.
    var onFinish: (Item) -> Void = { _ in }

    private let convert: (Data, QueuedEngine) async throws -> Reading
    private let copy: (String) -> Bool
    private let now: () -> Date
    private var lastActivity = Date.distantPast
    private var nextID = 1
    /// Results up to this id no longer replace the clipboard: the user picked
    /// one from the list while they were still converting.
    private var pickedThrough = 0

    init(convert: @escaping (Data, QueuedEngine) async throws -> Reading,
         copy: @escaping (String) -> Bool,
         now: @escaping () -> Date = { Date() }) {
        self.convert = convert
        self.copy = copy
        self.now = now
    }

    var hasUnfinished: Bool { items.contains { !$0.state.isFinished } }
    var finishedLatex: [String] { items.compactMap(\.latex) }

    @discardableResult
    func enqueue(png: Data, engine: QueuedEngine, rect: CGRect, screen: CGRect) -> Int {
        if !hasUnfinished, now().timeIntervalSince(lastActivity) > Self.batchWindow {
            items.removeAll()
            copied = []
        }
        let id = nextID
        nextID += 1
        items.append(Item(id: id, png: png, engine: engine, rect: rect, screen: screen))
        lastActivity = now()
        startNext()
        onChange()
        return id
    }

    /// Copies one result because the user asked for it.
    @discardableResult
    func pick(_ id: Int) -> Bool {
        guard let latex = items.first(where: { $0.id == id })?.latex else { return false }
        pickedThrough = items.last?.id ?? id
        let ok = write(latex, of: [id])
        onChange()
        return ok
    }

    /// Copies every finished result, one per line, in capture order.
    @discardableResult
    func pickAll() -> Bool {
        let finished = items.filter { $0.latex != nil }
        guard !finished.isEmpty else { return false }
        pickedThrough = items.last?.id ?? 0
        let ok = write(finishedLatex.joined(separator: "\n"), of: Set(finished.map(\.id)))
        onChange()
        return ok
    }

    /// The only clipboard write. `copied` and `copyFailed` always describe the
    /// latest one, so a retry clears an old failure and a refused copy shows.
    @discardableResult
    private func write(_ text: String, of ids: Set<Int>) -> Bool {
        let ok = copy(text)
        copied = ok ? ids : []
        for index in items.indices {
            items[index].copyFailed = !ok && ids.contains(items[index].id)
        }
        return ok
    }

    private func startNext() {
        guard !items.contains(where: { $0.state == .converting }),
              let index = items.firstIndex(where: { $0.state == .waiting }) else { return }
        items[index].state = .converting
        let id = items[index].id
        let png = items[index].png
        let engine = items[index].engine
        Task { @MainActor in
            let state: State
            do {
                state = .done(try await self.convert(png, engine))
            } catch {
                state = .failed(error.localizedDescription)
            }
            self.finish(id, state)
        }
    }

    private func finish(_ id: Int, _ state: State) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].state = state
        items[index].png = Data()
        if let latex = items[index].latex, id > pickedThrough {
            // Always write the result. Skipping the copy for something that
            // looked like a sentence left the previous clipboard content in
            // place, so a paste produced an unrelated value. A write that did
            // not stick is reported, not assumed.
            write(latex, of: [id])
        }
        lastActivity = now()
        onFinish(items[index])
        startNext()
        onChange()
    }
}
