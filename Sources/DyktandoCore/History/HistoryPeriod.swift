import Foundation

/// A date filter for the archive.
public enum HistoryPeriod: String, CaseIterable, Identifiable, Sendable {
    case all
    case today
    case last7Days
    case last30Days

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .all: "All time"
        case .today: "Today"
        case .last7Days: "Last 7 days"
        case .last30Days: "Last 30 days"
        }
    }

    /// The earliest date in the period, or nil for no lower bound. Day-based periods start at
    /// midnight, and "last N days" includes today.
    public func start(now: Date = Date(), calendar: Calendar = .current) -> Date? {
        let today = calendar.startOfDay(for: now)
        switch self {
        case .all: return nil
        case .today: return today
        case .last7Days: return calendar.date(byAdding: .day, value: -6, to: today)
        case .last30Days: return calendar.date(byAdding: .day, value: -29, to: today)
        }
    }
}
