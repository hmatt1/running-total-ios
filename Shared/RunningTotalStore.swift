import Foundation
import SwiftData
import WidgetKit

public enum RunningTotalStoreError: Error, LocalizedError, Equatable {
    case zeroAmount
    case negativeTotalBlocked
    case counterNotFound

    public var errorDescription: String? {
        switch self {
        case .zeroAmount:
            return "Enter a non-zero number."
        case .negativeTotalBlocked:
            return "Negative totals are disabled for this counter."
        case .counterNotFound:
            return "Counter not found."
        }
    }
}

public enum RunningTotalStore {
    public static let schema = Schema([Counter.self, LedgerEntry.self])

    public static let sharedContainer: ModelContainer = makeContainer(inMemory: false)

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
                return try ModelContainer(for: schema, configurations: [config])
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
                return try ModelContainer(for: schema, configurations: [config])
            }

            // Fallback when running without App Group entitlement (e.g. simulator unit tests)
            let fallback = ModelConfiguration(
                schema: schema,
                isStoredInMemoryOnly: false,
                cloudKitDatabase: .none
            )
            return try ModelContainer(for: schema, configurations: [fallback])
        } catch {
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
        reloadWidgets()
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
        if LedgerCalculator.wouldViolateNonNegative(
            entries: counter.activeEntries.map(EntryValue.init),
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

    public static func softDeleteEntry(_ entry: LedgerEntry, in context: ModelContext) {
        entry.isSoftDeleted = true
        entry.deletedAt = Date()
        entry.updatedAt = Date()
        try? context.save()
        reloadWidgets()
    }

    public static func restoreEntry(_ entry: LedgerEntry, in context: ModelContext) {
        entry.isSoftDeleted = false
        entry.deletedAt = nil
        entry.updatedAt = Date()
        try? context.save()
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
        reloadWidgets()
    }

    public static func unarchiveCounter(_ counter: Counter, in context: ModelContext) {
        let nextOrder = (activeCounters(in: context).map(\.sortOrder).max() ?? -1) + 1
        counter.isArchived = false
        counter.sortOrder = nextOrder
        try? context.save()
        reloadWidgets()
    }

    public static func deleteCounter(_ counter: Counter, in context: ModelContext) {
        let deletedID = counter.id
        context.delete(counter)
        try? context.save()
        let fallback = ensureDefaultCounterExists(in: context)
        if AppPreferences.lastActiveCounterID == deletedID {
            AppPreferences.lastActiveCounterID = fallback.id
        }
        reloadWidgets()
    }

    public static func reloadWidgets() {
        WidgetCenter.shared.reloadAllTimelines()
        #if canImport(WidgetKit)
        ControlCenter.shared.reloadAllControls()
        #endif
        onCountersChanged?()
    }
}
