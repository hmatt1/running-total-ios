import SwiftData
import XCTest

final class Pass14BugHuntTests: XCTestCase {
    func testSingleEmptyTotalPreservedWhenCreatingFirstCustomCounter() throws {
        AppPreferences.locallyCreatedCounterIDs = []
        defer { AppPreferences.locallyCreatedCounterIDs = [] }
        let container = RunningTotalStore.makeContainer(inMemory: true)
        let context = ModelContext(container)

        let defaultTotal = Counter(name: "Total", sortOrder: 0)
        let water = Counter(name: "Water", unitLabel: "oz", sortOrder: 1)
        context.insert(defaultTotal)
        context.insert(water)
        try context.save()
        AppPreferences.registerLocallyCreatedCounter(defaultTotal.id)

        let pruned = RunningTotalStore.pruneDuplicateEmptyDefaultCounters(in: context)
        XCTAssertEqual(pruned, 0)
        XCTAssertEqual(RunningTotalStore.activeCounters(in: context).count, 2)
    }

    func testBackspaceOnEmptyNegativeKeypadResetsSignToPositive() {
        var engine = KeypadEngine(allowsDecimal: true)
        engine.toggleSign()
        XCTAssertEqual(engine.sign, .negative)
        engine.backspace()
        XCTAssertEqual(engine.sign, .positive)
        XCTAssertTrue(engine.isEmpty)
    }

    func testSameTimestampEntriesSortDeterministically() {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        let ts = utc.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 12))!

        let e1 = EntryValue(id: UUID(), amount: Decimal(5), timestamp: ts, note: "First", createdAt: ts)
        let e2 = EntryValue(id: UUID(), amount: Decimal(10), timestamp: ts, note: "Second", createdAt: ts.addingTimeInterval(1))

        let sectionsA = LedgerCalculator.groupedHistory(entries: [e1, e2], cadence: .daily, referenceNow: ts, calendar: utc)
        let sectionsB = LedgerCalculator.groupedHistory(entries: [e2, e1], cadence: .daily, referenceNow: ts, calendar: utc)

        XCTAssertEqual(sectionsA, sectionsB)
        XCTAssertEqual(sectionsA[0].rows[0].id, e2.id)
        XCTAssertEqual(sectionsA[0].rows[0].runningTotal, Decimal(15))
        XCTAssertEqual(sectionsA[0].rows[1].id, e1.id)
        XCTAssertEqual(sectionsA[0].rows[1].runningTotal, Decimal(5))
    }
}
