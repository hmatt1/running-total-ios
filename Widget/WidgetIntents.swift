import AppIntents
import Foundation
import SwiftData
import WidgetKit

public struct WidgetCounterEntity: AppEntity, Identifiable, Sendable {
    public static var typeDisplayRepresentation: TypeDisplayRepresentation = "Counter"
    public static var defaultQuery = WidgetCounterQuery()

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

public struct WidgetCounterQuery: EntityQuery {
    public init() {}

    public func entities(for identifiers: [UUID]) async throws -> [WidgetCounterEntity] {
        let context = ModelContext(RunningTotalStore.sharedContainer)
        let counters = RunningTotalStore.activeCounters(in: context)
        let idSet = Set(identifiers)
        return counters
            .filter { idSet.contains($0.id) }
            .map { WidgetCounterEntity(id: $0.id, name: $0.name) }
    }

    public func suggestedEntities() async throws -> [WidgetCounterEntity] {
        let context = ModelContext(RunningTotalStore.sharedContainer)
        return RunningTotalStore.activeCounters(in: context)
            .map { WidgetCounterEntity(id: $0.id, name: $0.name) }
    }

    public func defaultResult() async -> WidgetCounterEntity? {
        let context = ModelContext(RunningTotalStore.sharedContainer)
        return RunningTotalStore.activeCounters(in: context).first
            .map { WidgetCounterEntity(id: $0.id, name: $0.name) }
    }
}

public struct SelectSingleCounterIntent: WidgetConfigurationIntent {
    public static var title: LocalizedStringResource = "Select Counter"
    public static var description = IntentDescription("Choose which counter to display.")

    @Parameter(title: "Counter")
    public var counter: WidgetCounterEntity?

    public init() {}
}

public struct SelectMultiCountersIntent: WidgetConfigurationIntent {
    public static var title: LocalizedStringResource = "Select Counters"
    public static var description = IntentDescription("Choose up to four counters for the 2x2 grid.")

    @Parameter(title: "Counter 1")
    public var counter1: WidgetCounterEntity?

    @Parameter(title: "Counter 2")
    public var counter2: WidgetCounterEntity?

    @Parameter(title: "Counter 3")
    public var counter3: WidgetCounterEntity?

    @Parameter(title: "Counter 4")
    public var counter4: WidgetCounterEntity?

    public init() {}

    public var selectedIDs: [UUID] {
        [counter1, counter2, counter3, counter4].compactMap(\.?.id)
    }
}

/// Interactive widget & Control Center intent that logs a tap button amount silently in place.
public struct LogPresetWidgetIntent: AppIntent {
    public static var title: LocalizedStringResource = "Log Tap Amount"
    public static var description = IntentDescription("Logs a tap button amount to a counter silently.")
    public static var openAppWhenRun: Bool = false
    public static var isDiscoverable: Bool = false

    @Parameter(title: "Counter ID")
    public var counterID: String

    @Parameter(title: "Amount")
    public var amountString: String

    public init() {
        self.counterID = ""
        self.amountString = "0"
    }

    public init(counterID: UUID, amount: Decimal) {
        self.counterID = counterID.uuidString
        self.amountString = DecimalCodec.encode(amount)
    }

    public func perform() async throws -> some IntentResult {
        guard let uuid = UUID(uuidString: counterID),
              let amount = DecimalCodec.decode(amountString),
              amount != 0
        else {
            return .result()
        }

        let context = ModelContext(RunningTotalStore.sharedContainer)
        guard let counter = RunningTotalStore.counter(with: uuid, in: context),
              !counter.isArchived,
              amount > 0 || counter.allowSubtraction
        else {
            RunningTotalStore.reloadWidgets()
            return .result()
        }
        do {
            _ = try RunningTotalStore.logEntry(
                for: counter,
                amount: amount,
                timestamp: Date(),
                note: "",
                in: context
            )
            Haptics.widgetTrigger()
        } catch RunningTotalStoreError.negativeTotalBlocked {
            Haptics.negativeBlocked()
        } catch {
            // Ignore transient errors in widget extension
        }
        return .result()
    }
}

public struct ConfigureControlPresetIntent: ControlConfigurationIntent {
    public static var title: LocalizedStringResource = "Log Counter Amount"
    public static var description = IntentDescription("Choose a counter whose primary tap amount will be logged.")

    @Parameter(title: "Counter")
    public var counter: WidgetCounterEntity?

    public init() {}
}

public struct ConfigureOpenCounterControlIntent: ControlConfigurationIntent {
    public static var title: LocalizedStringResource = "Open Counter"
    public static var description = IntentDescription("Choose a counter to open directly.")

    @Parameter(title: "Counter")
    public var counter: WidgetCounterEntity?

    public init() {}
}

public struct OpenCounterControlIntent: AppIntent {
    public static var title: LocalizedStringResource = "Open Counter"
    public static var description = IntentDescription("Opens My Running Total directly to the chosen counter.")
    public static var openAppWhenRun: Bool = true
    public static var isDiscoverable: Bool = false

    @Parameter(title: "Counter ID")
    public var counterID: String

    public init() {
        self.counterID = ""
    }

    public init(counterID: UUID) {
        self.counterID = counterID.uuidString
    }

    public func perform() async throws -> some IntentResult {
        guard let uuid = UUID(uuidString: counterID) else {
            return .result()
        }
        let context = ModelContext(RunningTotalStore.sharedContainer)
        if let active = RunningTotalStore.activeCounter(with: uuid, in: context) {
            AppPreferences.pendingDeepLinkCounterID = active.id
            AppPreferences.lastActiveCounterID = active.id
        } else {
            RunningTotalStore.reloadWidgets()
        }
        return .result()
    }
}
