import XCTest

final class Pass4BugHuntTests: XCTestCase {
    func testDSTSpringForwardAndFallBackDailyPeriodsAreContiguous() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/Chicago")!
        cal.locale = Locale(identifier: "en_US")

        // 2026-03-08 is US DST spring-forward (23-hour day)
        let springDay = cal.date(from: DateComponents(year: 2026, month: 3, day: 8, hour: 12))!
        let nextDay = cal.date(from: DateComponents(year: 2026, month: 3, day: 9, hour: 0, minute: 1))!
        let pSpring = ResetPeriodCalculator.period(for: springDay, cadence: .daily, referenceNow: springDay, calendar: cal)
        let pNext = ResetPeriodCalculator.period(for: nextDay, cadence: .daily, referenceNow: springDay, calendar: cal)
        XCTAssertEqual(pSpring.end, pNext.start)
        XCTAssertEqual(pSpring.end.timeIntervalSince(pSpring.start), 23 * 3600, accuracy: 1)

        // 2026-11-01 is US DST fall-back (25-hour day)
        let fallDay = cal.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 12))!
        let afterFall = cal.date(from: DateComponents(year: 2026, month: 11, day: 2, hour: 0, minute: 1))!
        let pFall = ResetPeriodCalculator.period(for: fallDay, cadence: .daily, referenceNow: fallDay, calendar: cal)
        let pAfterFall = ResetPeriodCalculator.period(for: afterFall, cadence: .daily, referenceNow: fallDay, calendar: cal)
        XCTAssertEqual(pFall.end, pAfterFall.start)
        XCTAssertEqual(pFall.end.timeIntervalSince(pFall.start), 25 * 3600, accuracy: 1)
    }

    func testMonthlyCadenceDay31PartitionsContiguouslyAcrossFebruary() {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!

        let feb27 = utc.date(from: DateComponents(year: 2025, month: 2, day: 27, hour: 23))!
        let feb28 = utc.date(from: DateComponents(year: 2025, month: 2, day: 28, hour: 0))!
        let mar30 = utc.date(from: DateComponents(year: 2025, month: 3, day: 30, hour: 23))!
        let mar31 = utc.date(from: DateComponents(year: 2025, month: 3, day: 31, hour: 0))!

        let p1 = ResetPeriodCalculator.period(for: feb27, cadence: .monthly, monthlyStartDay: 31, referenceNow: feb28, calendar: utc)
        let p2 = ResetPeriodCalculator.period(for: feb28, cadence: .monthly, monthlyStartDay: 31, referenceNow: feb28, calendar: utc)
        let p2End = ResetPeriodCalculator.period(for: mar30, cadence: .monthly, monthlyStartDay: 31, referenceNow: feb28, calendar: utc)
        let p3 = ResetPeriodCalculator.period(for: mar31, cadence: .monthly, monthlyStartDay: 31, referenceNow: feb28, calendar: utc)

        XCTAssertEqual(p1.end, p2.start)
        XCTAssertEqual(p2.start, p2End.start)
        XCTAssertEqual(p2.end, p3.start)
    }

    func testKeypadComplexEditSequences() {
        var engine = KeypadEngine(allowsDecimal: true)
        engine.appendDecimalPoint()
        XCTAssertEqual(engine.rawText, "0.")
        XCTAssertFalse(engine.isSubmittable)

        engine.backspace()
        XCTAssertEqual(engine.rawText, "0")
        engine.backspace()
        XCTAssertTrue(engine.isEmpty)

        // Fill to 12 digits, block decimal, backspace to 11, allow decimal + 1 digit, block 13th
        for _ in 0..<12 { engine.appendDigit(9) }
        engine.appendDecimalPoint()
        XCTAssertFalse(engine.rawText.contains("."))

        engine.backspace()
        engine.appendDecimalPoint()
        engine.appendDigit(5)
        engine.appendDigit(6) // blocked (already 12 digits)
        XCTAssertEqual(engine.rawText, "99999999999.5")
        XCTAssertEqual(engine.digitCount, 12)

        // Switching to integer counter truncates fractional part cleanly
        engine.configure(allowsDecimal: false)
        XCTAssertEqual(engine.rawText, "99999999999")
    }
}
