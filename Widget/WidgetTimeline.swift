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
    public static func makeSnapshot(from counter: Counter, asOf: Date = Date()) -> CounterWidgetSnapshot {
        let total = LedgerCalculator.currentTotal(for: counter, asOf: asOf)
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
        in context: ModelContext = ModelContext(RunningTotalStore.sharedContainer)
    ) -> CounterWidgetSnapshot {
        let active = RunningTotalStore.activeCounters(in: context)
        if let preferredID, let match = active.first(where: { $0.id == preferredID }) {
            return makeSnapshot(from: match, asOf: asOf)
        }
        if let first = active.first {
            return makeSnapshot(from: first, asOf: asOf)
        }
        return .placeholder
    }

    public static func loadMulti(
        preferredIDs: [UUID],
        asOf: Date = Date(),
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
        return chosen.prefix(4).map { makeSnapshot(from: $0, asOf: asOf) }
    }

    /// Computes next midnight so daily/weekly/monthly counters refresh automatically at reset boundaries.
    public static func nextRefreshDate(after date: Date = Date(), calendar: Calendar = .current) -> Date {
        let startOfDay = calendar.startOfDay(for: date)
        return calendar.date(byAdding: .day, value: 1, to: startOfDay) ?? date.addingTimeInterval(3600)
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
        let snap = WidgetSnapshotLoader.loadSingle(preferredID: configuration.counter?.id, asOf: now)
        let entry = SingleCounterTimelineEntry(date: now, counter: snap)
        let nextRefresh = WidgetSnapshotLoader.nextRefreshDate(after: now)
        return Timeline(entries: [entry], policy: .after(nextRefresh))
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
        let snaps = WidgetSnapshotLoader.loadMulti(preferredIDs: configuration.selectedIDs, asOf: now)
        let entry = MultiCounterTimelineEntry(date: now, counters: snaps)
        let nextRefresh = WidgetSnapshotLoader.nextRefreshDate(after: now)
        return Timeline(entries: [entry], policy: .after(nextRefresh))
    }
}
