import SwiftData
import XCTest

final class Pass30BugHuntTests: XCTestCase {
    func testParseUserInputRejectsMalformedMixedSeparators() {
        let us = Locale(identifier: "en_US")
        let de = Locale(identifier: "de_DE")

        // Malformed US mixed separators
        XCTAssertNil(DecimalCodec.parseUserInput("12,5.00", locale: us))
        XCTAssertNil(DecimalCodec.parseUserInput("12.5,0", locale: us))
        XCTAssertNil(DecimalCodec.parseUserInput("1,23.45", locale: us))
        XCTAssertNil(DecimalCodec.parseUserInput("1,234,56.78", locale: us))
        XCTAssertNil(DecimalCodec.parseUserInput("1.234.56", locale: us))

        // Malformed DE mixed separators
        XCTAssertNil(DecimalCodec.parseUserInput("12,5.0", locale: de))
        XCTAssertNil(DecimalCodec.parseUserInput("1.23,45", locale: de))
        XCTAssertNil(DecimalCodec.parseUserInput("12.5,00", locale: de))

        // Valid mixed separators still parse cleanly
        XCTAssertEqual(DecimalCodec.parseUserInput("1,234.50", locale: us), Decimal(string: "1234.50"))
        XCTAssertEqual(DecimalCodec.parseUserInput("-1,234,567.89", locale: us), Decimal(string: "-1234567.89"))
        XCTAssertEqual(DecimalCodec.parseUserInput("1.234,50", locale: de), Decimal(string: "1234.50"))
        XCTAssertEqual(DecimalCodec.parseUserInput("-1.234.567,89", locale: de), Decimal(string: "-1234567.89"))
    }

    func testFetchAllActiveEntriesGroupedByCounterExcludesSoftDeleted() throws {
        let container = RunningTotalStore.makeContainer(inMemory: true)
        let context = ModelContext(container)

        let c1 = Counter(name: "Water")
        let c2 = Counter(name: "Steps")
        context.insert(c1)
        context.insert(c2)
        try context.save()

        _ = try RunningTotalStore.logEntry(for: c1, amount: Decimal(8), in: context)
        let deleted = try RunningTotalStore.logEntry(for: c1, amount: Decimal(16), in: context)
        try RunningTotalStore.softDeleteEntry(deleted, in: context)
        _ = try RunningTotalStore.logEntry(for: c2, amount: Decimal(500), in: context)

        let grouped = RunningTotalStore.fetchAllActiveEntriesGroupedByCounter(in: context)
        XCTAssertEqual(grouped[c1.id]?.map(\.amount), [Decimal(8)])
        XCTAssertEqual(grouped[c2.id]?.map(\.amount), [Decimal(500)])
    }

    func testReloadWidgetsOnlyFiresOnCountersChangedWhenCountersChange() throws {
        let container = RunningTotalStore.makeContainer(inMemory: true)
        let context = ModelContext(container)

        var counterChangeCallbacks = 0
        let previousCallback = RunningTotalStore.onCountersChanged
        defer { RunningTotalStore.onCountersChanged = previousCallback }
        RunningTotalStore.onCountersChanged = {
            counterChangeCallbacks += 1
        }

        let counter = RunningTotalStore.ensureDefaultCounterExists(in: context)
        XCTAssertEqual(counterChangeCallbacks, 1)

        // Logging an entry should NOT trigger counter-parameter refresh
        _ = try RunningTotalStore.logEntry(for: counter, amount: Decimal(1), in: context)
        XCTAssertEqual(counterChangeCallbacks, 1)

        // Archiving a counter DOES trigger counter-parameter refresh
        RunningTotalStore.archiveCounter(counter, in: context)
        XCTAssertGreaterThan(counterChangeCallbacks, 1)
    }

    func testActiveCounterResolutionFindsFreshlyInsertedCounterInContext() throws {
        let container = RunningTotalStore.makeContainer(inMemory: true)
        let context = ModelContext(container)

        let created = Counter(name: "New Counter")
        context.insert(created)
        try context.save()

        // Simulates switchToCounterID when @Query activeCounters hasn't updated yet
        let resolved = RunningTotalStore.activeCounter(with: created.id, in: context)
        XCTAssertEqual(resolved?.id, created.id)

        created.isArchived = true
        try context.save()
        XCTAssertNil(RunningTotalStore.activeCounter(with: created.id, in: context))
    }
}
