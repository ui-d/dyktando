import AppKit
import DyktandoCore
import SwiftUI

/// State behind the floating pill: what it shows and the recent input levels.
@MainActor
final class PillModel: ObservableObject {
    enum Mode: Equatable {
        case recording
        case processing
    }

    static let barCount = 14

    @Published var mode: Mode = .recording
    @Published private(set) var levels: [Float] = Array(repeating: 0, count: barCount)

    func push(level: Float) {
        levels = Array(levels.dropFirst()) + [level]
    }

    func resetLevels() {
        levels = Array(repeating: 0, count: Self.barCount)
    }
}

private struct PillView: View {
    @ObservedObject var model: PillModel

    var body: some View {
        HStack(spacing: 10) {
            switch model.mode {
            case .recording:
                Circle().fill(Color.red).frame(width: 8, height: 8)
                HStack(spacing: 3) {
                    ForEach(Array(model.levels.enumerated()), id: \.offset) { _, level in
                        Capsule()
                            .fill(Color.white)
                            .frame(width: 3, height: 4 + CGFloat(level) * 20)
                    }
                }
                .frame(height: 24)
                .animation(.easeOut(duration: 0.08), value: model.levels)
            case .processing:
                ProgressView()
                    .controlSize(.small)
                    .colorScheme(.dark)
                Text("Transcribing…")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white)
            }
        }
        .padding(.horizontal, 16)
        .frame(width: RecordingPill.size.width, height: RecordingPill.size.height)
        .background(Capsule().fill(Color.black.opacity(0.85)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.15), lineWidth: 1))
    }
}

/// A small pill at the bottom centre of the screen while recording or transcribing.
/// It is a non-activating panel that ignores the mouse, so it never takes focus.
@MainActor
final class RecordingPill {
    static let size = CGSize(width: 150, height: 40)
    private static let bottomMargin: CGFloat = 28

    private let model = PillModel()
    private let panel: NSPanel

    init() {
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: Self.size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.contentView = NSHostingView(rootView: PillView(model: model))
        self.panel = panel
    }

    func update(phase: DictationPhase) {
        switch phase {
        case .recording:
            model.resetLevels()
            model.mode = .recording
            show()
        case .processing:
            model.mode = .processing
            show()
        case .idle, .loadingModel, .modelFailed:
            panel.orderOut(nil)
        }
    }

    func push(level: Float) {
        model.push(level: level)
    }

    private func show() {
        // Use the screen under the pointer, which is where the user is working.
        let pointer = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(pointer) } ?? NSScreen.main
        guard let frame = screen?.visibleFrame else { return }
        let origin = NSPoint(x: frame.midX - Self.size.width / 2, y: frame.minY + Self.bottomMargin)
        panel.setFrameOrigin(origin)
        panel.orderFrontRegardless()
        Log.pipeline.info(
            "Pill shown at \(Int(origin.x)),\(Int(origin.y)); visible \(self.panel.isVisible), on active space \(self.panel.isOnActiveSpace), screens \(NSScreen.screens.count)"
        )
    }
}
