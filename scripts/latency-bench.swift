// A stopwatch for dictation apps: measures the time from releasing the push-to-talk key to the
// text arriving in a text field. Works with any app whose push-to-talk key is a modifier
// (Fn, Option, Command, Control, Shift), so two apps can be compared the same way.
//
//   swift scripts/latency-bench.swift Dyktando
//   swift scripts/latency-bench.swift Handy
//
// Keep this window in front, hold the key, say a sentence, release. Each result is printed and
// appended to build/latency.csv. Close the window to see the summary.

import AppKit

struct Trial {
    let firstText: TimeInterval
    let lastText: TimeInterval
    let characters: Int
}

func median(_ values: [TimeInterval]) -> TimeInterval {
    let sorted = values.sorted()
    guard !sorted.isEmpty else { return 0 }
    let middle = sorted.count / 2
    return sorted.count % 2 == 1 ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2
}

func milliseconds(_ interval: TimeInterval) -> String { String(Int((interval * 1000).rounded())) }

@MainActor
final class Stopwatch: NSObject, NSApplicationDelegate, NSWindowDelegate, NSTextViewDelegate {
    /// Text is complete when nothing more arrives for this long (some apps type in pieces).
    private static let settleDelay: TimeInterval = 1.0
    /// A release with no text after this long is not a dictation.
    private static let giveUpDelay: TimeInterval = 20
    /// How often the keyboard state is read; also the precision of the measurement.
    private static let pollInterval: TimeInterval = 0.002
    private static let watchedModifiers: NSEvent.ModifierFlags = [.function, .option, .command, .control, .shift]

    private let label: String
    private let csvURL: URL
    private var window: NSWindow!
    private var textView: NSTextView!
    private var status: NSTextField!

    private var heldModifiers: NSEvent.ModifierFlags = []
    private var releasedAt: TimeInterval?
    private var firstTextAt: TimeInterval?
    private var lastTextAt: TimeInterval?
    private var settleTimer: Timer?
    private var clearing = false
    private var summarised = false
    private var trials: [Trial] = []

    init(label: String, csvURL: URL) {
        self.label = label
        self.csvURL = csvURL
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 300),
            styleMask: [.titled, .closable], backing: .buffered, defer: false
        )
        window.title = "Dictation stopwatch: \(label)"
        window.delegate = self

        status = NSTextField(wrappingLabelWithString: "Hold the push-to-talk key, say a sentence, release.")
        status.frame = NSRect(x: 16, y: 236, width: 528, height: 48)

        let scroll = NSScrollView(frame: NSRect(x: 16, y: 16, width: 528, height: 208))
        scroll.borderType = .bezelBorder
        textView = NSTextView(frame: scroll.bounds)
        textView.autoresizingMask = [.width]
        textView.font = .systemFont(ofSize: 14)
        // Corrections the system makes after the text arrives would count as late text.
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextCompletionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.isGrammarCheckingEnabled = false
        textView.delegate = self
        scroll.documentView = textView

        window.contentView?.addSubview(status)
        window.contentView?.addSubview(scroll)
        // Dictation apps paste with Cmd+V, which only works through an Edit menu.
        let mainMenu = NSMenu()
        let appItem = NSMenuItem()
        appItem.submenu = NSMenu()
        appItem.submenu?.addItem(withTitle: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        mainMenu.addItem(appItem)
        mainMenu.addItem(editItem)
        NSApp.mainMenu = mainMenu

        window.center()
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(textView)
        NSApp.activate(ignoringOtherApps: true)

        // Poll the keyboard state instead of listening for events: it works whichever app has
        // focus, and is not affected by another app handling the key first.
        let timer = Timer(timeInterval: Self.pollInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.pollModifiers() }
        }
        RunLoop.main.add(timer, forMode: .common)
    }

    /// A modifier was released when the new set is missing one that was held.
    private func pollModifiers() {
        let state = CGEventSource.flagsState(.combinedSessionState)
        let now = NSEvent.ModifierFlags(rawValue: UInt(state.rawValue)).intersection(Self.watchedModifiers)
        let released = !heldModifiers.subtracting(now).isEmpty
        heldModifiers = now
        // Once text has started arriving, later releases are the app's own paste keystroke.
        guard released, firstTextAt == nil else { return }
        releasedAt = ProcessInfo.processInfo.systemUptime
        status.stringValue = window.isKeyWindow
            ? "Released. Waiting for text…"
            : "Released, but this window is not in front: click in the text box, then dictate again."
    }

    func textDidChange(_ notification: Notification) {
        guard !clearing, !textView.string.isEmpty else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard let releasedAt, now - releasedAt < Self.giveUpDelay else {
            status.stringValue = "Text arrived without a key release first; not counted."
            print("Text arrived without a key release first; not counted.")
            clear()
            return
        }
        if firstTextAt == nil { firstTextAt = now }
        lastTextAt = now
        settleTimer?.invalidate()
        settleTimer = Timer.scheduledTimer(withTimeInterval: Self.settleDelay, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.finishTrial() }
        }
    }

    private func finishTrial() {
        guard let releasedAt, let firstTextAt, let lastTextAt else { return }
        let trial = Trial(
            firstText: firstTextAt - releasedAt, lastText: lastTextAt - releasedAt, characters: textView.string.count
        )
        trials.append(trial)
        let line = "\(label) #\(trials.count): \(milliseconds(trial.firstText)) ms to first text, "
            + "\(milliseconds(trial.lastText)) ms to last text, \(trial.characters) characters"
        print(line)
        status.stringValue = line + "\nMedian so far: \(milliseconds(median(trials.map(\.lastText)))) ms"
        appendToCSV(trial)
        clear()
    }

    private func clear() {
        clearing = true
        textView.string = ""
        clearing = false
        releasedAt = nil
        firstTextAt = nil
        lastTextAt = nil
    }

    private func appendToCSV(_ trial: Trial) {
        let row = "\(label),\(trials.count),\(milliseconds(trial.firstText)),\(milliseconds(trial.lastText)),\(trial.characters)\n"
        do {
            try FileManager.default.createDirectory(at: csvURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if !FileManager.default.fileExists(atPath: csvURL.path) {
                try Data("app,trial,first_text_ms,last_text_ms,characters\n".utf8).write(to: csvURL)
            }
            let handle = try FileHandle(forWritingTo: csvURL)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: Data(row.utf8))
        } catch {
            print("Could not write \(csvURL.path): \(error.localizedDescription)")
        }
    }

    func windowWillClose(_ notification: Notification) {
        guard !summarised else { return }
        summarised = true
        let times = trials.map(\.lastText)
        if times.isEmpty {
            print("\(label): no dictations measured.")
        } else {
            print("\(label): \(times.count) dictations, median \(milliseconds(median(times))) ms, "
                + "fastest \(milliseconds(times.min() ?? 0)) ms, slowest \(milliseconds(times.max() ?? 0)) ms")
            print("Saved to \(csvURL.path)")
        }
        NSApp.terminate(nil)
    }
}

let arguments = CommandLine.arguments.dropFirst()
guard let label = arguments.first, !label.contains(",") else {
    print("Usage: swift scripts/latency-bench.swift <app name>")
    exit(2)
}
let csvURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("build/latency.csv")
MainActor.assumeIsolated {
    let stopwatch = Stopwatch(label: label, csvURL: csvURL)
    let application = NSApplication.shared
    application.setActivationPolicy(.regular)
    application.delegate = stopwatch
    application.run()
}
