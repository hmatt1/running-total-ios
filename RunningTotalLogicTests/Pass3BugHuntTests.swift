import SwiftData
import XCTest

final class Pass3BugHuntTests: XCTestCase {
    private var utc: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        cal.locale = Locale(identifier: "en_US")
        return cal
    }

    func testLogEntryNeverDuplicatesInCounterEntries() throws {
        let container = RunningTotalStore.makeContainer(inMemory: true)
        let context = ModelContext(container)

        let counter = Counter(name: "Budget", unitLabel: "$", unitPosition: .prefix, decimalPrecision: .two)
        context.insert(counter)
        try context.save()

        _ = try RunningTotalStore.logEntry(for: counter, amount: Decimal(string: "10.25")!, in: context)
        _ = try RunningTotalStore.logEntry(for: counter, amount: Decimal(string: "5.75")!, in: context)
        _ = try RunningTotalStore.logEntry(for: counter, amount: Decimal(string: "-3.00")!, in: context)

        XCTAssertEqual(counter.activeEntries.count, 3)
        XCTAssertEqual(LedgerCalculator.currentTotal(for: counter), Decimal(string: "13.00"))
    }

    func testAllThreeTimeframesOnMonthlyCounter() {
        let now = utc.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 14))!
        let earlierToday = utc.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 9))!
        let earlierThisMonth = utc.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 12))!
        let lastMonth = utc.date(from: DateComponents(year: 2026, month: 11, day: 28, hour: 12))!

        let entries = [
            EntryValue(id: UUID(), amount: Decimal(100), timestamp: lastMonth, note: ""),
            EntryValue(id: UUID(), amount: Decimal(40), timestamp: earlierThisMonth, note: ""),
            EntryValue(id: UUID(), amount: Decimal(12), timestamp: earlierToday, note: "")
        ]

        XCTAssertEqual(
            LedgerCalculator.total(entries: entries, timeframe: .today, cadence: .monthly, monthlyStartDay: 1, asOf: now, calendar: utc),
            Decimal(12)
        )
        XCTAssertEqual(
            LedgerCalculator.total(entries: entries, timeframe: .currentPeriod, cadence: .monthly, monthlyStartDay: 1, asOf: now, calendar: utc),
            Decimal(52)
        )
        XCTAssertEqual(
            LedgerCalculator.total(entries: entries, timeframe: .allTime, cadence: .monthly, monthlyStartDay: 1, asOf: now, calendar: utc),
            Decimal(152)
        )
    }

    func testYearBoundaryRolloverForDailyWeeklyMonthly() {
        let dec31 = utc.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 23, minute: 59))!
        let jan1 = utc.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 0, minute: 1))!

        // Daily rolls over at midnight Dec 31 -> Jan 1
        XCTAssertFalse(ResetPeriodCalculator.isInCurrentPeriod(dec31, cadence: .daily, asOf: jan1, calendar: utc))

        // Monthly (start day 1) rolls over Dec -> Jan
        XCTAssertFalse(ResetPeriodCalculator.isInCurrentPeriod(dec31, cadence: .monthly, monthlyStartDay: 1, asOf: jan1, calendar: utc))

        // Monthly (start day 15) stays in the same Dec 15..Jan 15 period across New Year
        XCTAssertTrue(ResetPeriodCalculator.isInCurrentPeriod(dec31, cadence: .monthly, monthlyStartDay: 15, asOf: jan1, calendar: utc))
    }

    func testSanitizationLimitsEnforced() {
        XCTAssertEqual(Counter.sanitizedName("   "), "Total")
        XCTAssertEqual(Counter.sanitizedName(String(repeating: "a", count: 55)).count, 40)
        XCTAssertEqual(Counter.sanitizedUnit("ounces123").count, 6)
        XCTAssertEqual(LedgerEntry.sanitizedNote(String(repeating: "x", count: 200)).count, 140)
    }

    func testLargeTwelveDigitAndTinyDecimalPrecision() {
        let big = Decimal(string: "999999999999")!
        let tiny = Decimal(string: "0.0000000001")!
        let now = utc.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 12))!
        let entries = [
            EntryValue(id: UUID(), amount: big, timestamp: now, note: ""),
            EntryValue(id: UUID(), amount: tiny, timestamp: now.addingTimeInterval(1), note: ""),
            EntryValue(id: UUID(), amount: -big, timestamp: now.addingTimeInterval(2), note: "")
        ]
        let sum = LedgerCalculator.currentTotal(entries: entries, cadence: .never, asOf: now, calendar: utc)
        XCTAssertEqual(sum, tiny)
    }
}
