import XCTest

final class Pass12BugHuntTests: XCTestCase {
    private var utc: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    func testMidnightToMidnightDateRangeIncludesEntireEndDay() {
        let dec9Midnight = utc.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 0, minute: 0))!
        let dec9Afternoon = utc.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 14, minute: 30))!
        let dec10Midnight = utc.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 0, minute: 0))!

        let entries = [
            EntryValue(id: UUID(), amount: Decimal(10), timestamp: dec9Afternoon, note: "During Dec 9"),
            EntryValue(id: UUID(), amount: Decimal(20), timestamp: dec10Midnight, note: "Start of Dec 10")
        ]

        // Same-day midnight-to-midnight range (as Shortcuts passes for "Dec 9 to Dec 9")
        let matched = LedgerCalculator.entriesInDateRange(
            entries: entries,
            startDate: dec9Midnight,
            endDate: dec9Midnight,
            calendar: utc
        )
        XCTAssertEqual(matched.count, 1)
        XCTAssertEqual(matched[0].amount, Decimal(10))
    }

    func testExplicitNonMidnightTimeRangeRemainsExact() {
        let start = utc.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 9, minute: 0))!
        let mid = utc.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 12, minute: 0))!
        let end = utc.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 17, minute: 0))!
        let late = utc.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 19, minute: 0))!

        let entries = [
            EntryValue(id: UUID(), amount: Decimal(5), timestamp: mid, note: "In window"),
            EntryValue(id: UUID(), amount: Decimal(9), timestamp: late, note: "After window")
        ]

        let matched = LedgerCalculator.entriesInDateRange(
            entries: entries,
            startDate: start,
            endDate: end,
            calendar: utc
        )
        XCTAssertEqual(matched.count, 1)
        XCTAssertEqual(matched[0].amount, Decimal(5))
    }
}
