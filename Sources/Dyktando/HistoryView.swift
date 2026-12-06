import AppKit
import DyktandoCore
import SwiftUI
import UniformTypeIdentifiers

struct HistoryView: View {
    @ObservedObject var model: HistoryModel
    @State private var confirmingDeleteAll = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                TextField("Search dictations and window titles", text: $model.text)
                    .textFieldStyle(.roundedBorder)
                Picker("App", selection: $model.app) {
                    Text("All apps").tag(String?.none)
                    ForEach(model.appNames, id: \.self) { name in Text(name).tag(String?.some(name)) }
                }
                .labelsHidden()
                .fixedSize()
                Picker("Period", selection: $model.period) {
                    ForEach(HistoryPeriod.allCases) { period in Text(period.name).tag(period) }
                }
                .labelsHidden()
                .fixedSize()
            }
            .padding(12)

            Divider()

            if model.results.isEmpty {
                Text(model.total == 0 ? "No dictations saved yet." : "No dictations match.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(model.results) { item in
                    HistoryRow(entry: item.entry) { model.delete(item) }
                }
            }

            Divider()

            HStack {
                Text("\(model.results.count) of \(model.total) dictations")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                if let error = model.lastError {
                    Text(error).font(.callout).foregroundStyle(.red).lineLimit(1)
                }
                Spacer()
                Button("Export…", action: export)
                    .disabled(model.results.isEmpty)
                    .help("Save the listed dictations as a Markdown file")
                Button("Delete All…", role: .destructive) { confirmingDeleteAll = true }
                    .disabled(model.total == 0)
                Button("Reload", action: model.reload)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .frame(minWidth: 560, minHeight: 360)
        .confirmationDialog(
            "Delete all \(model.total) saved dictations?",
            isPresented: $confirmingDeleteAll
        ) {
            Button("Delete All", role: .destructive, action: model.deleteAll)
        } message: {
            Text("This cannot be undone.")
        }
    }
}

extension HistoryView {
    private func export() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        panel.nameFieldStringValue = "Dyktando \(MarkdownExport.dayName(for: Date())).md"
        panel.message = "The exported file is plain text, not encrypted."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.export(to: url)
    }
}

private struct HistoryRow: View {
    let entry: HistoryEntry
    let onDelete: () -> Void

    private var place: String {
        [entry.context?.appName, entry.context?.windowTitle].compactMap { $0 }.joined(separator: " · ")
    }

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(entry.date.formatted(date: .abbreviated, time: .shortened))
                    if !place.isEmpty {
                        Text(place).lineLimit(1).truncationMode(.middle)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                Text(entry.text)
                    .lineLimit(6)
                    .textSelection(.enabled)
            }
            Spacer(minLength: 8)
            Button("Copy") { _ = SystemPasteboard().write(string: entry.text) }
                .controlSize(.small)
            Button(action: onDelete) { Image(systemName: "trash") }
                .controlSize(.small)
                .help("Delete this dictation")
        }
        .padding(.vertical, 3)
    }
}

@MainActor
final class HistoryWindowController {
    private let window: NSWindow
    private let model: HistoryModel
    private var becameKeyObserver: NSObjectProtocol?

    init(store: HistoryStore) {
        let model = HistoryModel(store: store)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 680, height: 520),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Dyktando History"
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView: HistoryView(model: model))
        window.setContentSize(NSSize(width: 680, height: 520))
        self.window = window
        self.model = model
        // Pick up dictations made while the window was in the background.
        becameKeyObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main
        ) { [weak model] _ in
            Task { @MainActor in model?.reload() }
        }
    }

    func show() {
        if !window.isVisible { window.center() }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}
