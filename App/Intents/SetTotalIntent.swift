import AppIntents
import Foundation
import SwiftData

public struct SetTotalIntent: AppIntent {
    public static var title: LocalizedStringResource = "Set Total"
    public static var description = IntentDescription(
        "Sets a counter's running total to a specific value by logging a checkpoint entry, while preserving prior history."
    )
    public static var openAppWhenRun: Bool = false

    @Parameter(title: "Counter")
    public var counter: CounterAppEntity

    @Parameter(title: "Total")
    public var total: Double

    @Parameter(title: "Date")
    public var date: Date?

    @Parameter(title: "Note")
    public var note: String?

    public static var parameterSummary: some ParameterSummary {
        Summary("Set \(\.$counter) to \(\.$total)") {
            \.$date
            \.$note
        }
    }

    public init() {}

    public init(counter: CounterAppEntity, total: Double, date: Date? = nil, note: String? = nil) {
        self.counter = counter
        self.total = total
        self.date = date
        self.note = note
    }

    public func perform() async throws -> some IntentResult & ReturnsValue<Double> & ProvidesDialog {
        let context = ModelContext(RunningTotalStore.sharedContainer)
        guard let model = RunningTotalStore.counter(with: counter.id, in: context) else {
            throw RunningTotalStoreError.counterNotFound
        }
        guard !model.isArchived else {
            throw RunningTotalStoreError.counterArchived
        }

        guard let decimalTotal = DecimalCodec.fromDouble(total) else {
            throw RunningTotalStoreError.zeroAmount
        }
        _ = try RunningTotalStore.setTotal(
            for: model,
            to: decimalTotal,
            timestamp: date ?? Date(),
            note: note ?? "",
            in: context
        )

        let liveEntries = RunningTotalStore.fetchActiveEntries(for: model.id, in: context).map(EntryValue.init)
        let updatedTotal = LedgerCalculator.currentTotal(
            entries: liveEntries,
            cadence: model.resetCadence,
            weeklyStartDay: model.weeklyStartDay,
            monthlyStartDay: model.monthlyStartDay
        )
        let formatted = DecimalFormatting.formatTotal(
            updatedTotal,
            precision: model.decimalPrecision,
            unitLabel: model.unitLabel,
            unitPosition: model.unitPosition
        )
        let numericResult = NSDecimalNumber(decimal: updatedTotal).doubleValue
        return .result(
            value: numericResult,
            dialog: "\(model.name) is now \(formatted)."
        )
    }
}
