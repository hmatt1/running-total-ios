import Foundation

public struct ResetPeriod: Equatable, Hashable, Sendable {
    public let start: Date
    public let end: Date
    public let title: String

    public init(start: Date, end: Date, title: String) {
        self.start = start
        self.end = end
        self.title = title
    }

    public func contains(_ date: Date) -> Bool {
        date >= start && date < end
    }
}

public enum ResetPeriodCalculator {
    public static func period(
        for date: Date,
        cadence: ResetCadence,
        weeklyStartDay: Int = 1,
        monthlyStartDay: Int = 1,
        referenceNow: Date = Date(),
        calendar: Calendar = .current
    ) -> ResetPeriod {
        switch cadence {
        case .never:
            let start = calendar.startOfDay(for: date)
            let rawEnd = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86400)
            let end = calendar.startOfDay(for: rawEnd)
            return ResetPeriod(start: start, end: end, title: dayTitle(for: start, referenceNow: referenceNow, calendar: calendar))

        case .daily:
            let start = calendar.startOfDay(for: date)
            let rawEnd = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86400)
            let end = calendar.startOfDay(for: rawEnd)
            return ResetPeriod(start: start, end: end, title: dayTitle(for: start, referenceNow: referenceNow, calendar: calendar))

        case .weekly:
            let clampedStart = min(max(weeklyStartDay, 1), 7)
            let dayStart = calendar.startOfDay(for: date)
            let weekday = calendar.component(.weekday, from: dayStart)
            let delta = (weekday - clampedStart + 7) % 7
            let rawStart = calendar.date(byAdding: .day, value: -delta, to: dayStart) ?? dayStart
            let start = calendar.startOfDay(for: rawStart)
            let rawEnd = calendar.date(byAdding: .day, value: 7, to: start) ?? start.addingTimeInterval(7 * 86400)
            let end = calendar.startOfDay(for: rawEnd)
            return ResetPeriod(start: start, end: end, title: weekTitle(for: start, referenceNow: referenceNow, calendar: calendar))

        case .monthly:
            let clampedDay = min(max(monthlyStartDay, 1), 31)
            let dayStart = calendar.startOfDay(for: date)
            let comps = calendar.dateComponents([.year, .month, .day], from: dayStart)
            let year = comps.year ?? 2026
            let month = comps.month ?? 1
            let currentMonthStart = clampedMonthDate(year: year, month: month, day: clampedDay, calendar: calendar)

            let start: Date
            let end: Date
            if dayStart >= currentMonthStart {
                start = currentMonthStart
                let nextMonth = month == 12 ? (year + 1, 1) : (year, month + 1)
                end = clampedMonthDate(year: nextMonth.0, month: nextMonth.1, day: clampedDay, calendar: calendar)
            } else {
                let prevMonth = month == 1 ? (year - 1, 12) : (year, month - 1)
                start = clampedMonthDate(year: prevMonth.0, month: prevMonth.1, day: clampedDay, calendar: calendar)
                end = currentMonthStart
            }
            return ResetPeriod(start: start, end: end, title: monthTitle(for: start, clampedDay: clampedDay, calendar: calendar))
        }
    }

    public static func activePeriodInterval(
        cadence: ResetCadence,
        weeklyStartDay: Int = 1,
        monthlyStartDay: Int = 1,
        asOf: Date = Date(),
        calendar: Calendar = .current
    ) -> DateInterval? {
        guard cadence != .never else { return nil }
        let p = period(
            for: asOf,
            cadence: cadence,
            weeklyStartDay: weeklyStartDay,
            monthlyStartDay: monthlyStartDay,
            referenceNow: asOf,
            calendar: calendar
        )
        return DateInterval(start: p.start, end: p.end)
    }

    public static func isInCurrentPeriod(
        _ date: Date,
        cadence: ResetCadence,
        weeklyStartDay: Int = 1,
        monthlyStartDay: Int = 1,
        asOf: Date = Date(),
        calendar: Calendar = .current
    ) -> Bool {
        guard let interval = activePeriodInterval(
            cadence: cadence,
            weeklyStartDay: weeklyStartDay,
            monthlyStartDay: monthlyStartDay,
            asOf: asOf,
            calendar: calendar
        ) else {
            return true
        }
        return date >= interval.start && date < interval.end
    }

    public static func clampedMonthDate(year: Int, month: Int, day: Int, calendar: Calendar) -> Date {
        let firstOfMonth = calendar.date(from: DateComponents(year: year, month: month, day: 1)) ?? Date()
        let maxDay = calendar.range(of: .day, in: .month, for: firstOfMonth)?.count ?? 28
        let actualDay = min(max(day, 1), maxDay)
        return calendar.date(from: DateComponents(year: year, month: month, day: actualDay)) ?? firstOfMonth
    }

    private static func dayTitle(for start: Date, referenceNow: Date, calendar: Calendar) -> String {
        if calendar.isDate(start, inSameDayAs: referenceNow) {
            return "Today"
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: referenceNow),
           calendar.isDate(start, inSameDayAs: yesterday) {
            return "Yesterday"
        }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = calendar.locale ?? .current
        let sameYear = calendar.component(.year, from: start) == calendar.component(.year, from: referenceNow)
        formatter.dateFormat = sameYear ? "EEE, MMM d" : "MMM d, yyyy"
        return formatter.string(from: start)
    }

    private static func weekTitle(for start: Date, referenceNow: Date, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = calendar.locale ?? .current
        let sameYear = calendar.component(.year, from: start) == calendar.component(.year, from: referenceNow)
        formatter.dateFormat = sameYear ? "MMM d" : "MMM d, yyyy"
        return "Week of \(formatter.string(from: start))"
    }

    private static func monthTitle(for start: Date, clampedDay: Int, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = calendar.locale ?? .current
        if clampedDay == 1 {
            formatter.dateFormat = "MMMM yyyy"
            return formatter.string(from: start)
        } else {
            formatter.dateFormat = "MMM d, yyyy"
            return "Period of \(formatter.string(from: start))"
        }
    }
}
