import Foundation

/// Pure push-to-talk logic: hold to record, release to transcribe.
/// Holds shorter than `minimumHold` and Escape both cancel.
public enum HotkeyStateMachine {
    public static let defaultMinimumHold: TimeInterval = 0.3

    public enum State: Equatable, Sendable {
        case idle
        case recording(startedAt: TimeInterval)
    }

    public enum Event: Equatable, Sendable {
        case keyDown(at: TimeInterval)
        case keyUp(at: TimeInterval)
        case escape
    }

    public enum CancelReason: Equatable, Sendable {
        case tooShort
        case escape
    }

    public enum Effect: Equatable, Sendable {
        case startRecording
        case finishRecording
        case cancelRecording(CancelReason)
    }

    public struct Transition: Equatable, Sendable {
        public let state: State
        public let effect: Effect?
    }

    public static func transition(
        from state: State,
        on event: Event,
        minimumHold: TimeInterval = defaultMinimumHold
    ) -> Transition {
        switch (state, event) {
        case (.idle, .keyDown(let time)):
            return Transition(state: .recording(startedAt: time), effect: .startRecording)
        case (.recording(let startedAt), .keyUp(let time)):
            let effect: Effect = time - startedAt < minimumHold ? .cancelRecording(.tooShort) : .finishRecording
            return Transition(state: .idle, effect: effect)
        case (.recording, .escape):
            return Transition(state: .idle, effect: .cancelRecording(.escape))
        case (.idle, .keyUp), (.idle, .escape), (.recording, .keyDown):
            // Stray release, Escape outside a recording, or key repeat: nothing to do.
            return Transition(state: state, effect: nil)
        }
    }
}
