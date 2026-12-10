import SwiftUI

struct NumericKeypadView: View {
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    let allowsDecimal: Bool
    let isNegative: Bool
    let isSubmitEnabled: Bool
    let accentColor: Color
    let submitForeground: Color
    let onDigit: (Int) -> Void
    let onDecimal: () -> Void
    let onToggleSign: () -> Void
    let onBackspace: () -> Void
    let onClearAll: () -> Void
    let onSubmit: () -> Void

    private var isCompactHeight: Bool {
        verticalSizeClass == .compact
    }

    private var spacing: CGFloat {
        isCompactHeight ? 6 : 10
    }

    private var keyHeight: CGFloat {
        isCompactHeight ? 44 : 58
    }

    private var sideColumnWidth: CGFloat {
        isCompactHeight ? 64 : 78
    }

    var body: some View {
        VStack(spacing: spacing) {
            HStack(spacing: spacing) {
                digitKey(1)
                digitKey(2)
                digitKey(3)
                signToggleKey
            }
            HStack(spacing: spacing) {
                digitKey(4)
                digitKey(5)
                digitKey(6)
                backspaceKey
            }
            HStack(spacing: spacing) {
                VStack(spacing: spacing) {
                    HStack(spacing: spacing) {
                        digitKey(7)
                        digitKey(8)
                        digitKey(9)
                    }
                    HStack(spacing: spacing) {
                        decimalKey
                        digitKey(0)
                        clearSpacerOrZeroZero
                    }
                }
                .frame(maxWidth: .infinity)

                submitKey
                    .frame(width: sideColumnWidth)
            }
        }
        .padding(.horizontal, isCompactHeight ? 10 : 14)
        .padding(.bottom, isCompactHeight ? 6 : 10)
    }

    private func digitKey(_ digit: Int) -> some View {
        Button {
            Haptics.keypadTap()
            onDigit(digit)
        } label: {
            Text("\(digit)")
                .font(.system(.title2, design: .monospaced).weight(.medium))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity, minHeight: keyHeight, maxHeight: keyHeight + 6)
                .background(keyFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(KeypadPressStyle())
        .foregroundStyle(.primary)
        .accessibilityLabel("\(digit)")
        .accessibilityIdentifier("keypad-digit-\(digit)")
    }

    private var decimalKey: some View {
        Button {
            guard allowsDecimal else { return }
            Haptics.keypadTap()
            onDecimal()
        } label: {
            Text(Locale.current.decimalSeparator ?? ".")
                .font(.system(.title2, design: .monospaced).weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity, minHeight: keyHeight, maxHeight: keyHeight + 6)
                .background(keyFill.opacity(allowsDecimal ? 1.0 : 0.35), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(KeypadPressStyle())
        .foregroundStyle(allowsDecimal ? Color.primary : Color.secondary.opacity(0.35))
        .disabled(!allowsDecimal)
        .accessibilityLabel("Decimal point")
        .accessibilityHint(allowsDecimal ? "Inserts a decimal point" : "Disabled for whole-number counters")
        .accessibilityIdentifier("keypad-decimal")
    }

    private var clearSpacerOrZeroZero: some View {
        Button {
            Haptics.keypadTap()
            onClearAll()
        } label: {
            Text("C")
                .font(.system(.title3, design: .rounded).weight(.medium))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity, minHeight: keyHeight, maxHeight: keyHeight + 6)
                .background(secondaryKeyFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(KeypadPressStyle())
        .foregroundStyle(.secondary)
        .accessibilityLabel("Clear input")
        .accessibilityIdentifier("keypad-clear")
    }

    private var signToggleKey: some View {
        Button {
            Haptics.keypadTap()
            onToggleSign()
        } label: {
            Text("+/−")
                .font(.system(.title3, design: .monospaced).weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(width: sideColumnWidth, height: keyHeight + 2)
                .background(
                    isNegative ? accentColor.opacity(0.22) : secondaryKeyFill,
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                )
        }
        .buttonStyle(KeypadPressStyle())
        .foregroundStyle(isNegative ? accentColor : .primary)
        .accessibilityLabel("Toggle plus or minus")
        .accessibilityValue(isNegative ? "Minus" : "Plus")
        .accessibilityIdentifier("keypad-sign-toggle")
    }

    private var backspaceKey: some View {
        Button {
            Haptics.keypadTap()
            onBackspace()
        } label: {
            Image(systemName: "delete.left")
                .font(.title3.weight(.medium))
                .frame(width: sideColumnWidth, height: keyHeight + 2)
                .background(secondaryKeyFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(KeypadPressStyle())
        .foregroundStyle(.primary)
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.45).onEnded { _ in
                Haptics.keypadTap()
                onClearAll()
            }
        )
        .accessibilityLabel("Backspace")
        .accessibilityHint("Deletes last digit. Hold to clear.")
        .accessibilityIdentifier("keypad-backspace")
    }

    private var submitKey: some View {
        Button {
            onSubmit()
        } label: {
            Image(systemName: "return")
                .font(.title2.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: (keyHeight * 2) + spacing, maxHeight: (keyHeight * 2) + spacing + 12)
                .background(
                    accentColor.opacity(isSubmitEnabled ? 1.0 : 0.42),
                    in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                )
        }
        .buttonStyle(KeypadPressStyle())
        .foregroundStyle(submitForeground)
        .accessibilityLabel("Submit entry")
        .accessibilityIdentifier("keypad-submit")
    }

    private var keyFill: Color {
        Color(.secondarySystemGroupedBackground)
    }

    private var secondaryKeyFill: Color {
        Color(.tertiarySystemFill)
    }
}

private struct KeypadPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
            .opacity(configuration.isPressed ? 0.85 : 1.0)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}
