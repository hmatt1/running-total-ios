import Foundation

public struct LedgerRowSnapshot: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let amount: Decimal
    public let timestamp: Date
    public let note: String
    public let kind: LedgerEntryKind
    public let runningTotal: Decimal

    public init(
        id: UUID,
        amount: Decimal,
        timestamp: Date,
        note: String,
        kind: LedgerEntryKind = .delta,
        runningTotal: Decimal
    ) {
        self.id = id
        self.amount = amount
        self.timestamp = timestamp
        self.note = note
        self.kind = kind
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
    public let kind: LedgerEntryKind
    public let createdAt: Date

    public init(
        id: UUID,
        amount: Decimal,
        timestamp: Date,
        note: String,
        kind: LedgerEntryKind = .delta,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.amount = amount
        self.timestamp = timestamp
        self.note = note
        self.kind = kind
        self.createdAt = createdAt
    }

    public init(entry: LedgerEntry) {
        self.id = entry.id
        self.amount = entry.amount
        self.timestamp = entry.timestamp
        self.note = entry.note
        self.kind = entry.kind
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

    private static func sortedChronologically(_ entries: [EntryValue]) -> [EntryValue] {
        entries.sorted {
            if $0.timestamp != $1.timestamp {
                return $0.timestamp < $1.timestamp
            }
            if $0.createdAt != $1.createdAt {
                return $0.createdAt < $1.createdAt
            }
            return $0.id.uuidString < $1.id.uuidString
        }
    }

    private static func chronologicalSum(_ entries: [EntryValue]) -> Decimal {
        sortedChronologically(entries).reduce(Decimal(0)) { running, entry in
            entry.kind == .set ? entry.amount : (running + entry.amount)
        }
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
            return chronologicalSum(entries)
        case .today:
            let start = calendar.startOfDay(for: asOf)
            let rawEnd = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86400)
            let end = calendar.startOfDay(for: rawEnd)
            return chronologicalSum(entries.filter { $0.timestamp >= start && $0.timestamp < end })
        case .currentPeriod:
            guard let interval = ResetPeriodCalculator.activePeriodInterval(
                cadence: cadence,
                weeklyStartDay: weeklyStartDay,
                monthlyStartDay: monthlyStartDay,
                asOf: asOf,
                calendar: calendar
            ) else {
                return chronologicalSum(entries)
            }
            return chronologicalSum(entries.filter { $0.timestamp >= interval.start && $0.timestamp < interval.end })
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

        let chronological = sortedChronologically(entries)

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
                cumulativeTotal = (entry.kind == .set) ? entry.amount : (cumulativeTotal + entry.amount)
                let row = LedgerRowSnapshot(
                    id: entry.id,
                    amount: entry.amount,
                    timestamp: entry.timestamp,
                    note: entry.note,
                    kind: entry.kind,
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
                        kind: entry.kind,
                        runningTotal: entry.amount
                    )
                    buckets.append((period: p, rows: [row], closingSum: entry.amount))
                } else {
                    let prevSum = buckets[buckets.count - 1].closingSum
                    let nextSum = (entry.kind == .set) ? entry.amount : (prevSum + entry.amount)
                    let row = LedgerRowSnapshot(
                        id: entry.id,
                        amount: entry.amount,
                        timestamp: entry.timestamp,
                        note: entry.note,
                        kind: entry.kind,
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
        kind: LedgerEntryKind = .delta,
        id: UUID = UUID(),
        createdAt: Date = Date(),
        allowNegativeTotals: Bool,
        cadence: ResetCadence,
        weeklyStartDay: Int = 1,
        monthlyStartDay: Int = 1,
        calendar: Calendar = .current
    ) -> Bool {
        guard !allowNegativeTotals else { return false }
        if kind == .set && amount < 0 {
            return true
        }
        let candidate = EntryValue(id: id, amount: amount, timestamp: timestamp, note: "", kind: kind, createdAt: createdAt)
        let resultingTotal = currentTotal(
            entries: entries + [candidate],
            cadence: cadence,
            weeklyStartDay: weeklyStartDay,
            monthlyStartDay: monthlyStartDay,
            asOf: timestamp,
            calendar: calendar
        )
        return resultingTotal < 0
    }

    public static func wouldEditViolateNonNegative(
        allEntries: [EntryValue],
        editingID: UUID,
        newAmount: Decimal,
        newTimestamp: Date,
        newKind: LedgerEntryKind = .delta,
        allowNegativeTotals: Bool,
        cadence: ResetCadence,
        weeklyStartDay: Int = 1,
        monthlyStartDay: Int = 1,
        calendar: Calendar = .current
    ) -> Bool {
        guard !allowNegativeTotals else { return false }
        let original = allEntries.first(where: { $0.id == editingID })
        let otherEntries = allEntries.filter { $0.id != editingID }

        // Check destination period with the edited entry included, preserving original createdAt & id
        if wouldViolateNonNegative(
            entries: otherEntries,
            adding: newAmount,
            at: newTimestamp,
            kind: newKind,
            id: editingID,
            createdAt: original?.createdAt ?? Date(),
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

    public static func wouldDeleteViolateNonNegative(
        allEntries: [EntryValue],
        deletingID: UUID,
        allowNegativeTotals: Bool,
        cadence: ResetCadence,
        weeklyStartDay: Int = 1,
        monthlyStartDay: Int = 1,
        calendar: Calendar = .current
    ) -> Bool {
        guard !allowNegativeTotals else { return false }
        guard let target = allEntries.first(where: { $0.id == deletingID }) else { return false }
        let remaining = allEntries.filter { $0.id != deletingID }
        let resultingTotal = currentTotal(
            entries: remaining,
            cadence: cadence,
            weeklyStartDay: weeklyStartDay,
            monthlyStartDay: monthlyStartDay,
            asOf: target.timestamp,
            calendar: calendar
        )
        return resultingTotal < 0
    }

    /// Filters entries within [startDate, endDate]. When both endpoints are exact midnight
    /// (as passed by Shortcuts date-only pickers, e.g. Dec 9 .. Dec 9), includes the entire end day.
    public static func entriesInDateRange(
        entries: [EntryValue],
        startDate: Date,
        endDate: Date,
        calendar: Calendar = .current
    ) -> [EntryValue] {
        let lower = min(startDate, endDate)
        let upper = max(startDate, endDate)

        let lowerIsMidnight = calendar.startOfDay(for: lower) == lower
        let upperIsMidnight = calendar.startOfDay(for: upper) == upper

        if lowerIsMidnight && upperIsMidnight,
           let rawEnd = calendar.date(byAdding: .day, value: 1, to: upper) {
            let exclusiveEnd = calendar.startOfDay(for: rawEnd)
            return entries
                .filter { $0.timestamp >= lower && $0.timestamp < exclusiveEnd }
                .sorted { $0.timestamp > $1.timestamp }
        }

        return entries
            .filter { $0.timestamp >= lower && $0.timestamp <= upper }
            .sorted { $0.timestamp > $1.timestamp }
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
