import Foundation

/// Seconds spent in each stage between key release and paste.
public struct StageTimings: Equatable, Codable, Sendable {
    public let audioStop: TimeInterval
    public let transcription: TimeInterval
    /// Nil when cleanup was off or skipped.
    public let cleanup: TimeInterval?
    public let paste: TimeInterval

    public init(audioStop: TimeInterval, transcription: TimeInterval, cleanup: TimeInterval?, paste: TimeInterval) {
        self.audioStop = audioStop
        self.transcription = transcription
        self.cleanup = cleanup
        self.paste = paste
    }

    public var total: TimeInterval {
        audioStop + transcription + (cleanup ?? 0) + paste
    }

    public var summary: String {
        func ms(_ seconds: TimeInterval) -> String { String(format: "%.0f ms", seconds * 1000) }
        let cleanupText = cleanup.map(ms) ?? "off"
        return "audio stop \(ms(audioStop)), transcription \(ms(transcription)), cleanup \(cleanupText), paste \(ms(paste)), total \(ms(total))"
    }
}
