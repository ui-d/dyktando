import Foundation

public enum DictationLanguage: String, CaseIterable, Codable, Sendable {
    case auto
    case pl
    case en

    /// Whisper language code, or nil to let the model detect it.
    public var whisperCode: String? {
        self == .auto ? nil : rawValue
    }
}

/// One decoded segment with the confidence signals the hallucination guards need.
public struct TranscriptSegment: Equatable, Codable, Sendable {
    public let text: String
    public let noSpeechProbability: Float
    public let averageLogProbability: Float

    public init(text: String, noSpeechProbability: Float, averageLogProbability: Float) {
        self.text = text
        self.noSpeechProbability = noSpeechProbability
        self.averageLogProbability = averageLogProbability
    }
}

public struct TranscriptionOutput: Equatable, Sendable {
    public let segments: [TranscriptSegment]
    public let detectedLanguage: String?
    /// Wall-clock time of the whole transcription call.
    public let seconds: TimeInterval
    /// Time spent in the audio encoder (a fixed cost per 30 s window).
    public let encodingSeconds: TimeInterval
    /// Decoder steps taken, including any prompt-hint tokens.
    public let decodedTokens: Int

    public init(
        segments: [TranscriptSegment],
        detectedLanguage: String?,
        seconds: TimeInterval,
        encodingSeconds: TimeInterval = 0,
        decodedTokens: Int = 0
    ) {
        self.segments = segments
        self.detectedLanguage = detectedLanguage
        self.seconds = seconds
        self.encodingSeconds = encodingSeconds
        self.decodedTokens = decodedTokens
    }

    public var text: String {
        segments
            .map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}

public enum WhisperModel {
    public static let compact = "large-v3-v20240930_626MB"
    public static let turbo = "large-v3-v20240930_turbo"

    /// The 626MB model is the default: on an M1 Pro it transcribes ~0.2-0.8 s faster than turbo.
    public static let primary = compact
    public static let all = [compact, turbo]

    /// The model to try when `model` cannot be downloaded or loaded.
    public static func fallback(for model: String) -> String {
        model == compact ? turbo : compact
    }
}
