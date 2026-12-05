import Foundation
import Testing
@testable import DyktandoCore

@Suite struct AudioLevelTests {
    @Test func rmsOfEmptyBufferIsZero() {
        #expect(AudioLevel.rms([]) == 0)
    }

    @Test func rmsOfConstantSignalIsItsMagnitude() {
        #expect(abs(AudioLevel.rms([0.5, -0.5, 0.5, -0.5]) - 0.5) < 0.0001)
    }

    @Test func decibelsFloorsSilence() {
        #expect(AudioLevel.decibels(0) == -100)
    }

    @Test func meterLevelIsClampedToUnitRange() {
        #expect(AudioLevel.meterLevel(0) == 0)
        #expect(AudioLevel.meterLevel(1) == 1)
    }

    @Test func meterLevelIsHalfwayAtMinus30Decibels() {
        let rms = Float(pow(10.0, -30.0 / 20.0))
        #expect(abs(AudioLevel.meterLevel(rms) - 0.5) < 0.001)
    }

    @Test func fullScaleIsZeroDecibels() {
        #expect(abs(AudioLevel.decibels(1)) < 0.0001)
    }
}

@Suite struct TranscriptionOutputTests {
    @Test func textJoinsTrimmedNonEmptySegments() {
        let output = TranscriptionOutput(
            segments: [
                TranscriptSegment(text: " Cześć ", noSpeechProbability: 0, averageLogProbability: 0),
                TranscriptSegment(text: "   ", noSpeechProbability: 0, averageLogProbability: 0),
                TranscriptSegment(text: "hello", noSpeechProbability: 0, averageLogProbability: 0),
            ],
            detectedLanguage: "pl",
            seconds: 0.1
        )
        #expect(output.text == "Cześć hello")
    }

    @Test func autoLanguageHasNoWhisperCode() {
        #expect(DictationLanguage.auto.whisperCode == nil)
        #expect(DictationLanguage.pl.whisperCode == "pl")
    }
}
