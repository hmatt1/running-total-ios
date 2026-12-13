import Foundation
import SwiftData
import WidgetKit

public struct CounterWidgetSnapshot: Identifiable, Sendable {
    public let id: UUID
    public let name: String
    public let formattedTotal: String
    public let totalValue: Decimal
    public let formattedTarget: String?
    public let targetProgress: Double?
    public let periodLabel: String?
    public let allowSubtraction: Bool
    public let accentColor: AccentColorToken
    public let precision: DecimalPrecision
    public let quickPresets: [Decimal]

    public init(
        id: UUID,
        name: String,
        formattedTotal: String,
        totalValue: Decimal,
        formattedTarget: String? = nil,
        targetProgress: Double?,
        periodLabel: String? = nil,
        allowSubtraction: Bool = false,
        accentColor: AccentColorToken,
        precision: DecimalPrecision,
        quickPresets: [Decimal]
    ) {
        self.id = id
        self.name = name
        self.formattedTotal = formattedTotal
        self.totalValue = totalValue
        self.formattedTarget = formattedTarget
        self.targetProgress = targetProgress
        self.periodLabel = periodLabel
        self.allowSubtraction = allowSubtraction
        self.accentColor = accentColor
        self.precision = precision
        self.quickPresets = quickPresets
    }

    public var primaryPositiveAmount: Decimal {
        quickPresets.first(where: { $0 > 0 }) ?? Decimal(1)
    }

    public var controlCenterAmount: Decimal {
        if allowSubtraction {
            return quickPresets.first ?? Decimal(1)
        }
        return primaryPositiveAmount
    }

    public static let placeholder = CounterWidgetSnapshot(
        id: UUID(),
        name: "Water",
        formattedTotal: "48 oz",
        totalValue: 48,
        formattedTarget: "64 oz",
        targetProgress: 0.75,
        periodLabel: "Today",
        allowSubtraction: true,
        accentColor: .slateBlue,
        precision: .zero,
        quickPresets: [8, 16, -8]
    )
}

public struct SingleCounterTimelineEntry: TimelineEntry {
    public let date: Date
    public let counter: CounterWidgetSnapshot
}

public struct MultiCounterTimelineEntry: TimelineEntry {
    public let date: Date
    public let counters: [CounterWidgetSnapshot]
}

public enum WidgetSnapshotLoader {
    public static func makeSnapshot(
        from counter: Counter,
        asOf: Date = Date(),
        calendar: Calendar = .current,
        entries: [EntryValue]? = nil,
        in context: ModelContext? = nil
    ) -> CounterWidgetSnapshot {
        let total: Decimal
        if let entries {
            total = LedgerCalculator.currentTotal(
                entries: entries,
                cadence: counter.resetCadence,
                weeklyStartDay: counter.weeklyStartDay,
                monthlyStartDay: counter.monthlyStartDay,
                asOf: asOf,
                calendar: calendar
            )
        } else if let context {
            let fetched = RunningTotalStore.fetchActiveEntries(for: counter.id, in: context).map(EntryValue.init)
            total = LedgerCalculator.currentTotal(
                entries: fetched,
                cadence: counter.resetCadence,
                weeklyStartDay: counter.weeklyStartDay,
                monthlyStartDay: counter.monthlyStartDay,
                asOf: asOf,
                calendar: calendar
            )
        } else {
            total = LedgerCalculator.currentTotal(for: counter, asOf: asOf, calendar: calendar)
        }
        let formatted = DecimalFormatting.formatTotal(
            total,
            precision: counter.decimalPrecision,
            unitLabel: counter.unitLabel,
            unitPosition: counter.unitPosition
        )
        let formattedTarget: String? = counter.targetValue.map { target in
            DecimalFormatting.formatTotal(
                target,
                precision: counter.decimalPrecision,
                unitLabel: counter.unitLabel,
                unitPosition: counter.unitPosition
            )
        }
        let progress = LedgerCalculator.targetProgress(total: total, target: counter.targetValue)
        let periodLabel: String? = {
            switch counter.resetCadence {
            case .never: return nil
            case .daily: return "Today"
            case .weekly: return "This Week"
            case .monthly: return "This Month"
            }
        }()
        return CounterWidgetSnapshot(
            id: counter.id,
            name: counter.name,
            formattedTotal: formatted,
            totalValue: total,
            formattedTarget: formattedTarget,
            targetProgress: progress,
            periodLabel: periodLabel,
            allowSubtraction: counter.allowSubtraction,
            accentColor: counter.accentColor,
            precision: counter.decimalPrecision,
            quickPresets: counter.quickPresets
        )
    }

    public static func loadSingle(
        preferredID: UUID?,
        asOf: Date = Date(),
        calendar: Calendar = .current,
        in context: ModelContext = ModelContext(RunningTotalStore.sharedContainer)
    ) -> CounterWidgetSnapshot {
        let active = RunningTotalStore.activeCounters(in: context)
        if let preferredID, let match = active.first(where: { $0.id == preferredID }) {
            return makeSnapshot(from: match, asOf: asOf, calendar: calendar, in: context)
        }
        if let first = active.first {
            return makeSnapshot(from: first, asOf: asOf, calendar: calendar, in: context)
        }
        return .placeholder
    }

    public static func loadMulti(
        preferredIDs: [UUID],
        asOf: Date = Date(),
        calendar: Calendar = .current,
        in context: ModelContext = ModelContext(RunningTotalStore.sharedContainer)
    ) -> [CounterWidgetSnapshot] {
        let active = RunningTotalStore.activeCounters(in: context)
        guard !active.isEmpty else { return [.placeholder] }

        var chosen: [Counter] = []
        for id in preferredIDs {
            if let match = active.first(where: { $0.id == id }), !chosen.contains(where: { $0.id == match.id }) {
                chosen.append(match)
            }
        }
        if chosen.isEmpty {
            chosen = Array(active.prefix(4))
        }
        let grouped = RunningTotalStore.fetchAllActiveEntriesGroupedByCounter(in: context)
        return chosen.prefix(4).map { counter in
            let entries = (grouped[counter.id] ?? []).map(EntryValue.init)
            return makeSnapshot(from: counter, asOf: asOf, calendar: calendar, entries: entries)
        }
    }

    /// Computes next midnight so daily/weekly/monthly counters refresh automatically at reset boundaries.
    public static func nextRefreshDate(after date: Date = Date(), calendar: Calendar = .current) -> Date {
        let startOfDay = calendar.startOfDay(for: date)
        let rawNext = calendar.date(byAdding: .day, value: 1, to: startOfDay) ?? date.addingTimeInterval(3600)
        return calendar.startOfDay(for: rawNext)
    }

    public static func singleTimelineEntries(
        preferredID: UUID?,
        now: Date = Date(),
        calendar: Calendar = .current,
        in context: ModelContext = ModelContext(RunningTotalStore.sharedContainer)
    ) -> [SingleCounterTimelineEntry] {
        let nextRefresh = nextRefreshDate(after: now, calendar: calendar)
        let currentSnap = loadSingle(preferredID: preferredID, asOf: now, calendar: calendar, in: context)
        let midnightSnap = loadSingle(preferredID: preferredID, asOf: nextRefresh, calendar: calendar, in: context)
        return [
            SingleCounterTimelineEntry(date: now, counter: currentSnap),
            SingleCounterTimelineEntry(date: nextRefresh, counter: midnightSnap)
        ]
    }

    public static func multiTimelineEntries(
        preferredIDs: [UUID],
        now: Date = Date(),
        calendar: Calendar = .current,
        in context: ModelContext = ModelContext(RunningTotalStore.sharedContainer)
    ) -> [MultiCounterTimelineEntry] {
        let nextRefresh = nextRefreshDate(after: now, calendar: calendar)
        let currentSnaps = loadMulti(preferredIDs: preferredIDs, asOf: now, calendar: calendar, in: context)
        let midnightSnaps = loadMulti(preferredIDs: preferredIDs, asOf: nextRefresh, calendar: calendar, in: context)
        return [
            MultiCounterTimelineEntry(date: now, counters: currentSnaps),
            MultiCounterTimelineEntry(date: nextRefresh, counters: midnightSnaps)
        ]
    }
}

public struct SingleCounterProvider: AppIntentTimelineProvider {
    public init() {}

    public func placeholder(in context: Context) -> SingleCounterTimelineEntry {
        SingleCounterTimelineEntry(date: Date(), counter: .placeholder)
    }

    public func snapshot(for configuration: SelectSingleCounterIntent, in context: Context) async -> SingleCounterTimelineEntry {
        let snap = WidgetSnapshotLoader.loadSingle(preferredID: configuration.counter?.id)
        return SingleCounterTimelineEntry(date: Date(), counter: snap)
    }

    public func timeline(for configuration: SelectSingleCounterIntent, in context: Context) async -> Timeline<SingleCounterTimelineEntry> {
        let now = Date()
        let entries = WidgetSnapshotLoader.singleTimelineEntries(preferredID: configuration.counter?.id, now: now)
        let nextRefresh = WidgetSnapshotLoader.nextRefreshDate(after: now)
        return Timeline(entries: entries, policy: .after(nextRefresh))
    }
}

public struct MultiCounterProvider: AppIntentTimelineProvider {
    public init() {}

    public func placeholder(in context: Context) -> MultiCounterTimelineEntry {
        MultiCounterTimelineEntry(date: Date(), counters: [.placeholder])
    }

    public func snapshot(for configuration: SelectMultiCountersIntent, in context: Context) async -> MultiCounterTimelineEntry {
        let snaps = WidgetSnapshotLoader.loadMulti(preferredIDs: configuration.selectedIDs)
        return MultiCounterTimelineEntry(date: Date(), counters: snaps)
    }

    public func timeline(for configuration: SelectMultiCountersIntent, in context: Context) async -> Timeline<MultiCounterTimelineEntry> {
        let now = Date()
        let entries = WidgetSnapshotLoader.multiTimelineEntries(preferredIDs: configuration.selectedIDs, now: now)
        let nextRefresh = WidgetSnapshotLoader.nextRefreshDate(after: now)
        return Timeline(entries: entries, policy: .after(nextRefresh))
    }
}
