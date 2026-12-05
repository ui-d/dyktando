import Foundation

/// A modifier key usable as the push-to-talk key. `flagsChanged` events only say that
/// "some" modifier changed, so each key carries the flag bit that tells us whether
/// this specific key (e.g. right, not left, Option) is currently down.
public struct ModifierKey: Equatable, Hashable, Codable, Sendable, Identifiable {
    public let keyCode: UInt16
    public let name: String
    /// Bit in the event's raw modifier flags that is set while this key is held.
    public let flagMask: UInt

    public var id: UInt16 { keyCode }

    public static let rightOption = ModifierKey(keyCode: 61, name: "Right Option", flagMask: 0x40)
    public static let rightCommand = ModifierKey(keyCode: 54, name: "Right Command", flagMask: 0x10)
    public static let rightControl = ModifierKey(keyCode: 62, name: "Right Control", flagMask: 0x2000)
    public static let rightShift = ModifierKey(keyCode: 60, name: "Right Shift", flagMask: 0x04)
    public static let function = ModifierKey(keyCode: 63, name: "Fn (Globe)", flagMask: 0x80_0000)

    public static let all: [ModifierKey] = [function, rightOption, rightCommand, rightControl, rightShift]
    public static let defaultKey = function

    public static let escapeKeyCode: UInt16 = 53

    public static func key(forKeyCode keyCode: UInt16) -> ModifierKey? {
        all.first { $0.keyCode == keyCode }
    }

    public func isPressed(rawFlags: UInt) -> Bool {
        rawFlags & flagMask != 0
    }
}
