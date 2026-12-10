import SwiftUI

struct NumericKeypadView: View {
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    let allowsDecimal: Bool
    let allowSubtraction: Bool
    let hasInput: Bool
    let isSubmitEnabled: Bool
    let accentColor: Color
    let submitForeground: Color
    let onDigit: (Int) -> Void
    let onDecimal: () -> Void
    let onBackspace: () -> Void
    let onClearAll: () -> Void
    let onAdd: () -> Void
    let onSubtract: () -> Void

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
        HStack(spacing: spacing) {
            Grid(horizontalSpacing: spacing, verticalSpacing: spacing) {
                GridRow {
                    digitKey(1)
                    digitKey(2)
                    digitKey(3)
                }
                GridRow {
                    digitKey(4)
                    digitKey(5)
                    digitKey(6)
                }
                GridRow {
                    digitKey(7)
                    digitKey(8)
                    digitKey(9)
                }
                GridRow {
                    if allowsDecimal {
                        decimalKey
                        digitKey(0)
                            .gridCellColumns(2)
                    } else {
                        digitKey(0)
                            .gridCellColumns(3)
                    }
                }
            }
            .frame(maxWidth: .infinity)

            VStack(spacing: spacing) {
                backspaceKey
                if allowSubtraction {
                    subtractKey
                }
                addKey
            }
            .frame(width: sideColumnWidth)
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
                .frame(maxWidth: .infinity, minHeight: keyHeight, maxHeight: keyHeight)
                .background(keyFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(KeypadPressStyle())
        .foregroundStyle(.primary)
        .accessibilityLabel("\(digit)")
        .accessibilityIdentifier("keypad-digit-\(digit)")
    }

    private var decimalKey: some View {
        Button {
            Haptics.keypadTap()
            onDecimal()
        } label: {
            Text(Locale.current.decimalSeparator ?? ".")
                .font(.system(.title2, design: .monospaced).weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity, minHeight: keyHeight, maxHeight: keyHeight)
                .background(keyFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(KeypadPressStyle())
        .foregroundStyle(.primary)
        .accessibilityLabel("Decimal point")
        .accessibilityIdentifier("keypad-decimal")
    }

    private var backspaceKey: some View {
        Button {
            Haptics.keypadTap()
            onBackspace()
        } label: {
            Image(systemName: "delete.left")
                .font(.title3.weight(.medium))
                .frame(width: sideColumnWidth, height: keyHeight)
                .background(secondaryKeyFill.opacity(hasInput ? 1.0 : 0.45), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(KeypadPressStyle())
        .foregroundStyle(hasInput ? Color.primary : Color.secondary.opacity(0.45))
        .disabled(!hasInput)
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.45).onEnded { _ in
                guard hasInput else { return }
                Haptics.keypadTap()
                onClearAll()
            }
        )
        .accessibilityLabel("Backspace")
        .accessibilityHint("Deletes last digit. Hold to clear.")
        .accessibilityIdentifier("keypad-backspace")
    }

    private var subtractKey: some View {
        Button {
            onSubtract()
        } label: {
            Image(systemName: "minus")
                .font(.title2.weight(.semibold))
                .frame(width: sideColumnWidth, height: keyHeight)
                .background(
                    secondaryKeyFill.opacity(isSubmitEnabled ? 1.0 : 0.45),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                )
        }
        .buttonStyle(KeypadPressStyle())
        .foregroundStyle(isSubmitEnabled ? Color.primary : Color.secondary.opacity(0.45))
        .disabled(!isSubmitEnabled)
        .accessibilityLabel("Subtract entry")
        .accessibilityIdentifier("keypad-subtract")
    }

    private var addKey: some View {
        let height: CGFloat = allowSubtraction
            ? (keyHeight * 2) + spacing
            : (keyHeight * 3) + (spacing * 2)
        return Button {
            onAdd()
        } label: {
            Image(systemName: "plus")
                .font(.title2.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
                .background(
                    accentColor.opacity(isSubmitEnabled ? 1.0 : 0.35),
                    in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                )
        }
        .buttonStyle(KeypadPressStyle())
        .foregroundStyle(submitForeground.opacity(isSubmitEnabled ? 1.0 : 0.75))
        .disabled(!isSubmitEnabled)
        .accessibilityLabel("Add entry")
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(!reduceMotion && configuration.isPressed ? 0.96 : 1.0)
            .opacity(configuration.isPressed ? 0.85 : 1.0)
            .animation(reduceMotion ? .none : .easeOut(duration: 0.1), value: configuration.isPressed)
    }
}
