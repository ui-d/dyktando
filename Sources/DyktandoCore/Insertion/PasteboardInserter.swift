import Foundation

/// Everything that was on the pasteboard, per item and per type, so it can be put back.
public struct PasteboardSnapshot: Equatable, Sendable {
    public let items: [[String: Data]]

    public init(items: [[String: Data]]) {
        self.items = items
    }
}

public protocol PasteboardAccess {
    var changeCount: Int { get }
    func snapshot() -> PasteboardSnapshot
    /// Replaces the contents with `string` and returns the new change count.
    func write(string: String) -> Int
    func restore(_ snapshot: PasteboardSnapshot)
}

public protocol PasteKeystroke {
    /// Posts Cmd+V to the focused app. Returns false when the event could not be created.
    func postPaste() -> Bool
}

/// Inserts text into the focused app by pasting, then puts the previous pasteboard back.
public struct PasteboardInserter {
    public static let defaultRestoreDelay: TimeInterval = 0.3

    /// Handed back by `paste` and consumed by `restore`.
    public struct Token: Equatable, Sendable {
        let snapshot: PasteboardSnapshot
        let changeCount: Int
    }

    public enum Outcome: Equatable, Sendable {
        case pasted(Token)
        /// The keystroke failed; the text stays on the pasteboard for a manual paste.
        case leftOnPasteboard
        case nothingToInsert
    }

    private let pasteboard: any PasteboardAccess
    private let keystroke: any PasteKeystroke
    private let restoreDelay: TimeInterval
    private let sleep: (TimeInterval) async -> Void

    public init(
        pasteboard: any PasteboardAccess,
        keystroke: any PasteKeystroke,
        restoreDelay: TimeInterval = defaultRestoreDelay,
        sleep: @escaping (TimeInterval) async -> Void = { try? await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000)) }
    ) {
        self.pasteboard = pasteboard
        self.keystroke = keystroke
        self.restoreDelay = restoreDelay
        self.sleep = sleep
    }

    public func paste(_ text: String) -> Outcome {
        guard !text.isEmpty else { return .nothingToInsert }
        let snapshot = pasteboard.snapshot()
        let changeCount = pasteboard.write(string: text)
        guard keystroke.postPaste() else { return .leftOnPasteboard }
        return .pasted(Token(snapshot: snapshot, changeCount: changeCount))
    }

    /// Waits for the target app to read the pasteboard, then restores what was there before.
    /// Skips the restore if something else was copied in the meantime.
    public func restore(_ token: Token) async {
        await sleep(restoreDelay)
        guard pasteboard.changeCount == token.changeCount else { return }
        pasteboard.restore(token.snapshot)
    }
}
