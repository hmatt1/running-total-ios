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
    public var startDate: Date

    @Parameter(title: "End Date")
    public var endDate: Date

    public init() {}

    public init(counter: CounterAppEntity, startDate: Date, endDate: Date) {
        self.counter = counter
        self.startDate = startDate
        self.endDate = endDate
    }

    public func perform() async throws -> some IntentResult & ReturnsValue<[LedgerEntryAppEntity]> {
        let context = ModelContext(RunningTotalStore.sharedContainer)
        guard let model = RunningTotalStore.counter(with: counter.id, in: context) else {
            throw RunningTotalStoreError.counterNotFound
        }

        let lower = min(startDate, endDate)
        let upper = max(startDate, endDate)

        let matched = model.activeEntries
            .filter { $0.timestamp >= lower && $0.timestamp <= upper }
            .sorted { $0.timestamp > $1.timestamp }
            .map {
                LedgerEntryAppEntity(
                    id: $0.id,
                    amount: NSDecimalNumber(decimal: $0.amount).doubleValue,
                    date: $0.timestamp,
                    note: $0.note
                )
            }

        return .result(value: matched)
    }
}
