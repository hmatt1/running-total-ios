import AppIntents
import SwiftUI
import WidgetKit

struct LogPresetControlValue {
    let counterID: UUID
    let counterName: String
    let presetAmount: Decimal
    let presetLabel: String
}

struct LogPresetControlProvider: AppIntentControlValueProvider {
    func previewValue(configuration: ConfigureControlPresetIntent) -> LogPresetControlValue {
        LogPresetControlValue(
            counterID: UUID(),
            counterName: "Water",
            presetAmount: 8,
            presetLabel: "+8"
        )
    }

    func currentValue(configuration: ConfigureControlPresetIntent) async throws -> LogPresetControlValue {
        let snap = WidgetSnapshotLoader.loadSingle(preferredID: configuration.counter?.id)
        let amount = snap.quickPresets.first ?? 1
        let label = DecimalFormatting.formatPreset(amount, precision: snap.precision)
        return LogPresetControlValue(
            counterID: snap.id,
            counterName: snap.name,
            presetAmount: amount,
            presetLabel: label
        )
    }
}

struct LogPresetControlWidget: ControlWidget {
    static let kind = "LogPresetControlWidget"

    var body: some ControlWidgetConfiguration {
        AppIntentControlConfiguration(
            kind: Self.kind,
            provider: LogPresetControlProvider()
        ) { value in
            ControlWidgetButton(
                action: LogPresetWidgetIntent(counterID: value.counterID, amount: value.presetAmount)
            ) {
                Label(
                    "\(value.counterName) \(value.presetLabel)",
                    systemImage: value.presetAmount < 0 ? "minus.circle.fill" : "plus.circle.fill"
                )
            }
        }
        .displayName("Quick Add Preset")
        .description("Silently logs a counter's first quick preset from Control Center.")
    }
}

struct OpenCounterControlValue {
    let counterID: UUID
    let counterName: String
}

struct OpenCounterControlProvider: AppIntentControlValueProvider {
    func previewValue(configuration: ConfigureOpenCounterControlIntent) -> OpenCounterControlValue {
        OpenCounterControlValue(counterID: UUID(), counterName: "Total")
    }

    func currentValue(configuration: ConfigureOpenCounterControlIntent) async throws -> OpenCounterControlValue {
        let snap = WidgetSnapshotLoader.loadSingle(preferredID: configuration.counter?.id)
        return OpenCounterControlValue(counterID: snap.id, counterName: snap.name)
    }
}

struct OpenCounterControlWidget: ControlWidget {
    static let kind = "OpenCounterControlWidget"

    var body: some ControlWidgetConfiguration {
        AppIntentControlConfiguration(
            kind: Self.kind,
            provider: OpenCounterControlProvider()
        ) { value in
            ControlWidgetButton(
                action: OpenCounterControlIntent(counterID: value.counterID)
            ) {
                Label(value.counterName, systemImage: "number.square.fill")
            }
        }
        .displayName("Open Counter")
        .description("Launches directly into a chosen counter's numeric keypad.")
    }
}
