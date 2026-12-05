import CoreAudio
import Foundation

public struct AudioInputDevice: Equatable, Hashable, Identifiable, Sendable {
    public let deviceID: AudioDeviceID
    /// Stable across reboots and reconnects; this is what Settings stores.
    public let uid: String
    public let name: String

    public var id: String { uid }
}

/// Lists the microphones Core Audio knows about.
public enum AudioInputDevices {
    public static func all() -> [AudioInputDevice] {
        deviceIDs().compactMap { deviceID in
            guard hasInputStreams(deviceID),
                  let uid = stringProperty(deviceID, kAudioDevicePropertyDeviceUID),
                  let name = stringProperty(deviceID, kAudioObjectPropertyName)
            else { return nil }
            return AudioInputDevice(deviceID: deviceID, uid: uid, name: name)
        }
    }

    /// The system's current default input, or nil when there is none.
    public static func defaultInputDeviceID() -> AudioDeviceID? {
        var propertyAddress = address(kAudioHardwarePropertyDefaultInputDevice)
        var deviceID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &propertyAddress, 0, nil, &size, &deviceID)
        return status == noErr && deviceID != 0 ? deviceID : nil
    }

    public static func device(uid: String) -> AudioInputDevice? {
        all().first { $0.uid == uid }
    }

    /// Names of the microphones that some process is recording from right now.
    public static func runningNames() -> [String] {
        all().filter { isRunning($0.deviceID) }.map(\.name)
    }

    private static func isRunning(_ deviceID: AudioDeviceID) -> Bool {
        var propertyAddress = address(kAudioDevicePropertyDeviceIsRunningSomewhere)
        var running: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        let status = AudioObjectGetPropertyData(deviceID, &propertyAddress, 0, nil, &size, &running)
        return status == noErr && running != 0
    }

    private static func address(
        _ selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func deviceIDs() -> [AudioDeviceID] {
        var propertyAddress = address(kAudioHardwarePropertyDevices)
        let system = AudioObjectID(kAudioObjectSystemObject)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &propertyAddress, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &propertyAddress, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }

    private static func hasInputStreams(_ deviceID: AudioDeviceID) -> Bool {
        var propertyAddress = address(kAudioDevicePropertyStreams, scope: kAudioDevicePropertyScopeInput)
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(deviceID, &propertyAddress, 0, nil, &size) == noErr && size > 0
    }

    private static func stringProperty(_ deviceID: AudioDeviceID, _ selector: AudioObjectPropertySelector) -> String? {
        var propertyAddress = address(selector)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = withUnsafeMutablePointer(to: &value) {
            AudioObjectGetPropertyData(deviceID, &propertyAddress, 0, nil, &size, $0)
        }
        guard status == noErr, let value else { return nil }
        return value.takeRetainedValue() as String
    }
}
