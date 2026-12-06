import DyktandoCore
import Foundation

/// One archive entry with a stable identity: its position in the file.
struct HistoryItem: Identifiable, Sendable {
    let id: Int
    let entry: HistoryEntry
}

/// Loads the archive and runs the History window's search off the main thread.
@MainActor
final class HistoryModel: ObservableObject {
    @Published private(set) var total = 0
    @Published private(set) var results: [HistoryItem] = []
    @Published private(set) var appNames: [String] = []
    @Published var text = "" { didSet { search(debounced: true) } }
    @Published var app: String? { didSet { search(debounced: false) } }
    @Published var period: HistoryPeriod = .all { didSet { search(debounced: false) } }

    /// Wait for a pause in typing before searching a large archive.
    private static let typingPause = Duration.milliseconds(150)

    private let store: HistoryStore
    private var items: [HistoryItem] = []
    private var loadTask: Task<Void, Never>?
    private var searchTask: Task<Void, Never>?

    init(store: HistoryStore) {
        self.store = store
    }

    func reload() {
        loadTask?.cancel()
        loadTask = Task {
            let entries = await store.entries()
            guard !Task.isCancelled else { return }
            items = entries.enumerated().map { HistoryItem(id: $0.offset, entry: $0.element) }
            total = entries.count
            appNames = HistoryQuery.appNames(in: entries)
            search(debounced: false)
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
