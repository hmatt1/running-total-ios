import SwiftData
import XCTest

final class Pass26BugHuntTests: XCTestCase {
    private var utc: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    private func makeDate(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        utc.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    func testUndoDeleteGuardPreventsCrossProcessNegativeDrop() throws {
        let container = RunningTotalStore.makeContainer(inMemory: true)
        let mainContext = ModelContext(container)
        let counter = Counter(name: "Water", allowNegativeTotals: false, resetCadence: .daily)
        mainContext.insert(counter)
        try mainContext.save()

        let t1 = makeDate(2026, 12, 9, hour: 9)
        let t2 = makeDate(2026, 12, 9, hour: 10)
        let logged = try RunningTotalStore.logEntry(for: counter, amount: Decimal(10), timestamp: t1, in: mainContext, calendar: utc)

        // Separate process subtracts 8
        let widgetContext = ModelContext(container)
        let widgetCounter = try XCTUnwrap(RunningTotalStore.counter(with: counter.id, in: widgetContext))
        _ = try RunningTotalStore.logEntry(for: widgetCounter, amount: Decimal(-8), timestamp: t2, in: widgetContext, calendar: utc)

        // Undoing the +10 via trySoftDeleteEntry must be blocked because -8 remains
        XCTAssertThrowsError(try RunningTotalStore.trySoftDeleteEntry(logged, in: mainContext, calendar: utc)) { err in
            XCTAssertEqual(err as? RunningTotalStoreError, .negativeTotalBlocked)
        }
    }

    func testLivePreviewRespectsFutureSetCheckpointInCurrentPeriod() {
        let now = makeDate(2026, 12, 9, hour: 10)
        let laterToday = makeDate(2026, 12, 9, hour: 16)
        let existing = [
            EntryValue(id: UUID(), amount: Decimal(100), timestamp: laterToday, note: "Future checkpoint", kind: .set)
        ]

        // Adding +5 at 10:00 AM before a 4:00 PM "= 100" checkpoint still results in 100, not 105
        let preview = LedgerCalculator.currentTotal(
            entries: existing + [EntryValue(id: UUID(), amount: Decimal(5), timestamp: now, note: "")],
            cadence: .daily,
            asOf: now,
            calendar: utc
        )
        XCTAssertEqual(preview, Decimal(100))
    }
}
