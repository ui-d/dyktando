import Foundation
import Testing
@testable import DyktandoCore

private final class FakePasteboard: PasteboardAccess {
    var contents: PasteboardSnapshot
    var changeCount = 0
    var restoreCount = 0

    init(contents: PasteboardSnapshot = PasteboardSnapshot(items: [])) {
        self.contents = contents
    }

    func snapshot() -> PasteboardSnapshot { contents }

    func write(string: String) -> Int {
        contents = PasteboardSnapshot(items: [["public.utf8-plain-text": Data(string.utf8)]])
        changeCount += 1
        return changeCount
    }

    func restore(_ snapshot: PasteboardSnapshot) {
        contents = snapshot
        changeCount += 1
        restoreCount += 1
    }
}

private final class FakeKeystroke: PasteKeystroke {
    var succeeds = true
    var postCount = 0

    func postPaste() -> Bool {
        postCount += 1
        return succeeds
    }
}

@Suite struct PasteboardInserterTests {
    private let previous = PasteboardSnapshot(items: [
        ["public.utf8-plain-text": Data("old".utf8), "public.html": Data("<b>old</b>".utf8)],
    ])

    private func makeInserter(_ pasteboard: FakePasteboard, _ keystroke: FakeKeystroke) -> PasteboardInserter {
        PasteboardInserter(pasteboard: pasteboard, keystroke: keystroke, sleep: { _ in })
    }

    @Test func pasteWritesTextAndPostsKeystroke() {
        let pasteboard = FakePasteboard(contents: previous)
        let keystroke = FakeKeystroke()
        let outcome = makeInserter(pasteboard, keystroke).paste("nowy tekst")

        #expect(keystroke.postCount == 1)
        #expect(pasteboard.contents.items == [["public.utf8-plain-text": Data("nowy tekst".utf8)]])
        guard case .pasted = outcome else {
            Issue.record("expected .pasted, got \(outcome)")
            return
        }
    }

    @Test func restorePutsBackEveryTypeOfThePreviousContents() async {
        let pasteboard = FakePasteboard(contents: previous)
        let inserter = makeInserter(pasteboard, FakeKeystroke())
        guard case .pasted(let token) = inserter.paste("text") else {
            Issue.record("expected .pasted")
            return
        }
        await inserter.restore(token)
        #expect(pasteboard.contents == previous)
    }

    @Test func restoreIsSkippedWhenSomethingElseWasCopied() async {
        let pasteboard = FakePasteboard(contents: previous)
        let inserter = makeInserter(pasteboard, FakeKeystroke())
        guard case .pasted(let token) = inserter.paste("text") else {
            Issue.record("expected .pasted")
            return
        }
        _ = pasteboard.write(string: "copied by the user meanwhile")
        await inserter.restore(token)
        #expect(pasteboard.restoreCount == 0)
        #expect(pasteboard.contents.items == [["public.utf8-plain-text": Data("copied by the user meanwhile".utf8)]])
    }

    @Test func emptyTextTouchesNothing() {
        let pasteboard = FakePasteboard(contents: previous)
        let keystroke = FakeKeystroke()
        #expect(makeInserter(pasteboard, keystroke).paste("") == .nothingToInsert)
        #expect(pasteboard.changeCount == 0)
        #expect(keystroke.postCount == 0)
    }

    @Test func failedKeystrokeLeavesTextOnPasteboard() {
        let pasteboard = FakePasteboard(contents: previous)
        let keystroke = FakeKeystroke()
        keystroke.succeeds = false
        #expect(makeInserter(pasteboard, keystroke).paste("text") == .leftOnPasteboard)
        #expect(pasteboard.contents.items == [["public.utf8-plain-text": Data("text".utf8)]])
    }

    @Test func restoreWaitsForTheConfiguredDelay() async {
        let pasteboard = FakePasteboard(contents: previous)
        let recorder = DelayRecorder()
        let inserter = PasteboardInserter(
            pasteboard: pasteboard,
            keystroke: FakeKeystroke(),
            restoreDelay: 0.3,
            sleep: { await recorder.record($0) }
        )
        guard case .pasted(let token) = inserter.paste("text") else {
            Issue.record("expected .pasted")
            return
        }
        await inserter.restore(token)
        #expect(await recorder.delays == [0.3])
    }
}

private actor DelayRecorder {
    private(set) var delays: [TimeInterval] = []
    func record(_ delay: TimeInterval) { delays.append(delay) }
}
