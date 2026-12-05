import Foundation

/// Decides whether a recording is too quiet to be worth transcribing.
/// Whisper invents text when given silence, so silent recordings are skipped entirely.
public struct SilenceGate: Equatable, Sendable {
    /// About -54 dBFS: above the noise floor of a quiet room, below soft speech.
    public static let defaultThreshold: Float = 0.002

    public let threshold: Float

    public init(threshold: Float = defaultThreshold) {
        self.threshold = threshold
    }

    public func isSilent(_ samples: [Float]) -> Bool {
        AudioLevel.rms(samples) < threshold
    }
}
