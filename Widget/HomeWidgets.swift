import AppIntents
import SwiftUI
import WidgetKit

struct SmallCounterWidget: Widget {
    let kind: String = "SmallCounterWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: kind,
            intent: SelectSingleCounterIntent.self,
            provider: SingleCounterProvider()
        ) { entry in
            SmallCounterWidgetView(counter: entry.counter)
                .containerBackground(for: .widget) {
                    WidgetBackgroundWash(accent: entry.counter.accentColor)
                }
                .widgetURL(DeepLink.counterURL(entry.counter.id))
        }
        .configurationDisplayName("Counter")
        .description("Shows one counter's total and a one-tap quick-add button.")
        .supportedFamilies([.systemSmall])
    }
}

struct SmallCounterWidgetView: View {
    @Environment(\.colorScheme) private var colorScheme
    let counter: CounterWidgetSnapshot

    var body: some View {
        let accent = counter.accentColor.tint(for: colorScheme)
        VStack(alignment: .leading, spacing: 6) {
            Text(counter.name)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)

            Spacer(minLength: 2)

            Text(counter.formattedTotal)
                .font(.system(.title, design: .monospaced).weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.45)

            Spacer(minLength: 2)

            if let firstPreset = counter.quickPresets.first {
                Button(intent: LogPresetWidgetIntent(counterID: counter.id, amount: firstPreset)) {
                    Text(DecimalFormatting.formatPreset(firstPreset, precision: counter.precision))
                        .font(.system(.subheadline, design: .monospaced).weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.55)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(accent, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .foregroundStyle(counter.accentColor.buttonForeground(for: colorScheme))
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

struct MediumSingleCounterWidget: Widget {
    let kind: String = "MediumSingleCounterWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: kind,
            intent: SelectSingleCounterIntent.self,
            provider: SingleCounterProvider()
        ) { entry in
            MediumSingleCounterWidgetView(counter: entry.counter)
                .containerBackground(for: .widget) {
                    WidgetBackgroundWash(accent: entry.counter.accentColor)
                }
                .widgetURL(DeepLink.counterURL(entry.counter.id))
        }
        .configurationDisplayName("Counter + Quick Presets")
        .description("Shows one counter's total, target progress, and up to three quick-preset buttons.")
        .supportedFamilies([.systemMedium])
    }
}

struct MediumSingleCounterWidgetView: View {
    @Environment(\.colorScheme) private var colorScheme
    let counter: CounterWidgetSnapshot

    var body: some View {
        let accent = counter.accentColor.tint(for: colorScheme)
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(counter.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                if let progress = counter.targetProgress {
                    Text("\(Int((progress * 100).rounded()))%")
                        .font(.caption.monospacedDigit().weight(.medium))
                        .foregroundStyle(accent)
                }
            }

            if let progress = counter.targetProgress {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(accent.opacity(0.18))
                        Capsule().fill(accent).frame(width: geo.size.width * progress)
                    }
                }
                .frame(height: 4)
            }

            Text(counter.formattedTotal)
                .font(.system(.largeTitle, design: .monospaced).weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.45)

            if !counter.quickPresets.isEmpty {
                HStack(spacing: 8) {
                    ForEach(Array(counter.quickPresets.prefix(3).enumerated()), id: \.offset) { _, preset in
                        Button(intent: LogPresetWidgetIntent(counterID: counter.id, amount: preset)) {
                            Text(DecimalFormatting.formatPreset(preset, precision: counter.precision))
                                .font(.system(.subheadline, design: .monospaced).weight(.semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.55)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                                .background(accent, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .foregroundStyle(counter.accentColor.buttonForeground(for: colorScheme))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

struct MultiCounterGridWidget: Widget {
    let kind: String = "MultiCounterGridWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: kind,
            intent: SelectMultiCountersIntent.self,
            provider: MultiCounterProvider()
        ) { entry in
            MultiCounterGridWidgetView(counters: entry.counters)
                .containerBackground(for: .widget) {
                    Color(.systemGroupedBackground)
                }
        }
        .configurationDisplayName("Multi-Counter Grid")
        .description("Displays up to four counters in a 2x2 grid. Tap any cell to open that counter.")
        .supportedFamilies([.systemMedium])
    }
}

struct MultiCounterGridWidgetView: View {
    @Environment(\.colorScheme) private var colorScheme
    let counters: [CounterWidgetSnapshot]

    private let columns = [
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8)
    ]

    var body: some View {
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(counters.prefix(4)) { counter in
                Link(destination: DeepLink.counterURL(counter.id)) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(counter.accentColor.tint(for: colorScheme))
                                .frame(width: 7, height: 7)
                            Text(counter.name)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Text(counter.formattedTotal)
                            .font(.system(.headline, design: .monospaced).weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.55)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(
                        counter.accentColor.backgroundWash(for: colorScheme),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct WidgetBackgroundWash: View {
    @Environment(\.colorScheme) private var colorScheme
    let accent: AccentColorToken

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground)
            accent.backgroundWash(for: colorScheme)
        }
    }
}
