import Foundation
import CoreML
import WhisperKit

/// Which chip runs each half of the model. Measured on an M1 Pro, the choice moves latency by ~0.5 s.
public struct ComputePlan: Equatable, Sendable {
    public enum Unit: String, CaseIterable, Sendable {
        case neuralEngine = "ane"
        case gpu

        var coreML: MLComputeUnits {
            switch self {
            case .neuralEngine: return .cpuAndNeuralEngine
            case .gpu: return .cpuAndGPU
            }
        }
    }

    public let encoder: Unit
    public let decoder: Unit

    public init(encoder: Unit = .neuralEngine, decoder: Unit = .neuralEngine) {
        self.encoder = encoder
        self.decoder = decoder
    }
}

public enum TranscriberError: Error, LocalizedError {
    case notLoaded

    public var errorDescription: String? {
        switch self {
        case .notLoaded: return "The speech model is not loaded yet."
        }
    }
}

/// Owns the WhisperKit pipeline: downloads the model once, loads it, and keeps it warm.
/// Every `transcribe` call is independent; nothing from a previous recording is fed back in.
public actor Transcriber {
    private var pipeline: WhisperKit?
    public private(set) var loadedModel: String?

    public init() {}

    public var isLoaded: Bool { pipeline != nil }

    /// Downloads (if needed) and loads `preferred`, falling back to `fallback` when that fails.
    /// `progress` reports the download fraction (0...1) of whichever model is being fetched.
    public func load(
        preferred: String = WhisperModel.primary,
        fallback: String? = nil,
        modelsDirectory: URL = AppPaths.modelsDirectory,
        compute: ComputePlan = ComputePlan(),
        progress: @escaping @Sendable (String, Double) -> Void = { _, _ in }
    ) async throws {
        do {
            try await loadModel(preferred, modelsDirectory: modelsDirectory, compute: compute, progress: progress)
        } catch {
            let fallback = fallback ?? WhisperModel.fallback(for: preferred)
            guard fallback != preferred else { throw error }
            Log.transcription.error("Loading \(preferred) failed (\(error.localizedDescription)); trying \(fallback)")
            try await loadModel(fallback, modelsDirectory: modelsDirectory, compute: compute, progress: progress)
        }
    }

    private func loadModel(
        _ model: String,
        modelsDirectory: URL,
        compute: ComputePlan,
        progress: @escaping @Sendable (String, Double) -> Void
    ) async throws {
        try AppPaths.ensureDirectory(modelsDirectory)
        let folder = try await WhisperKit.download(
            variant: model,
            downloadBase: modelsDirectory,
            progressCallback: { progress(model, $0.fractionCompleted) }
        )
        let config = WhisperKitConfig(
            model: model,
            modelFolder: folder.path,
            computeOptions: ModelComputeOptions(
                audioEncoderCompute: compute.encoder.coreML,
                textDecoderCompute: compute.decoder.coreML
            ),
            verbose: false,
            logLevel: .error,
            prewarm: true,
            load: true,
            download: false
        )
        pipeline = try await WhisperKit(config)
        loadedModel = model
    }

    /// Runs a short low-level noise clip (silence is skipped by the pipeline) through the model so the first real dictation is not slow.
    public func warmUp() async {
        let noise = (0..<Int(AudioRecorder.sampleRate * 2)).map { _ in Float.random(in: -0.01...0.01) }
        _ = try? await transcribe(samples: noise, language: .en, promptHint: nil)
    }

    /// - Parameters:
    ///   - samples: 16 kHz mono Float32 audio.
    ///   - promptHint: Optional vocabulary hint (dictionary terms) passed to Whisper as a prompt.
    public func transcribe(
        samples: [Float],
        language: DictationLanguage,
        promptHint: String?
    ) async throws -> TranscriptionOutput {
        guard let pipeline else { throw TranscriberError.notLoaded }

        var options = DecodingOptions(
            task: .transcribe,
            language: language.whisperCode,
            temperature: 0,
            usePrefillPrompt: true,
            detectLanguage: language == .auto,
            skipSpecialTokens: true,
            withoutTimestamps: false
        )
        options.promptTokens = promptTokens(for: promptHint, pipeline: pipeline)

        let started = Date()
        let results = try await pipeline.transcribe(audioArray: samples, decodeOptions: options)
        let seconds = Date().timeIntervalSince(started)

        let segments = results.flatMap(\.segments).map {
            TranscriptSegment(
                text: $0.text,
                noSpeechProbability: $0.noSpeechProb,
                averageLogProbability: $0.avgLogprob
            )
        }
        return TranscriptionOutput(
            segments: segments,
            detectedLanguage: results.first?.language,
            seconds: seconds,
            encodingSeconds: results.reduce(0) { $0 + $1.timings.encoding },
            decodedTokens: Int(results.reduce(0) { $0 + $1.timings.totalDecodingLoops })
        )
    }

    private func promptTokens(for hint: String?, pipeline: WhisperKit) -> [Int]? {
        guard let hint, !hint.isEmpty, let tokenizer = pipeline.tokenizer else { return nil }
        let specialBegin = tokenizer.specialTokens.specialTokenBegin
        let tokens = tokenizer.encode(text: " " + hint).filter { $0 < specialBegin }
        return tokens.isEmpty ? nil : tokens
    }
}
