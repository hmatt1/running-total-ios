import SwiftData
import XCTest

final class SetTotalCheckpointTests: XCTestCase {
    private var utc: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    func testCheckpointSetsTotalAndSubsequentDeltasAddOnTop() throws {
        let container = RunningTotalStore.makeContainer(inMemory: true)
        let context = ModelContext(container)

        let counter = Counter(name: "Mileage", unitLabel: "mi", decimalPrecision: .one)
        context.insert(counter)
        try context.save()

        let t1 = utc.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 8))!
        let t2 = utc.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 10))!
        let t3 = utc.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 12))!

        let e1 = try RunningTotalStore.logEntry(for: counter, amount: Decimal(50), timestamp: t1, in: context)
        let cp = try RunningTotalStore.setTotal(for: counter, to: Decimal(100), timestamp: t2, note: "Odometer sync", in: context)
        _ = try RunningTotalStore.logEntry(for: counter, amount: Decimal(15), timestamp: t3, in: context)

        XCTAssertEqual(LedgerCalculator.currentTotal(for: counter, asOf: t3, calendar: utc), Decimal(115))

        // Deleting an entry BEFORE the checkpoint does NOT corrupt the total after the checkpoint!
        try RunningTotalStore.softDeleteEntry(e1, in: context)
        XCTAssertEqual(LedgerCalculator.currentTotal(for: counter, asOf: t3, calendar: utc), Decimal(115))

        // Undoing (soft-deleting) the checkpoint restores the delta sum (+15 since e1 was deleted)
        try RunningTotalStore.softDeleteEntry(cp, in: context)
        XCTAssertEqual(LedgerCalculator.currentTotal(for: counter, asOf: t3, calendar: utc), Decimal(15))
    }

    func testSetTotalToZeroResetsCleanlyAndRespectsNonNegativeGuard() throws {
        let container = RunningTotalStore.makeContainer(inMemory: true)
        let context = ModelContext(container)

        let counter = Counter(name: "Water", unitLabel: "oz", decimalPrecision: .zero, allowNegativeTotals: false)
        context.insert(counter)
        try context.save()

        let t1 = utc.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 8))!
        let t2 = utc.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 9))!
        let t3 = utc.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 10))!

        _ = try RunningTotalStore.logEntry(for: counter, amount: Decimal(32), timestamp: t1, in: context)
        _ = try RunningTotalStore.setTotal(for: counter, to: Decimal(0), timestamp: t2, in: context)
        XCTAssertEqual(LedgerCalculator.currentTotal(for: counter, asOf: t2, calendar: utc), Decimal(0))

        // Negative checkpoint blocked when allowNegativeTotals == false
        XCTAssertThrowsError(try RunningTotalStore.setTotal(for: counter, to: Decimal(-5), timestamp: t3, in: context)) { err in
            XCTAssertEqual(err as? RunningTotalStoreError, .negativeTotalBlocked)
        }

        // Subsequent +8 builds from 0 -> 8
        _ = try RunningTotalStore.logEntry(for: counter, amount: Decimal(8), timestamp: t3, in: context)
        XCTAssertEqual(LedgerCalculator.currentTotal(for: counter, asOf: t3, calendar: utc), Decimal(8))
    }

    func testGroupedHistoryAndExportPreserveCheckpointKind() throws {
        let container = RunningTotalStore.makeContainer(inMemory: true)
        let context = ModelContext(container)

        let counter = Counter(name: "Balance", unitLabel: "$", unitPosition: .prefix, decimalPrecision: .two)
        context.insert(counter)
        try context.save()

        let t1 = utc.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 8))!
        let t2 = utc.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 10))!
        let t3 = utc.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 12))!

        _ = try RunningTotalStore.logEntry(for: counter, amount: Decimal(25), timestamp: t1, in: context)
        _ = try RunningTotalStore.setTotal(for: counter, to: Decimal(100), timestamp: t2, note: "Reconciled", in: context)
        _ = try RunningTotalStore.logEntry(for: counter, amount: Decimal(-10), timestamp: t3, in: context)

        let sections = LedgerCalculator.groupedHistory(
            entries: counter.activeEntries.map(EntryValue.init),
            cadence: .never,
            referenceNow: t3,
            calendar: utc
        )
        XCTAssertEqual(sections.count, 1)
        XCTAssertEqual(sections[0].closingSum, Decimal(90))
        XCTAssertEqual(sections[0].rows[0].runningTotal, Decimal(90))
        XCTAssertEqual(sections[0].rows[1].kind, .set)
        XCTAssertEqual(sections[0].rows[1].runningTotal, Decimal(100))
        XCTAssertEqual(sections[0].rows[2].runningTotal, Decimal(25))

        let csv = ExportEngine.makeCSV(counters: [counter])
        XCTAssertTrue(csv.contains(",set,100,$,Reconciled"))
        XCTAssertTrue(csv.contains(",delta,25,$,"))

        let jsonData = try ExportEngine.makeJSON(counters: [counter])
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(ExportDatabasePayload.self, from: jsonData)
        XCTAssertEqual(decoded.counters[0].entries.map(\.kind), ["delta", "set", "delta"])
    }

    func testBackdatedCheckpointBlockedIfLaterDeltaDropsPeriodBelowZero() throws {
        let t1 = utc.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 8))!
        let t2 = utc.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 9))!
        let t3 = utc.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 10))!

        let existing = [
            EntryValue(id: UUID(), amount: Decimal(20), timestamp: t1, note: ""),
            EntryValue(id: UUID(), amount: Decimal(-15), timestamp: t3, note: "")
        ]

        // Inserting `= 5` at 9:00 AM followed by `-15` at 10:00 AM would drop period to -10!
        XCTAssertTrue(
            LedgerCalculator.wouldViolateNonNegative(
                entries: existing,
                adding: Decimal(5),
                at: t2,
                kind: .set,
                allowNegativeTotals: false,
                cadence: .daily,
                calendar: utc
            )
        )
    }
}
