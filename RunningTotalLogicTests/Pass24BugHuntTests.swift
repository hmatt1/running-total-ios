import SwiftData
import XCTest

final class Pass24BugHuntTests: XCTestCase {
    private var utc: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    private func makeDate(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12, minute: Int = 0) -> Date {
        utc.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    // MARK: - Bug 1: EntryEditorSheet stuck negative .set entry when allowNegativeTotals is disabled
    func testEntryEditorInitialIsNegativeResetsForSetEntryWhenNegativesDisabled() {
        XCTAssertTrue(
            EntryEditorSheet.initialIsNegative(
                amount: Decimal(-50),
                kind: .set,
                allowNegativeTotals: false
            )
        )
        XCTAssertTrue(
            EntryEditorSheet.initialIsNegative(
                amount: Decimal(-50),
                kind: .set,
                allowNegativeTotals: true
            )
        )
        XCTAssertTrue(
            EntryEditorSheet.initialIsNegative(
                amount: Decimal(-50),
                kind: .delta,
                allowNegativeTotals: false
            )
        )
    }

    // MARK: - Bug 2: Editing negative tap button preserves minus sign
    func testTapButtonEditPrefillPreservesNegativeSign() {
        let usLocale = Locale(identifier: "en_US")
        XCTAssertEqual(DecimalCodec.encodeForUserInput(Decimal(-8), locale: usLocale), "-8")
        XCTAssertEqual(DecimalCodec.encodeForUserInput(Decimal(8), locale: usLocale), "8")
    }

    // MARK: - Bug 3: MultiCounterGridWidget & Control Center respect positive primary and allowSubtraction
    func testWidgetSnapshotPrimaryAndControlCenterAmountsWithNegativeOnlyPresets() {
        let negOnlyNoSub = CounterWidgetSnapshot(
            id: UUID(),
            name: "Test",
            formattedTotal: "0",
            totalValue: 0,
            targetProgress: nil,
            allowSubtraction: false,
            accentColor: .slateBlue,
            precision: .zero,
            quickPresets: [Decimal(-5)]
        )
        XCTAssertEqual(negOnlyNoSub.primaryPositiveAmount, Decimal(1))
        XCTAssertEqual(negOnlyNoSub.controlCenterAmount, Decimal(1))

        let negOnlyWithSub = CounterWidgetSnapshot(
            id: UUID(),
            name: "Test",
            formattedTotal: "0",
            totalValue: 0,
            targetProgress: nil,
            allowSubtraction: true,
            accentColor: .slateBlue,
            precision: .zero,
            quickPresets: [Decimal(-5)]
        )
        XCTAssertEqual(negOnlyWithSub.primaryPositiveAmount, Decimal(1))
        XCTAssertEqual(negOnlyWithSub.controlCenterAmount, Decimal(-5))

        let mixedNoSub = CounterWidgetSnapshot(
            id: UUID(),
            name: "Test",
            formattedTotal: "0",
            totalValue: 0,
            targetProgress: nil,
            allowSubtraction: false,
            accentColor: .slateBlue,
            precision: .zero,
            quickPresets: [Decimal(-5), Decimal(8)]
        )
        XCTAssertEqual(mixedNoSub.primaryPositiveAmount, Decimal(8))
        XCTAssertEqual(mixedNoSub.controlCenterAmount, Decimal(8))
    }

    // MARK: - Bug 4: Cross-process fresh fetch used in logEntry / setTotal / prune / export
    func testCrossProcessValidationAndExportSeeFreshEntries() throws {
        let container = RunningTotalStore.makeContainer(inMemory: true)
        let mainContext = ModelContext(container)
        let counter = Counter(name: "Water", unitLabel: "oz", allowNegativeTotals: false)
        mainContext.insert(counter)
        try mainContext.save()

        // Write +10 from a separate context (simulating widget extension)
        let widgetContext = ModelContext(container)
        let widgetCounter = try XCTUnwrap(RunningTotalStore.counter(with: counter.id, in: widgetContext))
        _ = try RunningTotalStore.logEntry(for: widgetCounter, amount: Decimal(10), in: widgetContext)

        // Subtracting -8 on mainContext should succeed because fresh entries sum to +10
        _ = try RunningTotalStore.logEntry(for: counter, amount: Decimal(-8), in: mainContext)

        // Subtracting another -5 should fail because fresh entries sum to +2
        XCTAssertThrowsError(try RunningTotalStore.logEntry(for: counter, amount: Decimal(-5), in: mainContext)) { err in
            XCTAssertEqual(err as? RunningTotalStoreError, .negativeTotalBlocked)
        }

        // Export with context includes both entries
        let csv = ExportEngine.makeCSV(counters: [counter], in: mainContext)
        XCTAssertTrue(csv.contains(",delta,10,oz,"))
        XCTAssertTrue(csv.contains(",delta,-8,oz,"))
    }

    // MARK: - Bug 5: Same-timestamp edit preserves original createdAt in non-negative validation
    func testSameTimestampSetCheckpointEditPreservesCreatedAtOrder() {
        let ts = makeDate(2026, 12, 9, hour: 12)
        let setEntry = EntryValue(
            id: UUID(),
            amount: Decimal(100),
            timestamp: ts,
            note: "",
            kind: .set,
            createdAt: ts.addingTimeInterval(1)
        )
        let deltaEntry = EntryValue(
            id: UUID(),
            amount: Decimal(-50),
            timestamp: ts,
            note: "",
            kind: .delta,
            createdAt: ts.addingTimeInterval(2)
        )

        // Editing setEntry from 100 -> 20 keeps its earlier createdAt, so 20 - 50 = -30 (must be blocked!)
        XCTAssertTrue(
            LedgerCalculator.wouldEditViolateNonNegative(
                allEntries: [setEntry, deltaEntry],
                editingID: setEntry.id,
                newAmount: Decimal(20),
                newTimestamp: ts,
                newKind: .set,
                allowNegativeTotals: false,
                cadence: .daily,
                calendar: utc
            )
        )

        // Editing setEntry from 100 -> 50 yields 50 - 50 = 0 (allowed)
        XCTAssertFalse(
            LedgerCalculator.wouldEditViolateNonNegative(
                allEntries: [setEntry, deltaEntry],
                editingID: setEntry.id,
                newAmount: Decimal(50),
                newTimestamp: ts,
                newKind: .set,
                allowNegativeTotals: false,
                cadence: .daily,
                calendar: utc
            )
        )
    }

    // MARK: - Bug 6: pruneDuplicateEmptyDefaultCounters preserves customized showKeypad / allowSubtraction
    func testPruneDoesNotDeleteDefaultCounterWithCustomizedInputOptions() throws {
        AppPreferences.locallyCreatedCounterIDs = []
        defer { AppPreferences.locallyCreatedCounterIDs = [] }
        let container = RunningTotalStore.makeContainer(inMemory: true)
        let context = ModelContext(container)

        let untouched = Counter(name: "Total", sortOrder: 0, createdAt: Date(timeIntervalSince1970: 1000))
        let customized = Counter(
            name: "Total",
            showKeypad: true,
            allowSubtraction: true,
            sortOrder: 1,
            createdAt: Date(timeIntervalSince1970: 2000)
        )
        context.insert(untouched)
        context.insert(customized)
        try context.save()
        AppPreferences.registerLocallyCreatedCounter(untouched.id)

        let pruned = RunningTotalStore.pruneDuplicateEmptyDefaultCounters(in: context)
        XCTAssertEqual(pruned, 1)

        let remaining = RunningTotalStore.activeCounters(in: context)
        XCTAssertEqual(remaining.count, 1)
        XCTAssertEqual(remaining[0].id, customized.id)
    }

    // MARK: - Bug 8: parseUserInput rejects malformed comma decimals in en_US instead of multiplying by 100
    func testParseUserInputDoesNotSilentlyMultiplyCommaDecimalInUSLocale() {
        let usLocale = Locale(identifier: "en_US")
        XCTAssertNil(DecimalCodec.parseUserInput("12,50", locale: usLocale))
        XCTAssertNil(DecimalCodec.parseUserInput("12,5", locale: usLocale))
        // Valid US grouping still works
        XCTAssertEqual(DecimalCodec.parseUserInput("1,234", locale: usLocale), Decimal(1234))
        XCTAssertEqual(DecimalCodec.parseUserInput("1,234.50", locale: usLocale), Decimal(string: "1234.50"))
    }

    // MARK: - Bug 9: Soft-deleting an entry enforces allowNegativeTotals when guarded
    func testTrySoftDeleteBlocksNegativePeriodTotal() throws {
        let container = RunningTotalStore.makeContainer(inMemory: true)
        let context = ModelContext(container)

        let counter = Counter(name: "Water", allowNegativeTotals: false, resetCadence: .daily)
        context.insert(counter)
        try context.save()

        let t1 = makeDate(2026, 12, 9, hour: 9)
        let t2 = makeDate(2026, 12, 9, hour: 10)
        let addEntry = try RunningTotalStore.logEntry(for: counter, amount: Decimal(10), timestamp: t1, in: context, calendar: utc)
        let subEntry = try RunningTotalStore.logEntry(for: counter, amount: Decimal(-8), timestamp: t2, in: context, calendar: utc)

        // Deleting +10 would leave -8 -> blocked
        XCTAssertThrowsError(try RunningTotalStore.trySoftDeleteEntry(addEntry, in: context, calendar: utc)) { err in
            XCTAssertEqual(err as? RunningTotalStoreError, .negativeTotalBlocked)
        }
        XCTAssertFalse(addEntry.isSoftDeleted)

        // Deleting -8 leaves +10 -> allowed
        try RunningTotalStore.trySoftDeleteEntry(subEntry, in: context, calendar: utc)
        XCTAssertTrue(subEntry.isSoftDeleted)
    }

    // MARK: - Bug 10: Widget timeline schedules midnight reset entry
    func testWidgetTimelineIncludesMidnightResetEntry() throws {
        let container = RunningTotalStore.makeContainer(inMemory: true)
        let context = ModelContext(container)

        let counter = Counter(name: "Water", resetCadence: .daily)
        context.insert(counter)
        try context.save()

        let noon = makeDate(2026, 12, 9, hour: 12)
        _ = try RunningTotalStore.logEntry(for: counter, amount: Decimal(32), timestamp: noon, in: context, calendar: utc)

        let entries = WidgetSnapshotLoader.singleTimelineEntries(
            preferredID: counter.id,
            now: noon,
            calendar: utc,
            in: context
        )
        XCTAssertEqual(entries.count, 2)
        XCTAssertEqual(entries[0].counter.totalValue, Decimal(32))
        XCTAssertEqual(entries[1].counter.totalValue, Decimal(0))
        XCTAssertEqual(entries[1].date, makeDate(2026, 12, 10, hour: 0))
    }

    // MARK: - Bug 11: Export preserves deterministic tie-breaker order and includes showKeypad / allowSubtraction
    func testExportDeterministicTieBreakerAndIncludesInputFlags() throws {
        let container = RunningTotalStore.makeContainer(inMemory: true)
        let context = ModelContext(container)

        let counter = Counter(name: "Water", showKeypad: true, allowSubtraction: true)
        context.insert(counter)
        try context.save()

        let ts = makeDate(2026, 12, 9, hour: 12)
        let e1 = LedgerEntry(amount: Decimal(100), timestamp: ts, kind: .set, createdAt: ts.addingTimeInterval(1), counter: counter)
        let e2 = LedgerEntry(amount: Decimal(-10), timestamp: ts, kind: .delta, createdAt: ts.addingTimeInterval(2), counter: counter)
        context.insert(e2)
        context.insert(e1)
        try context.save()

        let jsonData = try ExportEngine.makeJSON(counters: [counter], in: context)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(ExportDatabasePayload.self, from: jsonData)
        XCTAssertEqual(decoded.counters[0].showKeypad, true)
        XCTAssertEqual(decoded.counters[0].allowSubtraction, true)
        XCTAssertEqual(decoded.counters[0].entries.map(\.id), [e1.id, e2.id])
    }

    // MARK: - Bug 12: LedgerEntryAppEntity includes kind
    func testLedgerEntryAppEntityPreservesKind() {
        let setEntity = LedgerEntryAppEntity(id: UUID(), amount: 100, date: Date(), note: "", kind: LedgerEntryKind.set.rawValue)
        XCTAssertEqual(setEntity.kind, "set")
    }
}
