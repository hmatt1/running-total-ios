import SwiftData
import XCTest

final class BugHuntRegressionTests: XCTestCase {
    private let usLocale = Locale(identifier: "en_US")
    private let deLocale = Locale(identifier: "de_DE")

    private func makeCalendar(secondsFromGMT: Int) -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: secondsFromGMT)!
        cal.locale = usLocale
        return cal
    }

    // MARK: - Bug 1: Negative & signed zero formatting

    func testNegativeZeroIsNeverFormatted() {
        let tinyNeg = Decimal(string: "-0.004")!
        XCTAssertEqual(DecimalFormatting.formatTotal(tinyNeg, precision: .two, locale: usLocale), "0.00")
        XCTAssertEqual(DecimalFormatting.formatSigned(tinyNeg, precision: .two, locale: usLocale), "0.00")

        let negPointFour = Decimal(string: "-0.4")!
        XCTAssertEqual(DecimalFormatting.formatTotal(negPointFour, precision: .zero, locale: usLocale), "0")
        XCTAssertEqual(DecimalFormatting.formatSigned(negPointFour, precision: .zero, locale: usLocale), "0")

        let tinyPos = Decimal(string: "0.004")!
        XCTAssertEqual(DecimalFormatting.formatSigned(tinyPos, precision: .two, locale: usLocale), "0.00")

        let negRoundsNonZero = Decimal(string: "-0.006")!
        XCTAssertEqual(DecimalFormatting.formatTotal(negRoundsNonZero, precision: .two, locale: usLocale), "−0.01")
    }

    // MARK: - Bug 2 & 3: ResetPeriodCalculator timezone & cross-year week titles

    func testResetPeriodTitlesRespectCalendarTimeZone() {
        // 2026-12-07 00:00:00 UTC is Dec 6 in America/Chicago, but must format as Dec 7 in UTC calendar.
        let utc = makeCalendar(secondsFromGMT: 0)
        let mon = utc.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: 12))!
        let weekPeriod = ResetPeriodCalculator.period(
            for: mon,
            cadence: .weekly,
            weeklyStartDay: 2,
            referenceNow: mon,
            calendar: utc
        )
        XCTAssertEqual(weekPeriod.title, "Week of Dec 7")

        let monthPeriod = ResetPeriodCalculator.period(
            for: mon,
            cadence: .monthly,
            monthlyStartDay: 1,
            referenceNow: mon,
            calendar: utc
        )
        XCTAssertEqual(monthPeriod.title, "December 2026")
    }

    func testWeekTitleIncludesYearForPriorYear() {
        let utc = makeCalendar(secondsFromGMT: 0)
        let refNow = utc.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 12))!
        let priorYearDay = utc.date(from: DateComponents(year: 2025, month: 12, day: 8, hour: 12))!
        let period = ResetPeriodCalculator.period(
            for: priorYearDay,
            cadence: .weekly,
            weeklyStartDay: 2,
            referenceNow: refNow,
            calendar: utc
        )
        XCTAssertEqual(period.title, "Week of Dec 8, 2025")
    }

    // MARK: - Bug 4: Localized decimal separator in KeypadEngine display

    func testKeypadDisplayUsesLocaleDecimalSeparator() {
        var engine = KeypadEngine(allowsDecimal: true)
        engine.appendDigit(1)
        engine.appendDigit(2)
        engine.appendDecimalPoint()
        engine.appendDigit(5)

        XCTAssertEqual(engine.displayInputString(locale: usLocale), "+12.5")
        XCTAssertEqual(engine.displayInputString(locale: deLocale), "+12,5")
    }

    // MARK: - Bug 5: Locale-aware user numeric parsing (no 12,50 -> 1250 corruption)

    func testLocaleAwareDecimalParsingPreservesEuropeanCommasAndUSGrouping() {
        XCTAssertEqual(DecimalCodec.parseUserInput("12,50", locale: deLocale), Decimal(string: "12.50"))
        XCTAssertEqual(DecimalCodec.parseUserInput("1.234,50", locale: deLocale), Decimal(string: "1234.50"))
        XCTAssertEqual(DecimalCodec.parseUserInput("1,234.50", locale: usLocale), Decimal(string: "1234.50"))
        XCTAssertEqual(DecimalCodec.parseUserInput("12.50", locale: usLocale), Decimal(string: "12.50"))

        XCTAssertEqual(DecimalCodec.parseSignedUserInput("+ 8", locale: usLocale), Decimal(8))
        XCTAssertEqual(DecimalCodec.parseSignedUserInput("− 5,25", locale: deLocale), Decimal(string: "-5.25"))
        XCTAssertEqual(DecimalCodec.parseSignedUserInput("-12.5", locale: usLocale), Decimal(string: "-12.5"))
    }

    // MARK: - Bug 6: Moving an entry out of a period must not leave the old period negative

    func testEditingEntryToNewPeriodChecksOldPeriodNonNegativeInvariant() {
        let utc = makeCalendar(secondsFromGMT: 0)
        let today = utc.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 12))!
        let yesterday = utc.date(from: DateComponents(year: 2026, month: 12, day: 8, hour: 12))!

        let entryA = EntryValue(id: UUID(), amount: Decimal(10), timestamp: today, note: "")
        let entryB = EntryValue(id: UUID(), amount: Decimal(-8), timestamp: today.addingTimeInterval(60), note: "")

        // Moving entryA (+10) to yesterday would leave today at -8!
        let violates = LedgerCalculator.wouldEditViolateNonNegative(
            allEntries: [entryA, entryB],
            editingID: entryA.id,
            newAmount: Decimal(10),
            newTimestamp: yesterday,
            allowNegativeTotals: false,
            cadence: .daily,
            calendar: utc
        )
        XCTAssertTrue(violates)

        // Keeping entryA on today with +8 leaves today at 0 (valid)
        let validEdit = LedgerCalculator.wouldEditViolateNonNegative(
            allEntries: [entryA, entryB],
            editingID: entryA.id,
            newAmount: Decimal(8),
            newTimestamp: today,
            allowNegativeTotals: false,
            cadence: .daily,
            calendar: utc
        )
        XCTAssertFalse(validEdit)
    }

    // MARK: - Bug 7: Target progress handles NaN & exact boundaries safely

    func testTargetProgressHandlesEdgeValuesAndNaN() {
        XCTAssertEqual(LedgerCalculator.targetProgress(total: Decimal.nan, target: Decimal(100)), 0.0)
        XCTAssertNil(LedgerCalculator.targetProgress(total: Decimal(50), target: Decimal.nan))
        XCTAssertNil(LedgerCalculator.targetProgress(total: Decimal(50), target: Decimal(0)))
        XCTAssertEqual(LedgerCalculator.targetProgress(total: Decimal(100), target: Decimal(100)), 1.0)
        XCTAssertEqual(LedgerCalculator.targetProgress(total: Decimal(0), target: Decimal(100)), 0.0)
    }

    // MARK: - Bug 8: NaN amount rejected by RunningTotalStore.logEntry

    func testNaNAmountRejectedByStore() throws {
        let container = RunningTotalStore.makeContainer(inMemory: true)
        let context = ModelContext(container)
        let counter = Counter(name: "Test")
        context.insert(counter)
        try context.save()

        XCTAssertThrowsError(try RunningTotalStore.logEntry(for: counter, amount: Decimal.nan, in: context)) { err in
            XCTAssertEqual(err as? RunningTotalStoreError, .zeroAmount)
        }
        XCTAssertEqual(counter.activeEntries.count, 0)
    }
}
