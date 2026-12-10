import AppIntents
import Foundation
import SwiftData

public struct AddToTotalIntent: AppIntent {
    public static var title: LocalizedStringResource = "Add to Total"
    public static var description = IntentDescription(
        "Logs a signed number to a counter and returns the updated running total."
    )
    public static var openAppWhenRun: Bool = false

    @Parameter(title: "Counter")
    public var counter: CounterAppEntity

    @Parameter(title: "Amount")
    public var amount: Double

    @Parameter(title: "Date")
    public var date: Date?

    @Parameter(title: "Note")
    public var note: String?

    public init() {}

    public init(counter: CounterAppEntity, amount: Double, date: Date? = nil, note: String? = nil) {
        self.counter = counter
        self.amount = amount
        self.date = date
        self.note = note
    }

    public func perform() async throws -> some IntentResult & ReturnsValue<Double> & ProvidesDialog {
        let context = ModelContext(RunningTotalStore.sharedContainer)
        guard let model = RunningTotalStore.counter(with: counter.id, in: context) else {
            throw RunningTotalStoreError.counterNotFound
        }

        guard amount.isFinite, amount != 0 else {
            throw RunningTotalStoreError.zeroAmount
        }
        // Convert Double via string representation to avoid binary float artifacts like 0.30000000000000004
        guard let decimalAmount = DecimalCodec.decode(String(amount)) else {
            throw RunningTotalStoreError.zeroAmount
        }
        _ = try RunningTotalStore.logEntry(
            for: model,
            amount: decimalAmount,
            timestamp: date ?? Date(),
            note: note ?? "",
            in: context
        )

        let updatedTotal = LedgerCalculator.currentTotal(for: model)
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
