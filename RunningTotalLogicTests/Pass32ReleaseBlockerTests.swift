import SwiftData
import XCTest

final class Pass32ReleaseBlockerTests: XCTestCase {
    override func setUp() {
        super.setUp()
        AppPreferences.locallyCreatedCounterIDs = []
    }

    override func tearDown() {
        AppPreferences.locallyCreatedCounterIDs = []
        super.tearDown()
    }

    // MARK: - Prune: never delete unregistered (synced-in) counters

    func testPruneNeverDeletesUnregisteredEmptyTotalWhenPopulatedExists() throws {
        let container = RunningTotalStore.makeContainer(inMemory: true)
        let context = ModelContext(container)

        let populated = Counter(name: "Total", sortOrder: 0, createdAt: Date(timeIntervalSince1970: 1000))
        let syncedIn = Counter(name: "Total", sortOrder: 1, createdAt: Date(timeIntervalSince1970: 2000))
        context.insert(populated)
        context.insert(syncedIn)
        try context.save()
        _ = try RunningTotalStore.logEntry(for: populated, amount: Decimal(10), in: context)
        // syncedIn is deliberately not registered: it simulates a counter synced
        // in from another device, which this install never created locally.

        let pruned = RunningTotalStore.pruneDuplicateEmptyDefaultCounters(in: context)
        XCTAssertEqual(pruned, 0)
        XCTAssertEqual(Set(RunningTotalStore.activeCounters(in: context).map(\.id)), Set([populated.id, syncedIn.id]))
    }

    func testPruneDeletesRegisteredEmptyDuplicateWhenPopulatedExists() throws {
        let container = RunningTotalStore.makeContainer(inMemory: true)
        let context = ModelContext(container)

        let populated = Counter(name: "Total", sortOrder: 0, createdAt: Date(timeIntervalSince1970: 1000))
        let localDuplicate = Counter(name: "Total", sortOrder: 1, createdAt: Date(timeIntervalSince1970: 2000))
        context.insert(populated)
        context.insert(localDuplicate)
        try context.save()
        _ = try RunningTotalStore.logEntry(for: populated, amount: Decimal(10), in: context)
        AppPreferences.registerLocallyCreatedCounter(localDuplicate.id)

        let pruned = RunningTotalStore.pruneDuplicateEmptyDefaultCounters(in: context)
        XCTAssertEqual(pruned, 1)
        XCTAssertEqual(RunningTotalStore.activeCounters(in: context).map(\.id), [populated.id])
        XCTAssertFalse(AppPreferences.locallyCreatedCounterIDs.contains(localDuplicate.id))
    }

    // MARK: - Prune: deterministic survivor when all Totals are untouched empties

    func testPruneAllUntouchedOlderUnregisteredNewerRegisteredPrunesNewer() throws {
        let container = RunningTotalStore.makeContainer(inMemory: true)
        let context = ModelContext(container)

        let older = Counter(name: "Total", sortOrder: 0, createdAt: Date(timeIntervalSince1970: 1000))
        let newer = Counter(name: "Total", sortOrder: 1, createdAt: Date(timeIntervalSince1970: 2000))
        context.insert(older)
        context.insert(newer)
        try context.save()
        AppPreferences.registerLocallyCreatedCounter(newer.id)

        let pruned = RunningTotalStore.pruneDuplicateEmptyDefaultCounters(in: context)
        XCTAssertEqual(pruned, 1)
        XCTAssertEqual(RunningTotalStore.activeCounters(in: context).map(\.id), [older.id])
    }

    func testPruneAllUntouchedOlderRegisteredNewerUnregisteredPrunesNothing() throws {
        let container = RunningTotalStore.makeContainer(inMemory: true)
        let context = ModelContext(container)

        let older = Counter(name: "Total", sortOrder: 0, createdAt: Date(timeIntervalSince1970: 1000))
        let newer = Counter(name: "Total", sortOrder: 1, createdAt: Date(timeIntervalSince1970: 2000))
        context.insert(older)
        context.insert(newer)
        try context.save()
        AppPreferences.registerLocallyCreatedCounter(older.id)

        let pruned = RunningTotalStore.pruneDuplicateEmptyDefaultCounters(in: context)
        XCTAssertEqual(pruned, 0)
        XCTAssertEqual(Set(RunningTotalStore.activeCounters(in: context).map(\.id)), Set([older.id, newer.id]))
    }

    func testPruneNoOpCleansStaleRegistryIDs() throws {
        let container = RunningTotalStore.makeContainer(inMemory: true)
        let context = ModelContext(container)

        let existing = Counter(name: "Total", sortOrder: 0)
        context.insert(existing)
        try context.save()

        let staleID = UUID()
        AppPreferences.registerLocallyCreatedCounter(existing.id)
        AppPreferences.registerLocallyCreatedCounter(staleID)

        let pruned = RunningTotalStore.pruneDuplicateEmptyDefaultCounters(in: context)
        XCTAssertEqual(pruned, 0)
        XCTAssertFalse(AppPreferences.locallyCreatedCounterIDs.contains(staleID))
        XCTAssertTrue(AppPreferences.locallyCreatedCounterIDs.contains(existing.id))
    }

    // MARK: - parseUserInput: leading-zero first group and Indian grouping

    func testParseUserInputLeadingZeroFirstGroupIsDecimalNotGrouping() {
        let de = Locale(identifier: "de_DE")
        let us = Locale(identifier: "en_US")

        // de_DE: "." is the grouping separator, so "0.500" must fall through
        // to the "."-as-decimal fallback rather than reading as 500.
        XCTAssertEqual(DecimalCodec.parseUserInput("0.500", locale: de), Decimal(string: "0.5"))
        XCTAssertEqual(DecimalCodec.parseUserInput("0,500", locale: de), Decimal(string: "0.5"))
        XCTAssertNil(DecimalCodec.parseUserInput("0,500", locale: us))
        // Genuine de_DE grouping still works.
        XCTAssertEqual(DecimalCodec.parseUserInput("1.234", locale: de), Decimal(1234))
    }

    func testParseUserInputWhitespaceGroupingAndSignedLeadingZero() {
        let fr = Locale(identifier: "fr_FR")
        let de = Locale(identifier: "de_DE")
        let us = Locale(identifier: "en_US")

        XCTAssertNil(DecimalCodec.parseUserInput("0\u{202F}500,5", locale: fr))
        XCTAssertEqual(DecimalCodec.parseUserInput("1\u{202F}234,5", locale: fr), Decimal(string: "1234.5"))
        XCTAssertNil(DecimalCodec.parseUserInput("0 500,5", locale: fr))
        XCTAssertEqual(DecimalCodec.parseUserInput("1 234,5", locale: fr), Decimal(string: "1234.5"))
        XCTAssertNil(DecimalCodec.parseUserInput("0\u{00A0}500,5", locale: fr))
        XCTAssertEqual(DecimalCodec.parseUserInput("-0.500", locale: de), Decimal(string: "-0.5"))
        XCTAssertNil(DecimalCodec.parseUserInput("0,000.5", locale: us))
    }

    func testParseSignedUserInputWhitespaceAfterSignAndTrailingWhitespace() {
        let us = Locale(identifier: "en_US")
        let de = Locale(identifier: "de_DE")

        XCTAssertEqual(DecimalCodec.parseSignedUserInput("+ 8", locale: us), Decimal(8))
        XCTAssertEqual(DecimalCodec.parseSignedUserInput("\u{2212} 5,25", locale: de), Decimal(string: "-5.25"))
        XCTAssertEqual(DecimalCodec.parseSignedUserInput("8 ", locale: us), Decimal(8))
    }

    func testParseUserInputIndianGroupingInINRegionOnly() {
        let enIN = Locale(identifier: "en_IN")
        let enUS = Locale(identifier: "en_US")

        XCTAssertEqual(DecimalCodec.parseUserInput("1,00,000", locale: enIN), Decimal(100000))
        XCTAssertEqual(DecimalCodec.parseUserInput("1,00,000.50", locale: enIN), Decimal(string: "100000.50"))
        XCTAssertNil(DecimalCodec.parseUserInput("1,23,456", locale: enUS))
    }

    // MARK: - EntryEditorSheet sign helpers

    func testEntryEditorInitialIsNegativePreservesAmountSign() {
        XCTAssertTrue(
            EntryEditorSheet.initialIsNegative(amount: Decimal(-50), kind: .set, allowNegativeTotals: false)
        )
        XCTAssertTrue(
            EntryEditorSheet.initialIsNegative(amount: Decimal(-50), kind: .set, allowNegativeTotals: true)
        )
        XCTAssertFalse(
            EntryEditorSheet.initialIsNegative(amount: Decimal(50), kind: .set, allowNegativeTotals: true)
        )
    }

    func testEntryEditorSignedAmount() {
        XCTAssertEqual(EntryEditorSheet.signedAmount(Decimal(20), isNegative: true), Decimal(-20))
        XCTAssertEqual(EntryEditorSheet.signedAmount(Decimal(20), isNegative: false), Decimal(20))
        XCTAssertEqual(EntryEditorSheet.signedAmount(Decimal(0), isNegative: true), Decimal(0))
    }

    func testEntryEditorShowsSignPicker() {
        XCTAssertTrue(EntryEditorSheet.showsSignPicker(kind: .set, allowNegativeTotals: true, amount: Decimal(20)))
        XCTAssertTrue(EntryEditorSheet.showsSignPicker(kind: .set, allowNegativeTotals: false, amount: Decimal(-20)))
        XCTAssertFalse(EntryEditorSheet.showsSignPicker(kind: .set, allowNegativeTotals: false, amount: Decimal(20)))
        XCTAssertFalse(EntryEditorSheet.showsSignPicker(kind: .set, allowNegativeTotals: false, amount: Decimal(0)))
        XCTAssertTrue(EntryEditorSheet.showsSignPicker(kind: .delta, allowNegativeTotals: true, amount: Decimal(20)))
        XCTAssertTrue(EntryEditorSheet.showsSignPicker(kind: .delta, allowNegativeTotals: false, amount: Decimal(20)))
        XCTAssertTrue(EntryEditorSheet.showsSignPicker(kind: .delta, allowNegativeTotals: false, amount: Decimal(-20)))
    }
}
