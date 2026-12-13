import XCTest

final class Pass29BugHuntTests: XCTestCase {
    func testTodayTimeframeAndDateRangeAndWidgetRefreshAlignToStartOfDayOnMidnightDST() {
        guard let havanaTZ = TimeZone(identifier: "America/Havana") else { return }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = havanaTZ

        // March 8, 2026: DST spring-forward at midnight in America/Havana (startOfDay is 01:00)
        let dstDayNoon = cal.date(from: DateComponents(year: 2026, month: 3, day: 8, hour: 12))!
        let dstDayStart = cal.startOfDay(for: dstDayNoon)
        let march9Early = cal.date(from: DateComponents(year: 2026, month: 3, day: 9, hour: 0, minute: 15))!

        let entries = [
            EntryValue(id: UUID(), amount: Decimal(10), timestamp: dstDayNoon, note: "DST day"),
            EntryValue(id: UUID(), amount: Decimal(25), timestamp: march9Early, note: "Next day early")
        ]

        // .today on March 8 must NOT include March 9 00:15
        let todayTotal = LedgerCalculator.total(
            entries: entries,
            timeframe: .today,
            cadence: .never,
            asOf: dstDayNoon,
            calendar: cal
        )
        XCTAssertEqual(todayTotal, Decimal(10))

        // entriesInDateRange for March 8 .. March 8 must NOT include March 9 00:15
        let rangeEntries = LedgerCalculator.entriesInDateRange(
            entries: entries,
            startDate: dstDayStart,
            endDate: dstDayStart,
            calendar: cal
        )
        XCTAssertEqual(rangeEntries.map(\.amount), [Decimal(10)])

        // Widget nextRefreshDate must land at March 9 00:00, not 01:00
        let nextRefresh = WidgetSnapshotLoader.nextRefreshDate(after: dstDayNoon, calendar: cal)
        XCTAssertEqual(nextRefresh, cal.startOfDay(for: march9Early))
    }
}
