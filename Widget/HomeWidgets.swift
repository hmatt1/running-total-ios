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
            SingleCounterWidgetView(counter: entry.counter)
                .containerBackground(for: .widget) {
                    WidgetBackgroundWash(accent: entry.counter.accentColor)
                }
                .widgetURL(DeepLink.counterURL(entry.counter.id))
        }
        .configurationDisplayName("Counter")
        .description("Shows a counter's total, optional target, and one-tap logging buttons.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge, .systemExtraLargePortrait])
    }
}

struct SingleCounterWidgetView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.widgetFamily) private var family
    let counter: CounterWidgetSnapshot

    var body: some View {
        switch family {
        case .systemSmall:
            smallBody
        case .systemMedium:
            mediumBody
        default:
            largeBody
        }
    }

    private var accent: Color {
        counter.accentColor.tint(for: colorScheme)
    }

    private var primaryAmount: Decimal {
        counter.quickPresets.first(where: { $0 > 0 }) ?? Decimal(1)
    }

    private var positiveAmounts: [Decimal] {
        let positives = counter.quickPresets.filter { $0 > 0 }
        return positives.isEmpty ? [Decimal(1)] : Array(positives.prefix(3))
    }

    private var explicitNegatives: [Decimal] {
        counter.quickPresets.filter { $0 < 0 }
    }

    private var compactTapAmounts: [Decimal] {
        guard counter.allowSubtraction else {
            return positiveAmounts
        }
        if !explicitNegatives.isEmpty {
            return Array((explicitNegatives + positiveAmounts).prefix(3))
        }
        if positiveAmounts.count == 1 {
            return [-positiveAmounts[0], positiveAmounts[0]]
        }
        return [-positiveAmounts[0]] + Array(positiveAmounts.prefix(2))
    }

    private var smallBody: some View {
        VStack(alignment: .leading, spacing: 4) {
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

            if let target = counter.formattedTarget {
                VStack(alignment: .leading, spacing: 4) {
                    Text("of \(target)")
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)

                    if let progress = counter.targetProgress {
                        WidgetProgressBar(progress: progress, accent: accent, height: 3)
                    }
                }
            }

            Spacer(minLength: 4)

            if counter.allowSubtraction {
                HStack(spacing: 6) {
                    tapButton(amount: -primaryAmount, verticalPadding: 7, cornerRadius: 10, font: .subheadline)
                    tapButton(amount: primaryAmount, verticalPadding: 7, cornerRadius: 10, font: .subheadline)
                }
            } else {
                tapButton(amount: primaryAmount, verticalPadding: 7, cornerRadius: 10, font: .subheadline)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var mediumBody: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(counter.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let period = counter.periodLabel {
                    Text(period)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(counter.formattedTotal)
                        .font(.system(.title, design: .monospaced).weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.45)

                    if let target = counter.formattedTarget {
                        Text("of \(target)")
                            .font(.system(.subheadline, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.65)
                    }
                }

                if let progress = counter.targetProgress {
                    WidgetProgressBar(progress: progress, accent: accent, height: 4)
                }
            }

            Spacer(minLength: 2)

            HStack(spacing: 8) {
                ForEach(Array(compactTapAmounts.enumerated()), id: \.offset) { _, amount in
                    tapButton(amount: amount, verticalPadding: 8, cornerRadius: 10, font: .subheadline)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var largeBody: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(counter.name)
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 6)
                if let period = counter.periodLabel {
                    Text(period)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 8)

            VStack(alignment: .leading, spacing: 10) {
                Text(counter.formattedTotal)
                    .font(.system(size: 52, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.38)

                if let target = counter.formattedTarget {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("of \(target)")
                            .font(.system(.title3, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Spacer(minLength: 4)
                        if let progress = counter.targetProgress {
                            Text("\(Int((progress * 100).rounded()))%")
                                .font(.subheadline.monospacedDigit().weight(.semibold))
                                .foregroundStyle(accent)
                        }
                    }

                    if let progress = counter.targetProgress {
                        WidgetProgressBar(progress: progress, accent: accent, height: 6)
                    }
                }
            }

            Spacer(minLength: 8)

            if counter.allowSubtraction && explicitNegatives.isEmpty && positiveAmounts.count >= 2 {
                VStack(spacing: 8) {
                    HStack(spacing: 10) {
                        ForEach(Array(positiveAmounts.enumerated()), id: \.offset) { _, amount in
                            tapButton(amount: amount, verticalPadding: 14, cornerRadius: 16, font: .title3)
                        }
                    }
                    HStack(spacing: 10) {
                        ForEach(Array(positiveAmounts.enumerated()), id: \.offset) { _, amount in
                            tapButton(amount: -amount, verticalPadding: 10, cornerRadius: 12, font: .subheadline)
                        }
                    }
                }
            } else {
                HStack(spacing: 10) {
                    ForEach(Array(compactTapAmounts.enumerated()), id: \.offset) { _, amount in
                        tapButton(amount: amount, verticalPadding: 14, cornerRadius: 16, font: .title3)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func tapButton(amount: Decimal, verticalPadding: CGFloat, cornerRadius: CGFloat, font: Font.TextStyle) -> some View {
        let isNeg = amount < 0
        return Button(intent: LogPresetWidgetIntent(counterID: counter.id, amount: amount)) {
            Text(DecimalFormatting.formatPreset(amount, precision: counter.precision))
                .font(.system(font, design: .monospaced).weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.55)
                .frame(maxWidth: .infinity)
                .padding(.vertical, verticalPadding)
                .background(
                    isNeg ? Color(.tertiarySystemFill) : accent,
                    in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                )
                .foregroundStyle(isNeg ? Color.primary : counter.accentColor.buttonForeground(for: colorScheme))
        }
        .buttonStyle(.plain)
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
        .configurationDisplayName("Counters Grid")
        .description("Displays up to four counters at a glance with optional targets.")
        .supportedFamilies([.systemMedium, .systemLarge, .systemExtraLarge, .systemExtraLargePortrait])
    }
}

struct MultiCounterGridWidgetView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.widgetFamily) private var family
    let counters: [CounterWidgetSnapshot]

    private var isLargeOrBigger: Bool {
        family == .systemLarge || family == .systemExtraLarge || family == .systemExtraLargePortrait
    }

    private var columns: [GridItem] {
        let count = family == .systemExtraLarge ? 4 : 2
        return Array(repeating: GridItem(.flexible(), spacing: 8), count: count)
    }

    var body: some View {
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(counters.prefix(4)) { counter in
                let accent = counter.accentColor.tint(for: colorScheme)
                let primaryAmount = counter.quickPresets.first(where: { $0 > 0 }) ?? counter.quickPresets.first ?? Decimal(1)

                if isLargeOrBigger {
                    VStack(alignment: .leading, spacing: 6) {
                        Link(destination: DeepLink.counterURL(counter.id)) {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 5) {
                                    Circle()
                                        .fill(accent)
                                        .frame(width: 7, height: 7)
                                    Text(counter.name)
                                        .font(.footnote.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }

                                Spacer(minLength: 2)

                                Text(counter.formattedTotal)
                                    .font(.system(.title2, design: .monospaced).weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.5)

                                if let target = counter.formattedTarget {
                                    Text("of \(target)")
                                        .font(.system(.caption2, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.75)
                                }

                                if let progress = counter.targetProgress {
                                    WidgetProgressBar(progress: progress, accent: accent, height: 3)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }

                        Spacer(minLength: 2)

                        if counter.allowSubtraction {
                            HStack(spacing: 6) {
                                Button(intent: LogPresetWidgetIntent(counterID: counter.id, amount: -primaryAmount)) {
                                    Text(DecimalFormatting.formatPreset(-primaryAmount, precision: counter.precision))
                                        .font(.system(.subheadline, design: .monospaced).weight(.semibold))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.6)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 7)
                                        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                        .foregroundStyle(.primary)
                                }
                                .buttonStyle(.plain)

                                Button(intent: LogPresetWidgetIntent(counterID: counter.id, amount: primaryAmount)) {
                                    Text(DecimalFormatting.formatPreset(primaryAmount, precision: counter.precision))
                                        .font(.system(.subheadline, design: .monospaced).weight(.semibold))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.6)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 7)
                                        .background(accent, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                        .foregroundStyle(counter.accentColor.buttonForeground(for: colorScheme))
                                }
                                .buttonStyle(.plain)
                            }
                        } else {
                            Button(intent: LogPresetWidgetIntent(counterID: counter.id, amount: primaryAmount)) {
                                Text(DecimalFormatting.formatPreset(primaryAmount, precision: counter.precision))
                                    .font(.system(.subheadline, design: .monospaced).weight(.semibold))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.6)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 7)
                                    .background(accent, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .foregroundStyle(counter.accentColor.buttonForeground(for: colorScheme))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .padding(10)
                    .background(
                        counter.accentColor.backgroundWash(for: colorScheme),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                    )
                } else {
                    Link(destination: DeepLink.counterURL(counter.id)) {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(accent)
                                    .frame(width: 7, height: 7)
                                Text(counter.name)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }

                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                Text(counter.formattedTotal)
                                    .font(.system(.headline, design: .monospaced).weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.55)

                                if let target = counter.formattedTarget {
                                    Text("/ \(target)")
                                        .font(.system(.caption2, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.65)
                                }
                            }

                            if let progress = counter.targetProgress {
                                WidgetProgressBar(progress: progress, accent: accent, height: 3)
                            }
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
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct WidgetProgressBar: View {
    let progress: Double
    let accent: Color
    let height: CGFloat

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(accent.opacity(0.18))
                Capsule()
                    .fill(accent)
                    .frame(width: geo.size.width * min(max(progress, 0), 1))
            }
        }
        .frame(height: height)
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
