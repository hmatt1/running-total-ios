import Foundation

public struct LedgerRowSnapshot: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let amount: Decimal
    public let timestamp: Date
    public let note: String
    public let runningTotal: Decimal

    public init(id: UUID, amount: Decimal, timestamp: Date, note: String, runningTotal: Decimal) {
        self.id = id
        self.amount = amount
        self.timestamp = timestamp
        self.note = note
        self.runningTotal = runningTotal
    }
}

public struct LedgerSectionSnapshot: Identifiable, Equatable, Sendable {
    public var id: Date { period.start }
    public let period: ResetPeriod
    public let closingSum: Decimal
    public let rows: [LedgerRowSnapshot]

    public init(period: ResetPeriod, closingSum: Decimal, rows: [LedgerRowSnapshot]) {
        self.period = period
        self.closingSum = closingSum
        self.rows = rows
    }
}

public struct EntryValue: Equatable, Sendable {
    public let id: UUID
    public let amount: Decimal
    public let timestamp: Date
    public let note: String
    public let createdAt: Date

    public init(id: UUID, amount: Decimal, timestamp: Date, note: String, createdAt: Date = Date()) {
        self.id = id
        self.amount = amount
        self.timestamp = timestamp
        self.note = note
        self.createdAt = createdAt
    }

    public init(entry: LedgerEntry) {
        self.id = entry.id
        self.amount = entry.amount
        self.timestamp = entry.timestamp
        self.note = entry.note
        self.createdAt = entry.createdAt
    }
}

public enum LedgerCalculator {
    public static func currentTotal(
        entries: [EntryValue],
        cadence: ResetCadence,
        weeklyStartDay: Int = 1,
        monthlyStartDay: Int = 1,
        asOf: Date = Date(),
        calendar: Calendar = .current
    ) -> Decimal {
        total(
            entries: entries,
            timeframe: .currentPeriod,
            cadence: cadence,
            weeklyStartDay: weeklyStartDay,
            monthlyStartDay: monthlyStartDay,
            asOf: asOf,
            calendar: calendar
        )
    }

    public static func currentTotal(
        for counter: Counter,
        asOf: Date = Date(),
        calendar: Calendar = .current
    ) -> Decimal {
        currentTotal(
            entries: counter.activeEntries.map(EntryValue.init),
            cadence: counter.resetCadence,
            weeklyStartDay: counter.weeklyStartDay,
            monthlyStartDay: counter.monthlyStartDay,
            asOf: asOf,
            calendar: calendar
        )
    }

    public static func total(
        entries: [EntryValue],
        timeframe: TotalTimeframe,
        cadence: ResetCadence,
        weeklyStartDay: Int = 1,
        monthlyStartDay: Int = 1,
        asOf: Date = Date(),
        calendar: Calendar = .current
    ) -> Decimal {
        switch timeframe {
        case .allTime:
            return entries.reduce(Decimal(0)) { $0 + $1.amount }
        case .today:
            let start = calendar.startOfDay(for: asOf)
            let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86400)
            return entries
                .filter { $0.timestamp >= start && $0.timestamp < end }
                .reduce(Decimal(0)) { $0 + $1.amount }
        case .currentPeriod:
            guard let interval = ResetPeriodCalculator.activePeriodInterval(
                cadence: cadence,
                weeklyStartDay: weeklyStartDay,
                monthlyStartDay: monthlyStartDay,
                asOf: asOf,
                calendar: calendar
            ) else {
                return entries.reduce(Decimal(0)) { $0 + $1.amount }
            }
            return entries
                .filter { $0.timestamp >= interval.start && $0.timestamp < interval.end }
                .reduce(Decimal(0)) { $0 + $1.amount }
        }
    }

    /// Groups entries by day (when cadence == .never) or by reset period, computing exact
    /// running totals in chronological order and returning sections & rows newest-first.
    public static func groupedHistory(
        entries: [EntryValue],
        cadence: ResetCadence,
        weeklyStartDay: Int = 1,
        monthlyStartDay: Int = 1,
        referenceNow: Date = Date(),
        calendar: Calendar = .current
    ) -> [LedgerSectionSnapshot] {
        guard !entries.isEmpty else { return [] }

        let chronological = entries.sorted {
            if $0.timestamp != $1.timestamp {
                return $0.timestamp < $1.timestamp
            }
            if $0.createdAt != $1.createdAt {
                return $0.createdAt < $1.createdAt
            }
            return $0.id.uuidString < $1.id.uuidString
        }

        var buckets: [(period: ResetPeriod, rows: [LedgerRowSnapshot], closingSum: Decimal)] = []
        var cumulativeTotal = Decimal(0)

        for entry in chronological {
            let p = ResetPeriodCalculator.period(
                for: entry.timestamp,
                cadence: cadence,
                weeklyStartDay: weeklyStartDay,
                monthlyStartDay: monthlyStartDay,
                referenceNow: referenceNow,
                calendar: calendar
            )

            let isNewBucket = buckets.last?.period.start != p.start
            if cadence == .never {
                cumulativeTotal += entry.amount
                let row = LedgerRowSnapshot(
                    id: entry.id,
                    amount: entry.amount,
                    timestamp: entry.timestamp,
                    note: entry.note,
                    runningTotal: cumulativeTotal
                )
                if isNewBucket {
                    buckets.append((period: p, rows: [row], closingSum: cumulativeTotal))
                } else {
                    buckets[buckets.count - 1].rows.append(row)
                    buckets[buckets.count - 1].closingSum = cumulativeTotal
                }
            } else {
                if isNewBucket {
                    let row = LedgerRowSnapshot(
                        id: entry.id,
                        amount: entry.amount,
                        timestamp: entry.timestamp,
                        note: entry.note,
                        runningTotal: entry.amount
                    )
                    buckets.append((period: p, rows: [row], closingSum: entry.amount))
                } else {
                    let nextSum = buckets[buckets.count - 1].closingSum + entry.amount
                    let row = LedgerRowSnapshot(
                        id: entry.id,
                        amount: entry.amount,
                        timestamp: entry.timestamp,
                        note: entry.note,
                        runningTotal: nextSum
                    )
                    buckets[buckets.count - 1].rows.append(row)
                    buckets[buckets.count - 1].closingSum = nextSum
                }
            }
        }

        return buckets
            .reversed()
            .map { bucket in
                LedgerSectionSnapshot(
                    period: bucket.period,
                    closingSum: bucket.closingSum,
                    rows: bucket.rows.reversed()
                )
            }
    }

    public static func wouldViolateNonNegative(
        entries: [EntryValue],
        adding amount: Decimal,
        at timestamp: Date,
        allowNegativeTotals: Bool,
        cadence: ResetCadence,
        weeklyStartDay: Int = 1,
        monthlyStartDay: Int = 1,
        calendar: Calendar = .current
    ) -> Bool {
        guard !allowNegativeTotals else { return false }
        let periodTotal = currentTotal(
            entries: entries,
            cadence: cadence,
            weeklyStartDay: weeklyStartDay,
            monthlyStartDay: monthlyStartDay,
            asOf: timestamp,
            calendar: calendar
        )
        return (periodTotal + amount) < 0
    }

    public static func wouldEditViolateNonNegative(
        allEntries: [EntryValue],
        editingID: UUID,
        newAmount: Decimal,
        newTimestamp: Date,
        allowNegativeTotals: Bool,
        cadence: ResetCadence,
        weeklyStartDay: Int = 1,
        monthlyStartDay: Int = 1,
        calendar: Calendar = .current
    ) -> Bool {
        guard !allowNegativeTotals else { return false }
        let original = allEntries.first(where: { $0.id == editingID })
        let otherEntries = allEntries.filter { $0.id != editingID }

        // Check destination period with the edited entry included
        if wouldViolateNonNegative(
            entries: otherEntries,
            adding: newAmount,
            at: newTimestamp,
            allowNegativeTotals: false,
            cadence: cadence,
            weeklyStartDay: weeklyStartDay,
            monthlyStartDay: monthlyStartDay,
            calendar: calendar
        ) {
            return true
        }

        // If moving across reset periods, ensure the original period does not drop below 0
        if let oldTimestamp = original?.timestamp, cadence != .never {
            let oldPeriod = ResetPeriodCalculator.period(
                for: oldTimestamp,
                cadence: cadence,
                weeklyStartDay: weeklyStartDay,
                monthlyStartDay: monthlyStartDay,
                calendar: calendar
            )
            let newPeriod = ResetPeriodCalculator.period(
                for: newTimestamp,
                cadence: cadence,
                weeklyStartDay: weeklyStartDay,
                monthlyStartDay: monthlyStartDay,
                calendar: calendar
            )
            if oldPeriod.start != newPeriod.start {
                let remainingOldTotal = currentTotal(
                    entries: otherEntries,
                    cadence: cadence,
                    weeklyStartDay: weeklyStartDay,
                    monthlyStartDay: monthlyStartDay,
                    asOf: oldTimestamp,
                    calendar: calendar
                )
                if remainingOldTotal < 0 {
                    return true
                }
            }
        }
        return false
    }

    public static func targetProgress(total: Decimal, target: Decimal?) -> Double? {
        guard let target, !target.isNaN, target > 0 else { return nil }
        guard !total.isNaN, total > 0 else { return 0.0 }
        if total >= target { return 1.0 }
        let ratio = NSDecimalNumber(decimal: total).doubleValue / NSDecimalNumber(decimal: target).doubleValue
        guard ratio.isFinite else { return 0.0 }
        return min(max(ratio, 0.0), 1.0)
    }
}
