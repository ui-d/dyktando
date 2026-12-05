import AppKit

/// Dyktando's own menu bar mark: five sound bars whose heights trace the letter D.
enum StatusIcon {
    enum Style {
        /// Solid template image that follows the menu bar colour.
        case idle
        /// Solid red while recording.
        case recording
        /// Faded bars while loading or transcribing.
        case busy
    }

    private static let size = NSSize(width: 18, height: 16)
    private static let barWidth: CGFloat = 2.4
    private static let barGap: CGFloat = 1.2
    /// Bar heights from the stem of the D to the tip of its bowl.
    private static let barHeights: [CGFloat] = [14, 14, 12, 9, 4.5]

    static func image(_ style: Style, description: String) -> NSImage {
        let image = NSImage(size: size, flipped: false) { bounds in
            let color: NSColor
            switch style {
            case .idle: color = .black
            case .recording: color = .systemRed
            case .busy: color = NSColor.black.withAlphaComponent(0.45)
            }
            color.setFill()

            let totalWidth = CGFloat(barHeights.count) * barWidth + CGFloat(barHeights.count - 1) * barGap
            var x = (bounds.width - totalWidth) / 2
            for height in barHeights {
                let bar = NSRect(x: x, y: (bounds.height - height) / 2, width: barWidth, height: height)
                NSBezierPath(roundedRect: bar, xRadius: barWidth / 2, yRadius: barWidth / 2).fill()
                x += barWidth + barGap
            }
            return true
        }
        image.isTemplate = style != .recording
        image.accessibilityDescription = description
        return image
    }
}
