import Foundation

/// Removes text Whisper is likely to have invented: low-confidence segments and
/// known hallucinated phrases from the blocklist.
public struct HallucinationFilter: Equatable, Sendable {
    public static let defaultMaxNoSpeechProbability: Float = 0.6
    public static let defaultMinAverageLogProbability: Float = -1.0

    public enum DropReason: Equatable, Sendable {
        case noSpeech
        case lowConfidence
        case blocklisted
    }

    public struct Dropped: Equatable, Sendable {
        public let text: String
        public let reason: DropReason
    }

    public struct Result: Equatable, Sendable {
        public let text: String
        public let dropped: [Dropped]
    }

    public let maxNoSpeechProbability: Float
    public let minAverageLogProbability: Float
    private let blockedPhrases: Set<String>

    public init(
        blocklist: [String],
        maxNoSpeechProbability: Float = defaultMaxNoSpeechProbability,
        minAverageLogProbability: Float = defaultMinAverageLogProbability
    ) {
        self.maxNoSpeechProbability = maxNoSpeechProbability
        self.minAverageLogProbability = minAverageLogProbability
        self.blockedPhrases = Set(blocklist.map(Self.normalize).filter { !$0.isEmpty })
    }

    public func filter(_ segments: [TranscriptSegment]) -> Result {
        let outcomes = segments.map(evaluate)
        let text = outcomes
            .map(\.kept)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return Result(text: text, dropped: outcomes.flatMap(\.dropped))
    }

    private func evaluate(_ segment: TranscriptSegment) -> (kept: String, dropped: [Dropped]) {
        let text = segment.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return ("", []) }
        if segment.noSpeechProbability > maxNoSpeechProbability {
            return ("", [Dropped(text: text, reason: .noSpeech)])
        }
        if segment.averageLogProbability < minAverageLogProbability {
            return ("", [Dropped(text: text, reason: .lowConfidence)])
        }
        if blockedPhrases.contains(Self.normalize(text)) {
            return ("", [Dropped(text: text, reason: .blocklisted)])
        }
        // A hallucinated phrase can also sit inside a segment as its own sentence.
        let sentences = Self.sentences(in: text)
        let blocked = sentences.filter { blockedPhrases.contains(Self.normalize($0)) }
        guard !blocked.isEmpty else { return (text, []) }
        let kept = sentences
            .filter { !blockedPhrases.contains(Self.normalize($0)) }
            .joined(separator: " ")
        return (kept, blocked.map { Dropped(text: $0, reason: .blocklisted) })
    }

    /// Case-insensitive, punctuation-insensitive form used for exact matching.
    static func normalize(_ text: String) -> String {
        let scalars = text.lowercased().unicodeScalars.map { scalar -> Character in
            CharacterSet.alphanumerics.contains(scalar) ? Character(scalar) : " "
        }
        return String(scalars)
            .split(separator: " ", omittingEmptySubsequences: true)
            .joined(separator: " ")
    }

    /// Splits on sentence-ending punctuation followed by whitespace, keeping the punctuation.
    /// "Amara.org" stays whole because its dot is not followed by a space.
    static func sentences(in text: String) -> [String] {
        let terminators: Set<Character> = [".", "!", "?", "…"]
        var sentences: [String] = []
        var current = ""
        var previous: Character?
        for character in text {
            if character.isWhitespace, let previous, terminators.contains(previous) {
                sentences.append(current)
                current = ""
            } else {
                current.append(character)
            }
            previous = character
        }
        sentences.append(current)
        return sentences
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }
}
