import AppIntents
import Foundation
import SwiftData

public struct CounterAppEntity: AppEntity, Identifiable, Sendable {
    public static var typeDisplayRepresentation: TypeDisplayRepresentation = "Counter"
    public static var defaultQuery = CounterAppEntityQuery()

    public let id: UUID
    public let name: String

    public init(id: UUID, name: String) {
        self.id = id
        self.name = name
    }

    public var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

public struct CounterAppEntityQuery: EntityQuery {
    public init() {}

    public func entities(for identifiers: [UUID]) async throws -> [CounterAppEntity] {
        let context = ModelContext(RunningTotalStore.sharedContainer)
        let counters = RunningTotalStore.activeCounters(in: context)
        let idSet = Set(identifiers)
        return counters
            .filter { idSet.contains($0.id) }
            .map { CounterAppEntity(id: $0.id, name: $0.name) }
    }

    public func suggestedEntities() async throws -> [CounterAppEntity] {
        let context = ModelContext(RunningTotalStore.sharedContainer)
        let counters = RunningTotalStore.activeCounters(in: context)
        return counters.map { CounterAppEntity(id: $0.id, name: $0.name) }
    }

    public func defaultResult() async -> CounterAppEntity? {
        let context = ModelContext(RunningTotalStore.sharedContainer)
        let counters = RunningTotalStore.activeCounters(in: context)
        if let lastID = AppPreferences.lastActiveCounterID,
           let match = counters.first(where: { $0.id == lastID }) {
            return CounterAppEntity(id: match.id, name: match.name)
        }
        return counters.first.map { CounterAppEntity(id: $0.id, name: $0.name) }
    }
}

public enum TotalTimeframeAppEnum: String, AppEnum {
    case currentPeriod
    case today
    case allTime

    public static var typeDisplayRepresentation: TypeDisplayRepresentation = "Timeframe"
    public static var caseDisplayRepresentations: [TotalTimeframeAppEnum: DisplayRepresentation] = [
        .currentPeriod: "Current Period",
        .today: "Today",
        .allTime: "All Time"
    ]

    public var domainValue: TotalTimeframe {
        switch self {
        case .currentPeriod: return .currentPeriod
        case .today: return .today
        case .allTime: return .allTime
        }
    }
}

public struct LedgerEntryAppEntity: AppEntity, Identifiable, Sendable {
    public static var typeDisplayRepresentation: TypeDisplayRepresentation = "Ledger Entry"
    public static var defaultQuery = LedgerEntryAppEntityQuery()

    public let id: UUID

    @Property(title: "Amount")
    public var amount: Double

    @Property(title: "Date")
    public var date: Date

    @Property(title: "Note")
    public var note: String

    @Property(title: "Kind")
    public var kind: String

    public init(id: UUID, amount: Double, date: Date, note: String, kind: String = LedgerEntryKind.delta.rawValue) {
        self.id = id
        self.amount = amount
        self.date = date
        self.note = note
        self.kind = kind
    }

    public var displayRepresentation: DisplayRepresentation {
        let subtitle = note.isEmpty ? date.formatted(date: .abbreviated, time: .shortened) : note
        let title = kind == LedgerEntryKind.set.rawValue ? "= \(amount)" : "\(amount)"
        return DisplayRepresentation(title: "\(title)", subtitle: "\(subtitle)")
    }
}

public struct LedgerEntryAppEntityQuery: EntityQuery {
    public init() {}

    public func entities(for identifiers: [UUID]) async throws -> [LedgerEntryAppEntity] {
        let context = ModelContext(RunningTotalStore.sharedContainer)
        let descriptor = FetchDescriptor<LedgerEntry>(predicate: #Predicate { !$0.isSoftDeleted })
        let all = (try? context.fetch(descriptor)) ?? []
        let idSet = Set(identifiers)
        return all
            .filter { idSet.contains($0.id) }
            .map {
                LedgerEntryAppEntity(
                    id: $0.id,
                    amount: NSDecimalNumber(decimal: $0.amount).doubleValue,
                    date: $0.timestamp,
                    note: $0.note,
                    kind: $0.kindRaw
                )
            }
    }

    public func suggestedEntities() async throws -> [LedgerEntryAppEntity] {
        []
    }
}
