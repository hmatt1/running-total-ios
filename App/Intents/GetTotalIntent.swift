import AppIntents
import Foundation
import SwiftData

public struct GetTotalIntent: AppIntent {
    public static var title: LocalizedStringResource = "Get Total"
    public static var description = IntentDescription(
        "Returns the current running sum for a counter over the chosen timeframe."
    )
    public static var openAppWhenRun: Bool = false

    @Parameter(title: "Counter")
    public var counter: CounterAppEntity

    @Parameter(title: "Timeframe", default: .currentPeriod)
    public var timeframe: TotalTimeframeAppEnum

    public static var parameterSummary: some ParameterSummary {
        Summary("Get total of \(\.$counter)") {
            \.$timeframe
        }
    }

    public init() {}

    public init(counter: CounterAppEntity, timeframe: TotalTimeframeAppEnum = .currentPeriod) {
        self.counter = counter
        self.timeframe = timeframe
    }

    public func perform() async throws -> some IntentResult & ReturnsValue<Double> & ProvidesDialog {
        let context = ModelContext(RunningTotalStore.sharedContainer)
        guard let model = RunningTotalStore.counter(with: counter.id, in: context) else {
            throw RunningTotalStoreError.counterNotFound
        }

        let sum = LedgerCalculator.total(
            entries: RunningTotalStore.fetchActiveEntries(for: model.id, in: context).map(EntryValue.init),
            timeframe: timeframe.domainValue,
            cadence: model.resetCadence,
            weeklyStartDay: model.weeklyStartDay,
            monthlyStartDay: model.monthlyStartDay
        )
        let formatted = DecimalFormatting.formatTotal(
            sum,
            precision: model.decimalPrecision,
            unitLabel: model.unitLabel,
            unitPosition: model.unitPosition
        )
        let numericResult = NSDecimalNumber(decimal: sum).doubleValue
        return .result(
            value: numericResult,
            dialog: "Your \(model.name) total is \(formatted)."
        )
    }
}
