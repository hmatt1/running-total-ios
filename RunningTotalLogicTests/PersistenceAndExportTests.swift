import SwiftData
import XCTest

final class PersistenceAndExportTests: XCTestCase {
    func testDeletingLastCounterCreatesFreshDefaultCounter() throws {
        let container = RunningTotalStore.makeContainer(inMemory: true)
        let context = ModelContext(container)

        let initial = RunningTotalStore.ensureDefaultCounterExists(in: context)
        XCTAssertEqual(RunningTotalStore.activeCounters(in: context).count, 1)

        RunningTotalStore.deleteCounter(initial, in: context)
        let remaining = RunningTotalStore.activeCounters(in: context)
        XCTAssertEqual(remaining.count, 1)
        XCTAssertNotEqual(remaining[0].id, initial.id)
    }

    func testSoftDeleteAndRestorePreserveTotals() throws {
        let container = RunningTotalStore.makeContainer(inMemory: true)
        let context = ModelContext(container)

        let counter = Counter(name: "Water", unitLabel: "oz", decimalPrecision: .zero, allowNegativeTotals: false)
        context.insert(counter)
        try context.save()

        let entry = try RunningTotalStore.logEntry(for: counter, amount: Decimal(16), note: "Morning, \"cold\"", in: context)
        XCTAssertEqual(LedgerCalculator.currentTotal(for: counter), Decimal(16))

        XCTAssertThrowsError(try RunningTotalStore.logEntry(for: counter, amount: Decimal(-20), in: context)) { err in
            XCTAssertEqual(err as? RunningTotalStoreError, .negativeTotalBlocked)
        }

        try RunningTotalStore.softDeleteEntry(entry, in: context)
        XCTAssertEqual(LedgerCalculator.currentTotal(for: counter), Decimal(0))

        try RunningTotalStore.restoreEntry(entry, in: context)
        XCTAssertEqual(LedgerCalculator.currentTotal(for: counter), Decimal(16))

        let csv = ExportEngine.makeCSV(counters: [counter])
        XCTAssertTrue(csv.contains("\"Morning, \"\"cold\"\"\""))
        XCTAssertTrue(csv.contains(",16,oz,"))

        let jsonData = try ExportEngine.makeJSON(counters: [counter])
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(ExportDatabasePayload.self, from: jsonData)
        XCTAssertEqual(decoded.counters.count, 1)
        XCTAssertEqual(decoded.counters[0].entries.count, 1)
        XCTAssertEqual(decoded.counters[0].entries[0].amount, "16")
    }
}
