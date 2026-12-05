import AppKit
import DyktandoCore

/// Watches the push-to-talk modifier and Escape, system-wide and inside our own windows,
/// and turns them into state machine events.
@MainActor
final class HotkeyMonitor {
    var key: ModifierKey = .defaultKey
    var onEvent: ((HotkeyStateMachine.Event) -> Void)?

    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var isKeyDown = false

    /// Installs the monitors, replacing any previous ones.
    func start() {
        stop()
        let mask: NSEvent.EventTypeMask = [.flagsChanged, .keyDown]
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
            return event
        }
    }

    func stop() {
        [globalMonitor, localMonitor].compactMap { $0 }.forEach(NSEvent.removeMonitor)
        globalMonitor = nil
        localMonitor = nil
        isKeyDown = false
    }

    private func handle(_ event: NSEvent) {
        switch event.type {
        case .flagsChanged where event.keyCode == key.keyCode:
            let pressed = key.isPressed(rawFlags: event.modifierFlags.rawValue)
            guard pressed != isKeyDown else { return }
            isKeyDown = pressed
            onEvent?(pressed ? .keyDown(at: event.timestamp) : .keyUp(at: event.timestamp))
        case .keyDown where event.keyCode == ModifierKey.escapeKeyCode:
            onEvent?(.escape)
        default:
            break
        }
    }
}
