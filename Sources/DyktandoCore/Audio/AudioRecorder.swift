import AVFoundation
import CoreAudio
import Foundation

public enum AudioRecorderError: Error, LocalizedError {
    case noInputDevice
    case converterUnavailable
    case alreadyRecording

    public var errorDescription: String? {
        switch self {
        case .noInputDevice: return "No microphone input is available."
        case .converterUnavailable: return "Could not convert microphone audio to 16 kHz mono."
        case .alreadyRecording: return "A recording is already in progress."
        }
    }
}

/// Records the default input with AVAudioEngine and converts it to 16 kHz mono Float32.
/// Audio is held in memory only and never written to disk.
public final class AudioRecorder: @unchecked Sendable {
    public static let sampleRate: Double = 16_000

    // A fresh engine per recording, so device changes (AirPods connecting, a new
    // microphone choice) never leave a stale configuration behind.
    private var engine = AVAudioEngine()
    private let lock = NSLock()
    private var samples: [Float] = []
    private var isRecording = false

    /// UID of the microphone to record from; nil follows the system default input.
    /// If that microphone is not connected, the system default is used instead.
    public var preferredDeviceUID: String?

    /// Called on the audio thread with the RMS of each converted buffer.
    public var onLevel: (@Sendable (Float) -> Void)?

    public init() {}

    public func start() throws {
        lock.lock()
        let wasRecording = isRecording
        lock.unlock()
        guard !wasRecording else { throw AudioRecorderError.alreadyRecording }

        let engine = AVAudioEngine()
        self.engine = engine
        let input = engine.inputNode
        if let uid = preferredDeviceUID, let device = AudioInputDevices.device(uid: uid) {
            Self.select(device: device, on: input)
        }
        let inputFormat = input.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else {
            throw AudioRecorderError.noInputDevice
        }
        guard
            let targetFormat = AVAudioFormat(
                commonFormat: .pcmFormatFloat32,
                sampleRate: Self.sampleRate,
                channels: 1,
                interleaved: false
            ),
            let converter = AVAudioConverter(from: inputFormat, to: targetFormat)
        else {
            throw AudioRecorderError.converterUnavailable
        }

        lock.lock()
        samples = []
        samples.reserveCapacity(Int(Self.sampleRate) * 30)
        lock.unlock()

        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 2048, format: inputFormat) { [weak self] buffer, _ in
            self?.handle(buffer: buffer, converter: converter, targetFormat: targetFormat)
        }

        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            throw error
        }

        lock.lock()
        isRecording = true
        lock.unlock()
    }

    /// Stops recording and returns everything captured since `start()`.
    @discardableResult
    public func stop() -> [Float] {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        lock.lock()
        defer { lock.unlock() }
        isRecording = false
        let captured = samples
        samples = []
        return captured
    }

    private static func select(device: AudioInputDevice, on input: AVAudioInputNode) {
        guard let unit = input.audioUnit else { return }
        var deviceID = device.deviceID
        let status = AudioUnitSetProperty(
            unit,
            kAudioOutputUnitProperty_CurrentDevice,
            kAudioUnitScope_Global,
            0,
            &deviceID,
            UInt32(MemoryLayout<AudioDeviceID>.size)
        )
        if status != noErr {
            Log.audio.error("Could not select microphone \(device.name, privacy: .public) (status \(status)); using the system default")
        }
    }

    private func handle(buffer: AVAudioPCMBuffer, converter: AVAudioConverter, targetFormat: AVAudioFormat) {
        let ratio = targetFormat.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64
        guard let output = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: capacity) else { return }

        var consumed = false
        var conversionError: NSError?
        let status = converter.convert(to: output, error: &conversionError) { _, inputStatus in
            if consumed {
                inputStatus.pointee = .noDataNow
                return nil
            }
            consumed = true
            inputStatus.pointee = .haveData
            return buffer
        }
        guard status != .error, conversionError == nil,
              let channel = output.floatChannelData?[0], output.frameLength > 0
        else { return }

        let chunk = Array(UnsafeBufferPointer(start: channel, count: Int(output.frameLength)))
        lock.lock()
        samples.append(contentsOf: chunk)
        lock.unlock()
        onLevel?(AudioLevel.rms(chunk))
    }
}
