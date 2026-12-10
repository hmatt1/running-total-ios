import XCTest

final class ResetPeriodCalculatorTests: XCTestCase {
    private var utcCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    private func makeDate(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        utcCalendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    func testMonthlyClampsThirtyFirstInFebruaryAndLeapYear() {
        let febNonLeap = ResetPeriodCalculator.clampedMonthDate(year: 2025, month: 2, day: 31, calendar: utcCalendar)
        XCTAssertEqual(utcCalendar.component(.day, from: febNonLeap), 28)

        let febLeap = ResetPeriodCalculator.clampedMonthDate(year: 2024, month: 2, day: 31, calendar: utcCalendar)
        XCTAssertEqual(utcCalendar.component(.day, from: febLeap), 29)

        let april = ResetPeriodCalculator.clampedMonthDate(year: 2026, month: 4, day: 31, calendar: utcCalendar)
        XCTAssertEqual(utcCalendar.component(.day, from: april), 30)
    }

    func testWeeklyStartDayBoundary() {
        // 2026-12-09 is a Wednesday (weekday = 4). With Monday start (weekday = 2), week starts 2026-12-07.
        let wed = makeDate(2026, 12, 9)
        let period = ResetPeriodCalculator.period(
            for: wed,
            cadence: .weekly,
            weeklyStartDay: 2,
            referenceNow: wed,
            calendar: utcCalendar
        )
        XCTAssertEqual(period.start, makeDate(2026, 12, 7, hour: 0))
        XCTAssertEqual(period.end, makeDate(2026, 12, 14, hour: 0))
    }

    func testBackdatedEntryOutsideCurrentDailyPeriod() {
        let today = makeDate(2026, 12, 9, hour: 15)
        let yesterday = makeDate(2026, 12, 8, hour: 20)
        XCTAssertTrue(ResetPeriodCalculator.isInCurrentPeriod(today, cadence: .daily, asOf: today, calendar: utcCalendar))
        XCTAssertFalse(ResetPeriodCalculator.isInCurrentPeriod(yesterday, cadence: .daily, asOf: today, calendar: utcCalendar))
        XCTAssertTrue(ResetPeriodCalculator.isInCurrentPeriod(yesterday, cadence: .never, asOf: today, calendar: utcCalendar))
    }
}
