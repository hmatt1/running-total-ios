import SwiftData
import XCTest

final class Pass31BugHuntTests: XCTestCase {
    func testTryRestoreEntryIsIdempotentOnAlreadyActiveNegativeEntry() throws {
        let container = RunningTotalStore.makeContainer(inMemory: true)
        let context = ModelContext(container)

        let counter = Counter(name: "Water", allowNegativeTotals: false)
        context.insert(counter)
        try context.save()

        _ = try RunningTotalStore.logEntry(for: counter, amount: Decimal(10), in: context)
        let sub = try RunningTotalStore.logEntry(for: counter, amount: Decimal(-8), in: context)

        // Calling tryRestoreEntry on an already-active -8 entry must be a no-op (not double-count -8 -> -6!)
        try RunningTotalStore.tryRestoreEntry(sub, in: context)
        XCTAssertFalse(sub.isSoftDeleted)
        XCTAssertEqual(LedgerCalculator.currentTotal(for: counter), Decimal(2))
    }

    func testTrySoftDeleteEntryIsIdempotentOnAlreadyDeletedEntry() throws {
        let container = RunningTotalStore.makeContainer(inMemory: true)
        let context = ModelContext(container)

        let counter = Counter(name: "Water", allowNegativeTotals: false)
        context.insert(counter)
        try context.save()

        let entry = try RunningTotalStore.logEntry(for: counter, amount: Decimal(10), in: context)
        try RunningTotalStore.trySoftDeleteEntry(entry, in: context)
        XCTAssertTrue(entry.isSoftDeleted)

        // Calling trySoftDeleteEntry again on an already-deleted entry is a safe no-op
        try RunningTotalStore.trySoftDeleteEntry(entry, in: context)
        XCTAssertTrue(entry.isSoftDeleted)
    }
}
