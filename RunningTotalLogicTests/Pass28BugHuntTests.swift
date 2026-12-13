import SwiftData
import XCTest

final class Pass28BugHuntTests: XCTestCase {
    private var utc: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    func testWidgetSnapshotLoadSingleSeesCrossProcessWrites() throws {
        let container = RunningTotalStore.makeContainer(inMemory: true)
        let appContext = ModelContext(container)
        let counter = Counter(name: "Water", unitLabel: "oz", resetCadence: .daily)
        appContext.insert(counter)
        try appContext.save()

        let now = utc.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 12))!
        // Separate context logs +16
        let otherContext = ModelContext(container)
        let fetched = try XCTUnwrap(RunningTotalStore.counter(with: counter.id, in: otherContext))
        _ = try RunningTotalStore.logEntry(for: fetched, amount: Decimal(16), timestamp: now, in: otherContext, calendar: utc)

        // Loading snapshot on appContext still sees +16 via fresh entry fetch
        let snap = WidgetSnapshotLoader.loadSingle(preferredID: counter.id, asOf: now, calendar: utc, in: appContext)
        XCTAssertEqual(snap.totalValue, Decimal(16))
    }

    func testMultiTimelineIncludesMidnightResetForDailyCounters() throws {
        let container = RunningTotalStore.makeContainer(inMemory: true)
        let context = ModelContext(container)
        let daily = Counter(name: "Daily", resetCadence: .daily, sortOrder: 0)
        let lifetime = Counter(name: "Lifetime", resetCadence: .never, sortOrder: 1)
        context.insert(daily)
        context.insert(lifetime)
        try context.save()

        let noon = utc.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 12))!
        _ = try RunningTotalStore.logEntry(for: daily, amount: Decimal(20), timestamp: noon, in: context, calendar: utc)
        _ = try RunningTotalStore.logEntry(for: lifetime, amount: Decimal(50), timestamp: noon, in: context, calendar: utc)

        let entries = WidgetSnapshotLoader.multiTimelineEntries(
            preferredIDs: [daily.id, lifetime.id],
            now: noon,
            calendar: utc,
            in: context
        )
        XCTAssertEqual(entries.count, 2)
        XCTAssertEqual(entries[0].counters.map(\.totalValue), [Decimal(20), Decimal(50)])
        XCTAssertEqual(entries[1].counters.map(\.totalValue), [Decimal(0), Decimal(50)])
    }

    func testCounterArchivedErrorHasUserFacingDescription() {
        XCTAssertEqual(RunningTotalStoreError.counterArchived.errorDescription, "This counter is archived.")
    }
}
