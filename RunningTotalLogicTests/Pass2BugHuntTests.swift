import SwiftData
import XCTest

final class Pass2BugHuntTests: XCTestCase {
    // MARK: - DeepLink parsing edge cases

    func testDeepLinkParsingValidAndMalformedURLs() {
        let id = UUID()
        let url = DeepLink.counterURL(id)
        XCTAssertEqual(DeepLink.parseCounterID(from: url), id)

        // Uppercase scheme + trailing slash
        let upper = URL(string: "MYRUNNINGTOTAL://COUNTER/\(id.uuidString)/")!
        XCTAssertEqual(DeepLink.parseCounterID(from: upper), id)

        // Malformed cases
        XCTAssertNil(DeepLink.parseCounterID(from: URL(string: "https://example.com/counter/\(id.uuidString)")!))
        XCTAssertNil(DeepLink.parseCounterID(from: URL(string: "myrunningtotal://other/\(id.uuidString)")!))
        XCTAssertNil(DeepLink.parseCounterID(from: URL(string: "myrunningtotal://counter/not-a-uuid")!))
        XCTAssertNil(DeepLink.parseCounterID(from: URL(string: "myrunningtotal://counter/")!))
    }

    // MARK: - WidgetSnapshotLoader fallbacks & deduplication

    func testWidgetSnapshotLoaderArchivedFallbackAndDeduplication() throws {
        let container = RunningTotalStore.makeContainer(inMemory: true)
        let context = ModelContext(container)

        let c1 = Counter(name: "Water", unitLabel: "oz", decimalPrecision: .zero, sortOrder: 0)
        let c2 = Counter(name: "Steps", decimalPrecision: .zero, sortOrder: 1)
        let archived = Counter(name: "Old", sortOrder: 2, isArchived: true)
        context.insert(c1)
        context.insert(c2)
        context.insert(archived)
        _ = try RunningTotalStore.logEntry(for: c1, amount: Decimal(32), in: context)
        _ = try RunningTotalStore.logEntry(for: c2, amount: Decimal(5000), in: context)

        // Archived counter falls back to first active counter
        let fallback = WidgetSnapshotLoader.loadSingle(preferredID: archived.id, in: context)
        XCTAssertEqual(fallback.id, c1.id)
        XCTAssertEqual(fallback.formattedTotal, "32 oz")

        // Duplicate preferredIDs in 2x2 grid are deduplicated
        let grid = WidgetSnapshotLoader.loadMulti(preferredIDs: [c2.id, c2.id, archived.id, c1.id], in: context)
        XCTAssertEqual(grid.map(\.id), [c2.id, c1.id])

        // Empty store returns placeholder
        let emptyContainer = RunningTotalStore.makeContainer(inMemory: true)
        let emptyContext = ModelContext(emptyContainer)
        let placeholder = WidgetSnapshotLoader.loadSingle(preferredID: nil, in: emptyContext)
        XCTAssertEqual(placeholder.name, CounterWidgetSnapshot.placeholder.name)
    }

    func testWidgetNextRefreshIsExactNextMidnight() {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        let midDay = utc.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 15, minute: 30))!
        let expected = utc.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 0, minute: 0))!
        XCTAssertEqual(WidgetSnapshotLoader.nextRefreshDate(after: midDay, calendar: utc), expected)
    }

    // MARK: - Archiving/deleting active counter updates AppPreferences.lastActiveCounterID

    func testArchivingOrDeletingActiveCounterUpdatesLastActiveID() throws {
        let container = RunningTotalStore.makeContainer(inMemory: true)
        let context = ModelContext(container)

        let c1 = Counter(name: "First", sortOrder: 0)
        let c2 = Counter(name: "Second", sortOrder: 1)
        context.insert(c1)
        context.insert(c2)
        try context.save()

        AppPreferences.lastActiveCounterID = c1.id
        RunningTotalStore.archiveCounter(c1, in: context)
        XCTAssertEqual(AppPreferences.lastActiveCounterID, c2.id)

        RunningTotalStore.deleteCounter(c2, in: context)
        let remaining = RunningTotalStore.activeCounters(in: context)
        XCTAssertEqual(remaining.count, 1)
        XCTAssertEqual(AppPreferences.lastActiveCounterID, remaining[0].id)
    }

    // MARK: - Export edge cases (empty counters, soft-deleted entries, unicode/CRLF notes)

    func testExportExcludesSoftDeletedAndHandlesUnicodeAndNewlines() throws {
        let container = RunningTotalStore.makeContainer(inMemory: true)
        let context = ModelContext(container)

        let empty = Counter(name: "Empty", sortOrder: 0)
        let rich = Counter(name: "Coffee ☕", unitLabel: "$", unitPosition: .prefix, decimalPrecision: .two, sortOrder: 1)
        context.insert(empty)
        context.insert(rich)
        try context.save()

        let kept = try RunningTotalStore.logEntry(for: rich, amount: Decimal(string: "4.75")!, note: "Line1\nLine2, \"oat\"", in: context)
        let removed = try RunningTotalStore.logEntry(for: rich, amount: Decimal(string: "9.99")!, note: "Deleted", in: context)
        try RunningTotalStore.softDeleteEntry(removed, in: context)

        let csv = ExportEngine.makeCSV(counters: [empty, rich])
        XCTAssertTrue(csv.contains("\"Line1\nLine2, \"\"oat\"\"\""))
        XCTAssertTrue(csv.contains(kept.id.uuidString))
        XCTAssertFalse(csv.contains(removed.id.uuidString))

        let jsonData = try ExportEngine.makeJSON(counters: [empty, rich])
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let payload = try decoder.decode(ExportDatabasePayload.self, from: jsonData)
        XCTAssertEqual(payload.counters.count, 2)
        XCTAssertEqual(payload.counters[0].entries.count, 0)
        XCTAssertEqual(payload.counters[1].entries.count, 1)
        XCTAssertEqual(payload.counters[1].entries[0].amount, "4.75")
    }
}
