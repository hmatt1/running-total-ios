import AppIntents
import Foundation
import SwiftData

public struct GetHistoryIntent: AppIntent {
    public static var title: LocalizedStringResource = "Get History"
    public static var description = IntentDescription(
        "Returns logged entries for a counter within a date range."
    )
    public static var openAppWhenRun: Bool = false

    @Parameter(title: "Counter")
    public var counter: CounterAppEntity

    @Parameter(title: "Start Date")
    public var startDate: Date?

    @Parameter(title: "End Date")
    public var endDate: Date?

    public static var parameterSummary: some ParameterSummary {
        Summary("Get history of \(\.$counter)") {
            \.$startDate
            \.$endDate
        }
    }

    public init() {}

    public init(counter: CounterAppEntity, startDate: Date? = nil, endDate: Date? = nil) {
        self.counter = counter
        self.startDate = startDate
        self.endDate = endDate
    }

    public func perform() async throws -> some IntentResult & ReturnsValue<[LedgerEntryAppEntity]> {
        let context = ModelContext(RunningTotalStore.sharedContainer)
        guard let model = RunningTotalStore.counter(with: counter.id, in: context) else {
            throw RunningTotalStoreError.counterNotFound
        }

        let resolvedEnd = endDate ?? Date()
        let resolvedStart = startDate ?? (Calendar.current.date(byAdding: .day, value: -7, to: resolvedEnd) ?? resolvedEnd.addingTimeInterval(-7 * 86400))

        let matched = LedgerCalculator.entriesInDateRange(
            entries: RunningTotalStore.fetchActiveEntries(for: model.id, in: context).map(EntryValue.init),
            startDate: resolvedStart,
            endDate: resolvedEnd
        ).map {
            LedgerEntryAppEntity(
                id: $0.id,
                amount: NSDecimalNumber(decimal: $0.amount).doubleValue,
                date: $0.timestamp,
                note: $0.note,
                kind: $0.kind.rawValue
            )
        }

        return .result(value: matched)
    }
}
