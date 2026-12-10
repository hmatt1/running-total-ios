import XCTest

final class LedgerCalculatorTests: XCTestCase {
    private var utcCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    private func makeDate(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        utcCalendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    func testExactBaseTenDecimalArithmeticHasNoFloatDrift() {
        let now = makeDate(2026, 12, 9)
        let entries = [
            EntryValue(id: UUID(), amount: Decimal(string: "0.1")!, timestamp: now, note: ""),
            EntryValue(id: UUID(), amount: Decimal(string: "0.2")!, timestamp: now.addingTimeInterval(60), note: "")
        ]
        let sum = LedgerCalculator.currentTotal(entries: entries, cadence: .never, asOf: now, calendar: utcCalendar)
        XCTAssertEqual(sum, Decimal(string: "0.3")!)
        XCTAssertEqual(DecimalCodec.encode(sum), "0.3")
    }

    func testGroupedHistoryRunningBalancesAndCadenceRegrouping() {
        let day1 = makeDate(2026, 12, 8, hour: 9)
        let day2a = makeDate(2026, 12, 9, hour: 9)
        let day2b = makeDate(2026, 12, 9, hour: 14)

        let entries = [
            EntryValue(id: UUID(), amount: Decimal(10), timestamp: day1, note: "First"),
            EntryValue(id: UUID(), amount: Decimal(5), timestamp: day2a, note: "Second"),
            EntryValue(id: UUID(), amount: Decimal(-2), timestamp: day2b, note: "Third")
        ]

        // Lifetime (.never): cumulative across days
        let lifetimeSections = LedgerCalculator.groupedHistory(
            entries: entries,
            cadence: .never,
            referenceNow: day2b,
            calendar: utcCalendar
        )
        XCTAssertEqual(lifetimeSections.count, 2)
        XCTAssertEqual(lifetimeSections[0].closingSum, Decimal(13))
        XCTAssertEqual(lifetimeSections[0].rows[0].runningTotal, Decimal(13))
        XCTAssertEqual(lifetimeSections[0].rows[1].runningTotal, Decimal(15))
        XCTAssertEqual(lifetimeSections[1].closingSum, Decimal(10))

        // Daily cadence: resets each day dynamically without mutating underlying entries
        let dailySections = LedgerCalculator.groupedHistory(
            entries: entries,
            cadence: .daily,
            referenceNow: day2b,
            calendar: utcCalendar
        )
        XCTAssertEqual(dailySections.count, 2)
        XCTAssertEqual(dailySections[0].closingSum, Decimal(3))
        XCTAssertEqual(dailySections[1].closingSum, Decimal(10))
    }

    func testTargetProgressClampsBetweenZeroAndOne() {
        XCTAssertNil(LedgerCalculator.targetProgress(total: Decimal(10), target: nil))
        XCTAssertEqual(LedgerCalculator.targetProgress(total: Decimal(-5), target: Decimal(100)), 0.0)
        XCTAssertEqual(LedgerCalculator.targetProgress(total: Decimal(50), target: Decimal(100)), 0.5)
        XCTAssertEqual(LedgerCalculator.targetProgress(total: Decimal(150), target: Decimal(100)), 1.0)
    }

    func testNonNegativeGuardBlocksDropBelowZero() {
        let now = makeDate(2026, 12, 9)
        let entries = [EntryValue(id: UUID(), amount: Decimal(10), timestamp: now, note: "")]
        XCTAssertTrue(
            LedgerCalculator.wouldViolateNonNegative(
                entries: entries,
                adding: Decimal(-15),
                at: now,
                allowNegativeTotals: false,
                cadence: .never,
                calendar: utcCalendar
            )
        )
        XCTAssertFalse(
            LedgerCalculator.wouldViolateNonNegative(
                entries: entries,
                adding: Decimal(-10),
                at: now,
                allowNegativeTotals: false,
                cadence: .never,
                calendar: utcCalendar
            )
        )
    }
}
