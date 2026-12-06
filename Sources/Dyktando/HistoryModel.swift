import DyktandoCore
import Foundation

/// Loads the archive and runs the History window's search off the main thread.
@MainActor
final class HistoryModel: ObservableObject {
    @Published private(set) var total = 0
    @Published private(set) var results: [ArchivedEntry] = []
    @Published private(set) var appNames: [String] = []
    @Published private(set) var lastError: String?
    @Published var text = "" { didSet { search(debounced: true) } }
    @Published var app: String? { didSet { search(debounced: false) } }
    @Published var period: HistoryPeriod = .all { didSet { search(debounced: false) } }

    /// Wait for a pause in typing before searching a large archive.
    private static let typingPause = Duration.milliseconds(150)

    private let store: HistoryStore
    private var items: [ArchivedEntry] = []
    private var loadTask: Task<Void, Never>?
    private var searchTask: Task<Void, Never>?

    init(store: HistoryStore) {
        self.store = store
    }

    func reload() {
        loadTask?.cancel()
        loadTask = Task {
            let archived = await store.archived()
            guard !Task.isCancelled else { return }
            items = archived
            total = archived.count
            appNames = HistoryQuery.appNames(in: archived.map(\.entry))
            // A filter for an app that no longer has entries would hide everything.
            if let app, !appNames.contains(app) { self.app = nil }
            search(debounced: false)
        }
    }

    /// Writes the dictations currently listed to a Markdown file.
    func export(to url: URL) {
        let document = MarkdownExport.document(entries: results.map(\.entry))
        do {
            try document.write(to: url, atomically: true, encoding: .utf8)
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    func delete(_ item: ArchivedEntry) {
        change { try await $0.remove(item) }
    }

    func deleteAll() {
        change { try await $0.removeAll() }
    }

    private func change(_ operation: @escaping (HistoryStore) async throws -> Any) {
        Task {
            do {
                _ = try await operation(store)
                lastError = nil
            } catch {
                lastError = error.localizedDescription
            }
            // Line numbers shift after a deletion, so always load them again.
            reload()
        }
    }

    private func search(debounced: Bool) {
        searchTask?.cancel()
        let query = HistoryQuery(text: text, app: app, from: period.start())
        let items = items
        searchTask = Task {
            if debounced { try? await Task.sleep(for: Self.typingPause) }
            guard !Task.isCancelled else { return }
            let found = await Task.detached {
                items.filter { query.matches($0.entry) }.sorted { $0.entry.date > $1.entry.date }
            }.value
            guard !Task.isCancelled else { return }
            results = found
        }
    }
}
