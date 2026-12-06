import AppKit
import AVFoundation
import DyktandoCore

/// What the app is doing right now; drives the menu bar icon.
enum DictationPhase: Equatable {
    case loadingModel(String)
    case modelFailed(String)
    case idle
    case recording
    case processing
}

/// The core loop: hotkey → record → transcribe → paste.
@MainActor
final class DictationController {
    private(set) var phase: DictationPhase = .loadingModel("Loading model…") {
        didSet { if phase != oldValue { onPhaseChange?(phase) } }
    }
    private(set) var lastDictation: String? {
        didSet { onLastDictationChange?(lastDictation) }
    }

    var onPhaseChange: ((DictationPhase) -> Void)?
    var onLastDictationChange: ((String?) -> Void)?
    /// While true, dictation works as usual but nothing is written to the archive.
    var offTheRecord = false
    /// Input level (0...1) while recording, delivered on the main actor.
    var onLevel: ((Float) -> Void)?

    private let settings: AppSettings
    private let apiKey: APIKeyModel

    private let recorder = AudioRecorder()
    private let transcriber = Transcriber()
    private let inserter = PasteboardInserter(pasteboard: SystemPasteboard(), keystroke: SystemPasteKeystroke())
    private let cleanupClient = CleanupClient()
    private let silenceGate = SilenceGate()
    /// Nil when the archive key could not be read; nothing is archived then.
    private let history: HistoryStore?
    private let dailyNotes = DailyNoteWriter()
    private let dictionaryFile = TermListFile.dictionary
    private let blocklistFile = TermListFile.blocklist
    /// Starting and stopping the audio engine can take hundreds of milliseconds (longer with
    /// Bluetooth), so it runs here, in order, and never blocks the main thread.
    private let audioQueue = DispatchQueue(label: "work.letdawid.dyktando.audio", qos: .userInteractive)
    private let startSound = NSSound(named: "Tink")
    private var hotkeyState: HotkeyStateMachine.State = .idle
    private var isCapturing = false

    init(settings: AppSettings, apiKey: APIKeyModel, history: HistoryStore?) {
        self.settings = settings
        self.apiKey = apiKey
        self.history = history
        for file in [dictionaryFile, blocklistFile] {
            do {
                try file.createIfMissing()
            } catch {
                Log.pipeline.error("Could not create \(file.url.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }
        prepareMicrophone()
        recorder.onLevel = { [weak self] rms in
            let level = AudioLevel.meterLevel(rms)
            Task { @MainActor in self?.onLevel?(level) }
        }
    }

    // MARK: Model

    func loadModel() {
        phase = .loadingModel("Loading model…")
        let model = settings.model
        let reportDownload: @Sendable (Double) -> Void = { [weak self] fraction in
            guard fraction < 1 else { return }
            let text = String(format: "Downloading model %.0f%%", fraction * 100)
            Task { @MainActor in self?.reportDownload(text) }
        }
        Task {
            do {
                try await transcriber.load(preferred: model) { _, fraction in reportDownload(fraction) }
                phase = .loadingModel("Warming up…")
                await transcriber.warmUp()
                let loaded = await transcriber.loadedModel ?? model
                Log.pipeline.notice("Model ready: \(loaded, privacy: .public)")
                phase = .idle
            } catch {
                Log.pipeline.error("Model load failed: \(error.localizedDescription, privacy: .public)")
                phase = .modelFailed(error.localizedDescription)
            }
        }
    }

    private func reportDownload(_ text: String) {
        if case .loadingModel = phase { phase = .loadingModel(text) }
    }

    /// Builds the audio engine for the chosen microphone in the background.
    func prepareMicrophone() {
        let uid = settings.inputDeviceUID
        audioQueue.async { [recorder] in
            recorder.preferredDeviceUID = uid
            recorder.prepare()
        }
    }

    // MARK: Hotkey

    func handle(_ event: HotkeyStateMachine.Event) {
        let transition = HotkeyStateMachine.transition(from: hotkeyState, on: event)
        hotkeyState = transition.state
        switch transition.effect {
        case .startRecording: startRecording()
        case .finishRecording: finishRecording()
        case .cancelRecording: cancelRecording()
        case nil: break
        }
    }

    private func startRecording() {
        guard phase == .idle else {
            // Still loading or busy with the previous dictation.
            NSSound.beep()
            return
        }
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            Log.audio.error("Microphone permission missing")
            NSSound.beep()
            return
        }
        isCapturing = true
        phase = .recording
        recorder.preferredDeviceUID = settings.inputDeviceUID
        audioQueue.async { [recorder, weak self] in
            let started = Date()
            do {
                try recorder.start()
                let seconds = Date().timeIntervalSince(started)
                Task { @MainActor in self?.recordingDidStart(after: seconds) }
            } catch {
                let message = error.localizedDescription
                Task { @MainActor in self?.recordingFailedToStart(message) }
            }
        }
    }

    private func recordingDidStart(after seconds: TimeInterval) {
        let active = AudioInputDevices.runningNames().joined(separator: ", ")
        Log.audio.notice("Microphone ready in \(seconds * 1000, format: .fixed(precision: 0)) ms; recording from: \(active, privacy: .public)")
        // Only cue the user if they are still holding the key.
        guard isCapturing, settings.startSoundEnabled else { return }
        startSound?.stop()
        startSound?.play()
    }

    private func recordingFailedToStart(_ message: String) {
        Log.audio.error("Could not start recording: \(message, privacy: .public)")
        NSSound.beep()
        guard isCapturing else { return }
        isCapturing = false
        phase = .idle
    }

    private func cancelRecording() {
        guard isCapturing else { return }
        isCapturing = false
        audioQueue.async { [recorder] in recorder.stop() }
        phase = .idle
    }

    private func finishRecording() {
        guard isCapturing else { return }
        isCapturing = false
        phase = .processing

        Task {
            let stopStarted = Date()
            // Queued behind the start, so a quick release still stops a fully started engine.
            let samples = await withCheckedContinuation { continuation in
                audioQueue.async { [recorder] in
                    continuation.resume(returning: recorder.stopCapturing())
                    // Releasing the microphone is slow; do it after the samples are handed over.
                    recorder.shutDown()
                }
            }
            let audioStop = Date().timeIntervalSince(stopStarted)
            await process(samples: samples, audioStop: audioStop)
            phase = .idle
        }
    }

    // MARK: Pipeline

    private func process(samples: [Float], audioStop: TimeInterval) async {
        // Guard 1: never hand silence to Whisper; that is where it invents phrases.
        guard !silenceGate.isSilent(samples) else {
            let level = AudioLevel.decibels(AudioLevel.rms(samples))
            Log.pipeline.notice("Skipped: recording is silent (\(level, format: .fixed(precision: 1)) dBFS)")
            return
        }

        let dictionary = dictionaryFile.read()
        let hint = settings.whisperHintEnabled ? DefaultDictionary.joined(dictionary) : nil
        let output: TranscriptionOutput
        do {
            output = try await transcriber.transcribe(samples: samples, language: settings.language, promptHint: hint)
        } catch {
            Log.pipeline.error("Transcription failed: \(error.localizedDescription, privacy: .public)")
            NSSound.beep()
            return
        }

        // Guards 2 and 3: drop low-confidence segments and blocklisted phrases.
        let filtered = HallucinationFilter(blocklist: blocklistFile.read()).filter(output.segments)
        for dropped in filtered.dropped {
            Log.pipeline.notice("Dropped segment (\(String(describing: dropped.reason), privacy: .public))")
        }
        let raw = filtered.text
        guard !raw.isEmpty else {
            Log.pipeline.notice("Empty transcript; nothing pasted")
            return
        }

        var text = raw
        var cleanedText: String?
        var cleanupSeconds: TimeInterval?
        if settings.cleanupEnabled {
            let cleanup = await cleanupClient.clean(transcript: raw, dictionary: dictionary, apiKey: apiKey.key)
            text = cleanup.text
            if let failure = cleanup.failure {
                Log.pipeline.notice("Cleanup skipped, pasting raw text: \(String(describing: failure), privacy: .public)")
            } else {
                cleanedText = cleanup.text
                cleanupSeconds = cleanup.seconds
            }
        }
        guard !text.isEmpty else {
            Log.pipeline.notice("Cleanup returned empty text; nothing pasted")
            return
        }
        lastDictation = text

        let pasteStarted = Date()
        let outcome = inserter.paste(text)
        let timings = StageTimings(
            audioStop: audioStop,
            transcription: output.seconds,
            cleanup: cleanupSeconds,
            paste: Date().timeIntervalSince(pasteStarted)
        )
        Log.pipeline.notice("Dictation: \(timings.summary, privacy: .public)")
        let policy = ArchivePolicy(
            historyEnabled: settings.historyEnabled,
            offTheRecord: offTheRecord,
            excludedApps: settings.excludedApps
        )
        // Read the frontmost app once, and check it before reading the window title, so an
        // excluded app is never queried and the policy and the entry describe the same app.
        let frontApp = NSWorkspace.shared.frontmostApplication
        if policy.shouldArchive(bundleID: frontApp?.bundleIdentifier) {
            // Read right after the paste: late enough not to delay the text, early enough that
            // the window that received it still has focus.
            let entry = HistoryEntry(
                date: Date(),
                rawText: raw,
                cleanedText: cleanedText,
                timings: timings,
                context: frontApp.map(FocusContext.capture)
            )
            if let history {
                Task {
                    do {
                        try await history.append(entry)
                    } catch {
                        Log.pipeline.error("Could not write history: \(error.localizedDescription, privacy: .public)")
                    }
                }
            }
            // The daily note follows the same rules as the archive: nothing off the record or
            // from an excluded app ever reaches it.
            if settings.dailyNoteEnabled, let folder = settings.dailyNoteFolder {
                Task { [dailyNotes] in
                    do {
                        try await dailyNotes.append(entry, toFolder: URL(fileURLWithPath: folder, isDirectory: true))
                    } catch {
                        Log.pipeline.error("Could not write the daily note: \(error.localizedDescription, privacy: .public)")
                    }
                }
            }
        }

        switch outcome {
        case .pasted(let token):
            // Restore in the background so the next dictation is not held up.
            Task { await inserter.restore(token) }
        case .leftOnPasteboard:
            Log.pipeline.error("Could not post Cmd+V; text left on the pasteboard")
            NSSound.beep()
        case .nothingToInsert:
            break
        }
    }

    func copyLastDictation() {
        guard let lastDictation else { return }
        _ = SystemPasteboard().write(string: lastDictation)
    }
}
