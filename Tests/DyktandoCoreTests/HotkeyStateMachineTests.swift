import Testing
@testable import DyktandoCore

@Suite struct HotkeyStateMachineTests {
    typealias Machine = HotkeyStateMachine

    @Test func keyDownStartsRecording() {
        let result = Machine.transition(from: .idle, on: .keyDown(at: 10))
        #expect(result.state == .recording(startedAt: 10))
        #expect(result.effect == .startRecording)
    }

    @Test func releaseAfterMinimumHoldFinishes() {
        let result = Machine.transition(from: .recording(startedAt: 10), on: .keyUp(at: 10.3))
        #expect(result.state == .idle)
        #expect(result.effect == .finishRecording)
    }

    @Test func releaseBeforeMinimumHoldCancels() {
        let result = Machine.transition(from: .recording(startedAt: 10), on: .keyUp(at: 10.29))
        #expect(result.state == .idle)
        #expect(result.effect == .cancelRecording(.tooShort))
    }

    @Test func escapeWhileRecordingCancels() {
        let result = Machine.transition(from: .recording(startedAt: 10), on: .escape)
        #expect(result.state == .idle)
        #expect(result.effect == .cancelRecording(.escape))
    }

    @Test func releaseAfterEscapeDoesNothing() {
        let cancelled = Machine.transition(from: .recording(startedAt: 10), on: .escape)
        let result = Machine.transition(from: cancelled.state, on: .keyUp(at: 12))
        #expect(result.state == .idle)
        #expect(result.effect == nil)
    }

    @Test func escapeWhileIdleDoesNothing() {
        let result = Machine.transition(from: .idle, on: .escape)
        #expect(result.state == .idle)
        #expect(result.effect == nil)
    }

    @Test func repeatedKeyDownKeepsOriginalStart() {
        let result = Machine.transition(from: .recording(startedAt: 10), on: .keyDown(at: 11))
        #expect(result.state == .recording(startedAt: 10))
        #expect(result.effect == nil)
    }

    @Test func customMinimumHoldIsRespected() {
        let result = Machine.transition(from: .recording(startedAt: 0), on: .keyUp(at: 0.5), minimumHold: 1)
        #expect(result.effect == .cancelRecording(.tooShort))
    }
}

@Suite struct ModifierKeyTests {
    @Test func rightOptionIsKeyCode61() {
        #expect(ModifierKey.rightOption.keyCode == 61)
    }

    @Test func defaultKeyIsFn() {
        #expect(ModifierKey.defaultKey == .function)
        #expect(ModifierKey.function.keyCode == 63)
        #expect(ModifierKey.function.isPressed(rawFlags: 0x80_0000))
        #expect(!ModifierKey.function.isPressed(rawFlags: 0x40))
    }

    @Test func rightOptionPressedOnlyWhenItsOwnBitIsSet() {
        let leftOptionOnly: UInt = 0x80000 | 0x20
        let rightOption: UInt = 0x80000 | 0x40
        #expect(!ModifierKey.rightOption.isPressed(rawFlags: leftOptionOnly))
        #expect(ModifierKey.rightOption.isPressed(rawFlags: rightOption))
        #expect(!ModifierKey.rightOption.isPressed(rawFlags: 0))
    }

    @Test func lookupByKeyCode() {
        #expect(ModifierKey.key(forKeyCode: 54) == .rightCommand)
        #expect(ModifierKey.key(forKeyCode: 0) == nil)
    }
}
