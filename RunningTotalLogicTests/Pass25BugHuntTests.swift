import SwiftData
import XCTest

final class Pass25BugHuntTests: XCTestCase {
    func testParseUserInputRejectsDoubleSignsLikePlusMinus() {
        let us = Locale(identifier: "en_US")
        let de = Locale(identifier: "de_DE")

        XCTAssertNil(DecimalCodec.parseUserInput("+-5", locale: us))
        XCTAssertNil(DecimalCodec.parseUserInput("+−5", locale: us))
        XCTAssertNil(DecimalCodec.parseUserInput("-+5", locale: us))
        XCTAssertNil(DecimalCodec.parseUserInput("++5", locale: us))
        XCTAssertNil(DecimalCodec.parseUserInput("+-5,5", locale: de))

        XCTAssertEqual(DecimalCodec.parseUserInput("+5", locale: us), Decimal(5))
        XCTAssertEqual(DecimalCodec.parseUserInput("-5", locale: us), Decimal(-5))
        XCTAssertEqual(DecimalCodec.parseUserInput("−5", locale: us), Decimal(-5))
    }

    func testDecimalCodecEncodeNeverWritesNaN() {
        XCTAssertEqual(DecimalCodec.encode(.nan), "0")
        XCTAssertEqual(DecimalCodec.decode(DecimalCodec.encode(.nan)), Decimal(0))
    }

    func testMidnightDSTTimezonePeriodsAlignToStartOfDay() {
        // America/Havana springs forward at midnight (00:00 -> 01:00) on the 2nd Sunday of March
        guard let havanaTZ = TimeZone(identifier: "America/Havana") else { return }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = havanaTZ

        // March 8, 2026 is DST spring-forward day in America/Havana (00:00 doesn't exist, startOfDay is 01:00)
        let dstDay = cal.date(from: DateComponents(year: 2026, month: 3, day: 8, hour: 12))!
        let dailyPeriod = ResetPeriodCalculator.period(for: dstDay, cadence: .daily, referenceNow: dstDay, calendar: cal)

        // Next day March 9 at 00:15 must NOT be in March 8's daily period
        let march9Early = cal.date(from: DateComponents(year: 2026, month: 3, day: 9, hour: 0, minute: 15))!
        XCTAssertFalse(dailyPeriod.contains(march9Early))
        XCTAssertEqual(dailyPeriod.end, cal.startOfDay(for: march9Early))

        // Weekly period starting on Monday (2) containing March 8 must start at true 00:00 of Monday March 2
        let weeklyPeriod = ResetPeriodCalculator.period(for: dstDay, cadence: .weekly, weeklyStartDay: 2, referenceNow: dstDay, calendar: cal)
        let march2Early = cal.date(from: DateComponents(year: 2026, month: 3, day: 2, hour: 0, minute: 15))!
        XCTAssertTrue(weeklyPeriod.contains(march2Early))
        XCTAssertEqual(weeklyPeriod.start, cal.startOfDay(for: march2Early))
    }

    func testTryRestoreEntryBlocksNegativeTotalWhenCounterChanged() throws {
        let container = RunningTotalStore.makeContainer(inMemory: true)
        let context = ModelContext(container)

        let counter = Counter(name: "Water", allowNegativeTotals: false)
        context.insert(counter)
        try context.save()

        _ = try RunningTotalStore.logEntry(for: counter, amount: Decimal(10), in: context)
        let sub1 = try RunningTotalStore.logEntry(for: counter, amount: Decimal(-8), in: context)

        // Delete -8 (total becomes 10), then log another -8 (total becomes 2)
        try RunningTotalStore.trySoftDeleteEntry(sub1, in: context)
        _ = try RunningTotalStore.logEntry(for: counter, amount: Decimal(-8), in: context)

        // Restoring the deleted -8 would drop total to -6 -> must be blocked
        XCTAssertThrowsError(try RunningTotalStore.tryRestoreEntry(sub1, in: context)) { err in
            XCTAssertEqual(err as? RunningTotalStoreError, .negativeTotalBlocked)
        }
        XCTAssertTrue(sub1.isSoftDeleted)
    }
}
