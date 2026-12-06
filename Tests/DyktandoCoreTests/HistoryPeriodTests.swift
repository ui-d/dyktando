import Foundation
import Testing
@testable import DyktandoCore

@Suite struct HistoryPeriodTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Warsaw")!
        return calendar
    }

    private func date(_ day: Int, hour: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
    }

    @Test func allTimeHasNoStart() {
        #expect(HistoryPeriod.all.start(now: date(6, hour: 15), calendar: calendar) == nil)
    }

    @Test func todayStartsAtMidnight() {
        #expect(HistoryPeriod.today.start(now: date(6, hour: 15), calendar: calendar) == date(6))
    }

    @Test func lastSevenDaysIncludesToday() {
        #expect(HistoryPeriod.last7Days.start(now: date(10, hour: 9), calendar: calendar) == date(4))
    }

    @Test func lastThirtyDaysIncludesToday() {
        #expect(HistoryPeriod.last30Days.start(now: date(30, hour: 23), calendar: calendar) == date(1))
    }
}
