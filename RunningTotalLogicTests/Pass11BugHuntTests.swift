import SwiftData
import XCTest

final class Pass11BugHuntTests: XCTestCase {
    func testPruneDuplicateEmptyDefaultCountersFromCloudKitRace() throws {
        AppPreferences.locallyCreatedCounterIDs = []
        defer { AppPreferences.locallyCreatedCounterIDs = [] }
        let container = RunningTotalStore.makeContainer(inMemory: true)
        let context = ModelContext(container)

        let older = Counter(name: "Total", sortOrder: 0, createdAt: Date(timeIntervalSince1970: 1000))
        let newer = Counter(name: "Total", sortOrder: 0, createdAt: Date(timeIntervalSince1970: 2000))
        context.insert(older)
        context.insert(newer)
        try context.save()
        AppPreferences.registerLocallyCreatedCounter(older.id)
        AppPreferences.registerLocallyCreatedCounter(newer.id)

        AppPreferences.lastActiveCounterID = newer.id
        let pruned = RunningTotalStore.pruneDuplicateEmptyDefaultCounters(in: context)
        XCTAssertEqual(pruned, 1)

        let remaining = RunningTotalStore.activeCounters(in: context)
        XCTAssertEqual(remaining.count, 1)
        XCTAssertEqual(remaining[0].id, older.id)
        XCTAssertEqual(AppPreferences.lastActiveCounterID, older.id)
    }

    func testPruneDoesNotDeletePopulatedOrCustomizedCounters() throws {
        AppPreferences.locallyCreatedCounterIDs = []
        defer { AppPreferences.locallyCreatedCounterIDs = [] }
        let container = RunningTotalStore.makeContainer(inMemory: true)
        let context = ModelContext(container)

        let populatedDefault = Counter(name: "Total", sortOrder: 0)
        let emptyDefault = Counter(name: "Total", sortOrder: 1)
        let customEmpty = Counter(name: "Water", unitLabel: "oz", sortOrder: 2)
        context.insert(populatedDefault)
        context.insert(emptyDefault)
        context.insert(customEmpty)
        _ = try RunningTotalStore.logEntry(for: populatedDefault, amount: Decimal(10), in: context)
        AppPreferences.registerLocallyCreatedCounter(emptyDefault.id)

        let pruned = RunningTotalStore.pruneDuplicateEmptyDefaultCounters(in: context)
        XCTAssertEqual(pruned, 1)

        let remainingIDs = Set(RunningTotalStore.activeCounters(in: context).map(\.id))
        XCTAssertEqual(remainingIDs, Set([populatedDefault.id, customEmpty.id]))
    }

    func testFetchActiveEntriesReflectsFreshContextWrites() throws {
        let container = RunningTotalStore.makeContainer(inMemory: true)
        let mainContext = ModelContext(container)
        let counter = Counter(name: "Water", unitLabel: "oz")
        mainContext.insert(counter)
        try mainContext.save()

        // Simulate a separate context (like a widget extension) writing an entry
        let widgetContext = ModelContext(container)
        let fetchedCounter = try XCTUnwrap(RunningTotalStore.counter(with: counter.id, in: widgetContext))
        _ = try RunningTotalStore.logEntry(for: fetchedCounter, amount: Decimal(16), in: widgetContext)

        // Fresh fetch on mainContext sees the entry immediately
        let entries = RunningTotalStore.fetchActiveEntries(for: counter.id, in: mainContext)
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries[0].amount, Decimal(16))
    }
}
