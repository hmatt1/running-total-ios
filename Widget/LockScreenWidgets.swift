import SwiftUI
import WidgetKit

struct LockScreenCounterWidget: Widget {
    let kind: String = "LockScreenCounterWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: kind,
            intent: SelectSingleCounterIntent.self,
            provider: SingleCounterProvider()
        ) { entry in
            LockScreenCounterWidgetView(counter: entry.counter)
                .containerBackground(.clear, for: .widget)
                .widgetURL(DeepLink.counterURL(entry.counter.id))
        }
        .configurationDisplayName("Counter (Lock Screen)")
        .description("Shows a counter's total and optional target progress on your Lock Screen.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct LockScreenCounterWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let counter: CounterWidgetSnapshot

    var body: some View {
        switch family {
        case .accessoryInline:
            if let target = counter.formattedTarget {
                Text("\(counter.name): \(counter.formattedTotal) / \(target)")
            } else {
                Text("\(counter.name): \(counter.formattedTotal)")
            }

        case .accessoryCircular:
            if let progress = counter.targetProgress {
                Gauge(value: min(max(progress, 0), 1)) {
                    Text(counter.name)
                } currentValueLabel: {
                    Text(counter.formattedTotal)
                        .font(.system(.caption, design: .monospaced).weight(.semibold))
                        .minimumScaleFactor(0.45)
                        .lineLimit(1)
                }
                .gaugeStyle(.accessoryCircular)
            } else {
                VStack(spacing: 1) {
                    Text(counter.formattedTotal)
                        .font(.system(.headline, design: .monospaced).weight(.semibold))
                        .minimumScaleFactor(0.45)
                        .lineLimit(1)
                    Text(counter.name)
                        .font(.caption2)
                        .lineLimit(1)
                }
            }

        default:
            VStack(alignment: .leading, spacing: 3) {
                Text(counter.name)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(counter.formattedTotal)
                        .font(.system(.title3, design: .monospaced).weight(.bold))
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                    if let target = counter.formattedTarget {
                        Text("/ \(target)")
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                }
                if let progress = counter.targetProgress {
                    ProgressView(value: min(max(progress, 0), 1))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
