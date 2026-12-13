import Foundation
import os
import SwiftData
import WidgetKit

public enum RunningTotalStoreError: Error, LocalizedError, Equatable {
    case zeroAmount
    case negativeTotalBlocked
    case counterNotFound
    case counterArchived

    public var errorDescription: String? {
        switch self {
        case .zeroAmount:
            return "Enter a non-zero number."
        case .negativeTotalBlocked:
            return "Negative totals are disabled for this counter."
        case .counterNotFound:
            return "Counter not found."
        case .counterArchived:
            return "This counter is archived."
        }
    }
}

public enum RunningTotalStore {
    private static let log = Logger(subsystem: "com.hmatt1.myrunningtotal", category: "Store")

    public static let schema = Schema([Counter.self, LedgerEntry.self])

    public static let sharedContainer: ModelContainer = makeContainer(inMemory: false)

    public private(set) static var cloudKitStoreState: CloudKitStoreState = .notInitialized

    public static var onCountersChanged: (() -> Void)?

    private static var isAppExtension: Bool {
        Bundle.main.bundlePath.hasSuffix(".appex")
    }

    public static func makeContainer(inMemory: Bool = false) -> ModelContainer {
        do {
            if inMemory {
                let config = ModelConfiguration(
                    schema: schema,
                    isStoredInMemoryOnly: true,
                    cloudKitDatabase: .none
                )
                let container = try ModelContainer(for: schema, configurations: [config])
                if cloudKitStoreState == .notInitialized {
                    cloudKitStoreState = .disabledInMemory
                }
                return container
            }

            if let storeURL = AppGroup.storeURL {
                // Keep widget extensions well under WidgetKit's ~30 MB RAM limit by letting
                // the main app own CloudKit sync while both share the same App Group SQLite store.
                let cloudKit: ModelConfiguration.CloudKitDatabase = isAppExtension
                    ? .none
                    : .private(AppGroup.cloudKitContainerIdentifier)
                let config = ModelConfiguration(
                    schema: schema,
                    url: storeURL,
                    cloudKitDatabase: cloudKit
                )
                let container = try ModelContainer(for: schema, configurations: [config])
                cloudKitStoreState = isAppExtension
                    ? .disabledAppExtension
                    : .enabled(containerID: AppGroup.cloudKitContainerIdentifier)
                return container
            }

            // Fallback when running without App Group entitlement (e.g. simulator unit tests)
            let fallback = ModelConfiguration(
                schema: schema,
                isStoredInMemoryOnly: false,
                cloudKitDatabase: .none
            )
            let container = try ModelContainer(for: schema, configurations: [fallback])
            cloudKitStoreState = .disabledNoAppGroup
            return container
        } catch {
            log.error("CloudKit ModelContainer failed; falling back to local store: \(String(describing: error), privacy: .public)")
            cloudKitStoreState = .fallbackLocal(error: error.localizedDescription)
            // Last-resort local store without CloudKit, still preserving the shared App Group URL
            // so the main app and widget extension never diverge onto separate SQLite files.
            let localConfig: ModelConfiguration
            if !inMemory, let storeURL = AppGroup.storeURL {
                localConfig = ModelConfiguration(
                    schema: schema,
                    url: storeURL,
                    cloudKitDatabase: .none
                )
            } else {
                localConfig = ModelConfiguration(
                    schema: schema,
                    isStoredInMemoryOnly: inMemory,
                    cloudKitDatabase: .none
                )
            }
            do {
                return try ModelContainer(for: schema, configurations: [localConfig])
            } catch {
                fatalError("Failed to initialize SwiftData ModelContainer: \(error)")
            }
        }
    }

    @discardableResult
    public static func ensureDefaultCounterExists(in context: ModelContext) -> Counter {
        let active = activeCounters(in: context)
        if let first = active.first {
            return first
        }
        let counter = Counter(name: "Total", sortOrder: 0)
        context.insert(counter)
        try? context.save()
        AppPreferences.registerLocallyCreatedCounter(counter.id)
        reloadWidgets(countersChanged: true)
        return counter
    }

    public static func activeCounters(in context: ModelContext) -> [Counter] {
        let descriptor = FetchDescriptor<Counter>(
            predicate: #Predicate { !$0.isArchived },
            sortBy: [SortDescriptor(\.sortOrder, order: .forward), SortDescriptor(\.createdAt, order: .forward)]
        )
        return (try? context.fetch(descriptor)) ?? []
    }

    public static func archivedCounters(in context: ModelContext) -> [Counter] {
        let descriptor = FetchDescriptor<Counter>(
            predicate: #Predicate { $0.isArchived },
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)]
        )
        return (try? context.fetch(descriptor)) ?? []
    }

    public static func allCounters(in context: ModelContext) -> [Counter] {
        let descriptor = FetchDescriptor<Counter>(
            sortBy: [SortDescriptor(\.sortOrder, order: .forward), SortDescriptor(\.createdAt, order: .forward)]
        )
        return (try? context.fetch(descriptor)) ?? []
    }

    public static func counter(with id: UUID, in context: ModelContext) -> Counter? {
        let descriptor = FetchDescriptor<Counter>(predicate: #Predicate { $0.id == id })
        return (try? context.fetch(descriptor))?.first
    }

    public static func activeCounter(with id: UUID, in context: ModelContext) -> Counter? {
        guard let match = counter(with: id, in: context), !match.isArchived else {
            return nil
        }
        return match
    }

    /// Fetches all non-deleted entries in a single query grouped by counter ID.
    public static func fetchAllActiveEntriesGroupedByCounter(in context: ModelContext) -> [UUID: [LedgerEntry]] {
        let descriptor = FetchDescriptor<LedgerEntry>(
            predicate: #Predicate { !$0.isSoftDeleted }
        )
        let all = (try? context.fetch(descriptor)) ?? []
        var grouped: [UUID: [LedgerEntry]] = [:]
        for entry in all {
            if let counterID = entry.counter?.id {
                grouped[counterID, default: []].append(entry)
            }
        }
        return grouped
    }

    /// Fetches non-deleted entries directly from the persistent store so cross-process
    /// widget/intent writes are always reflected immediately without stale relationship caches.
    public static func fetchActiveEntries(for counterID: UUID, in context: ModelContext) -> [LedgerEntry] {
        fetchAllActiveEntriesGroupedByCounter(in: context)[counterID] ?? []
    }

    /// Removes duplicate untouched default "Total" counters created during a multi-device
    /// CloudKit first-install race, while never removing customized counters or any counter with entries.
    ///
    /// Safety invariant: only counters whose IDs are in the device-local registry
    /// (`AppPreferences.locallyCreatedCounterIDs`, populated when this install creates a
    /// counter) are ever eligible for deletion. Counters synced in from another device
    /// were never created here, so they are never in this device's registry and are
    /// never pruned — even if they look like untouched empty defaults. By the same
    /// reasoning, duplicates created before this registry existed are left alone:
    /// with no local record of who created what, cleanup would risk deleting the
    /// wrong device's counter, so safety takes precedence over cleanup.
    @discardableResult
    public static func pruneDuplicateEmptyDefaultCounters(in context: ModelContext) -> Int {
        let existingIDs = Set(allCounters(in: context).map(\.id))
        let storedLocallyCreatedIDs = AppPreferences.locallyCreatedCounterIDs
        let cleanedLocallyCreatedIDs = storedLocallyCreatedIDs.intersection(existingIDs)
        if cleanedLocallyCreatedIDs != storedLocallyCreatedIDs {
            AppPreferences.locallyCreatedCounterIDs = cleanedLocallyCreatedIDs
        }

        let active = activeCounters(in: context)
        guard active.count >= 2 else { return 0 }

        let allEntriesDescriptor = FetchDescriptor<LedgerEntry>()
        let allEntries = (try? context.fetch(allEntriesDescriptor)) ?? []
        let counterIDsWithEntries = Set(allEntries.compactMap { $0.counter?.id })

        func isUntouchedEmptyDefault(_ c: Counter) -> Bool {
            c.name == "Total"
                && c.unitLabel.isEmpty
                && c.unitPosition == .suffix
                && c.targetValueString == nil
                && c.quickPresets.isEmpty
                && c.resetCadence == .never
                && c.accentColor == .slateBlue
                && c.decimalPrecision == .auto
                && c.showKeypad == false
                && c.allowSubtraction == false
                && c.allowNegativeTotals == true
                && !counterIDsWithEntries.contains(c.id)
                && (c.entries ?? []).isEmpty
        }

        let totalNamedCounters = active.filter { $0.name == "Total" }
        guard totalNamedCounters.count >= 2 else { return 0 }

        let untouchedDefaults = totalNamedCounters
            .filter(isUntouchedEmptyDefault)
            .sorted { $0.createdAt < $1.createdAt }
        guard !untouchedDefaults.isEmpty else { return 0 }

        // Only locally-created counters are prune candidates; synced-in IDs are never deleted.
        let locallyCreatedIDs = cleanedLocallyCreatedIDs
        let candidates = untouchedDefaults.filter { locallyCreatedIDs.contains($0.id) }
        guard !candidates.isEmpty else { return 0 }

        let hasPopulatedOrCustomTotal = totalNamedCounters.contains { !isUntouchedEmptyDefault($0) }
        // Deterministic survivor: oldest "Total" overall (createdAt, then uuidString),
        // whether or not it is a local candidate.
        let survivor = totalNamedCounters.sorted {
            if $0.createdAt != $1.createdAt { return $0.createdAt < $1.createdAt }
            return $0.id.uuidString < $1.id.uuidString
        }.first
        // If another populated/customized "Total" exists, prune all local untouched empty candidates.
        // Otherwise keep the survivor and prune local candidates other than it.
        let toDelete: [Counter] = hasPopulatedOrCustomTotal
            ? candidates
            : candidates.filter { $0.id != survivor?.id }

        guard !toDelete.isEmpty else { return 0 }
        let deletedIDs = Set(toDelete.map(\.id))
        for dup in toDelete {
            context.delete(dup)
        }
        do {
            try context.save()
        } catch {
            return 0
        }
        if let lastID = AppPreferences.lastActiveCounterID, deletedIDs.contains(lastID) {
            AppPreferences.lastActiveCounterID = activeCounters(in: context).first?.id
        }
        // Drop deleted IDs and any stale registry IDs that no longer exist.
        let survivingIDs = Set(allCounters(in: context).map(\.id))
        AppPreferences.locallyCreatedCounterIDs = locallyCreatedIDs
            .subtracting(deletedIDs)
            .intersection(survivingIDs)
        reloadWidgets(countersChanged: true)
        return toDelete.count
    }

    @discardableResult
    public static func logEntry(
        for counter: Counter,
        amount: Decimal,
        timestamp: Date = Date(),
        note: String = "",
        in context: ModelContext,
        calendar: Calendar = .current
    ) throws -> LedgerEntry {
        guard !amount.isNaN, amount != 0 else {
            throw RunningTotalStoreError.zeroAmount
        }
        let liveEntries = fetchActiveEntries(for: counter.id, in: context).map(EntryValue.init)
        if LedgerCalculator.wouldViolateNonNegative(
            entries: liveEntries,
            adding: amount,
            at: timestamp,
            allowNegativeTotals: counter.allowNegativeTotals,
            cadence: counter.resetCadence,
            weeklyStartDay: counter.weeklyStartDay,
            monthlyStartDay: counter.monthlyStartDay,
            calendar: calendar
        ) {
            throw RunningTotalStoreError.negativeTotalBlocked
        }

        let entry = LedgerEntry(
            amount: amount,
            timestamp: timestamp,
            note: note,
            counter: counter
        )
        context.insert(entry)
        if counter.entries == nil {
            counter.entries = [entry]
        } else if !(counter.entries?.contains(where: { $0.id == entry.id }) ?? false) {
            counter.entries?.append(entry)
        }
        try context.save()
        reloadWidgets()
        return entry
    }

    @discardableResult
    public static func setTotal(
        for counter: Counter,
        to value: Decimal,
        timestamp: Date = Date(),
        note: String = "",
        in context: ModelContext,
        calendar: Calendar = .current
    ) throws -> LedgerEntry {
        guard !value.isNaN else {
            throw RunningTotalStoreError.zeroAmount
        }
        let liveEntries = fetchActiveEntries(for: counter.id, in: context).map(EntryValue.init)
        if LedgerCalculator.wouldViolateNonNegative(
            entries: liveEntries,
            adding: value,
            at: timestamp,
            kind: .set,
            allowNegativeTotals: counter.allowNegativeTotals,
            cadence: counter.resetCadence,
            weeklyStartDay: counter.weeklyStartDay,
            monthlyStartDay: counter.monthlyStartDay,
            calendar: calendar
        ) {
            throw RunningTotalStoreError.negativeTotalBlocked
        }

        let entry = LedgerEntry(
            amount: value,
            timestamp: timestamp,
            note: note,
            kind: .set,
            counter: counter
        )
        context.insert(entry)
        if counter.entries == nil {
            counter.entries = [entry]
        } else if !(counter.entries?.contains(where: { $0.id == entry.id }) ?? false) {
            counter.entries?.append(entry)
        }
        try context.save()
        reloadWidgets()
        return entry
    }

    public static func trySoftDeleteEntry(
        _ entry: LedgerEntry,
        in context: ModelContext,
        calendar: Calendar = .current
    ) throws {
        guard !entry.isSoftDeleted else { return }
        if let counter = entry.counter, !counter.allowNegativeTotals {
            let liveEntries = fetchActiveEntries(for: counter.id, in: context).map(EntryValue.init)
            if LedgerCalculator.wouldDeleteViolateNonNegative(
                allEntries: liveEntries,
                deletingID: entry.id,
                allowNegativeTotals: false,
                cadence: counter.resetCadence,
                weeklyStartDay: counter.weeklyStartDay,
                monthlyStartDay: counter.monthlyStartDay,
                calendar: calendar
            ) {
                throw RunningTotalStoreError.negativeTotalBlocked
            }
        }
        try softDeleteEntry(entry, in: context)
    }

    public static func softDeleteEntry(_ entry: LedgerEntry, in context: ModelContext) throws {
        let oldIsSoftDeleted = entry.isSoftDeleted
        let oldDeletedAt = entry.deletedAt
        let oldUpdatedAt = entry.updatedAt
        entry.isSoftDeleted = true
        entry.deletedAt = Date()
        entry.updatedAt = Date()
        do {
            try context.save()
        } catch {
            entry.isSoftDeleted = oldIsSoftDeleted
            entry.deletedAt = oldDeletedAt
            entry.updatedAt = oldUpdatedAt
            throw error
        }
        reloadWidgets()
    }

    public static func tryRestoreEntry(
        _ entry: LedgerEntry,
        in context: ModelContext,
        calendar: Calendar = .current
    ) throws {
        guard entry.isSoftDeleted else { return }
        if let counter = entry.counter, !counter.allowNegativeTotals {
            let liveEntries = fetchActiveEntries(for: counter.id, in: context).map(EntryValue.init)
            if LedgerCalculator.wouldViolateNonNegative(
                entries: liveEntries,
                adding: entry.amount,
                at: entry.timestamp,
                kind: entry.kind,
                id: entry.id,
                createdAt: entry.createdAt,
                allowNegativeTotals: false,
                cadence: counter.resetCadence,
                weeklyStartDay: counter.weeklyStartDay,
                monthlyStartDay: counter.monthlyStartDay,
                calendar: calendar
            ) {
                throw RunningTotalStoreError.negativeTotalBlocked
            }
        }
        try restoreEntry(entry, in: context)
    }

    public static func restoreEntry(_ entry: LedgerEntry, in context: ModelContext) throws {
        let oldIsSoftDeleted = entry.isSoftDeleted
        let oldDeletedAt = entry.deletedAt
        let oldUpdatedAt = entry.updatedAt
        entry.isSoftDeleted = false
        entry.deletedAt = nil
        entry.updatedAt = Date()
        do {
            try context.save()
        } catch {
            entry.isSoftDeleted = oldIsSoftDeleted
            entry.deletedAt = oldDeletedAt
            entry.updatedAt = oldUpdatedAt
            throw error
        }
        reloadWidgets()
    }

    public static func archiveCounter(_ counter: Counter, in context: ModelContext) {
        let archivedID = counter.id
        counter.isArchived = true
        try? context.save()
        let fallback = ensureDefaultCounterExists(in: context)
        if AppPreferences.lastActiveCounterID == archivedID {
            AppPreferences.lastActiveCounterID = fallback.id
        }
        reloadWidgets(countersChanged: true)
    }

    public static func unarchiveCounter(_ counter: Counter, in context: ModelContext) {
        let nextOrder = (activeCounters(in: context).map(\.sortOrder).max() ?? -1) + 1
        counter.isArchived = false
        counter.sortOrder = nextOrder
        try? context.save()
        reloadWidgets(countersChanged: true)
    }

    public static func deleteCounter(_ counter: Counter, in context: ModelContext) {
        let deletedID = counter.id
        context.delete(counter)
        try? context.save()
        let fallback = ensureDefaultCounterExists(in: context)
        if AppPreferences.lastActiveCounterID == deletedID {
            AppPreferences.lastActiveCounterID = fallback.id
        }
        reloadWidgets(countersChanged: true)
    }

    public static func reloadWidgets(countersChanged: Bool = false) {
        WidgetCenter.shared.reloadAllTimelines()
        #if canImport(WidgetKit)
        ControlCenter.shared.reloadAllControls()
        #endif
        if countersChanged {
            onCountersChanged?()
        }
    }
}
