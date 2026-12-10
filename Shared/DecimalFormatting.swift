import Foundation

public enum DecimalFormatting {
    public static func formatTotal(
        _ value: Decimal,
        precision: DecimalPrecision,
        unitLabel: String = "",
        unitPosition: UnitPosition = .suffix,
        locale: Locale = .current
    ) -> String {
        let rounded = roundedForDisplay(value, precision: precision)
        let isNegative = rounded < 0
        let absVal = isNegative ? -rounded : rounded
        let numberString = formatNumber(absVal, precision: precision, locale: locale)
        let sign = isNegative ? "−" : ""
        return attachUnit(sign: sign, number: numberString, unitLabel: unitLabel, position: unitPosition)
    }

    public static func formatSigned(
        _ value: Decimal,
        precision: DecimalPrecision,
        unitLabel: String = "",
        unitPosition: UnitPosition = .suffix,
        locale: Locale = .current
    ) -> String {
        let rounded = roundedForDisplay(value, precision: precision)
        let sign: String
        let absVal: Decimal
        if rounded < 0 {
            sign = "−"
            absVal = -rounded
        } else if rounded > 0 {
            sign = "+"
            absVal = rounded
        } else {
            sign = ""
            absVal = 0
        }
        let numberString = formatNumber(absVal, precision: precision, locale: locale)
        return attachUnit(sign: sign, number: numberString, unitLabel: unitLabel, position: unitPosition)
    }

    private static func roundedForDisplay(_ value: Decimal, precision: DecimalPrecision) -> Decimal {
        guard !value.isNaN else { return 0 }
        let scale: Int
        switch precision {
        case .zero: scale = 0
        case .one: scale = 1
        case .two: scale = 2
        case .auto: scale = 12
        }
        var input = value
        var output = Decimal()
        NSDecimalRound(&output, &input, scale, .bankers)
        return output == 0 ? 0 : output
    }

    public static func formatPreset(
        _ value: Decimal,
        precision: DecimalPrecision,
        locale: Locale = .current
    ) -> String {
        formatSigned(value, precision: precision, unitLabel: "", unitPosition: .suffix, locale: locale)
    }

    private static func formatNumber(
        _ absValue: Decimal,
        precision: DecimalPrecision,
        locale: Locale
    ) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.locale = locale
        formatter.usesGroupingSeparator = true

        switch precision {
        case .zero:
            formatter.minimumFractionDigits = 0
            formatter.maximumFractionDigits = 0
        case .one:
            formatter.minimumFractionDigits = 1
            formatter.maximumFractionDigits = 1
        case .two:
            formatter.minimumFractionDigits = 2
            formatter.maximumFractionDigits = 2
        case .auto:
            formatter.minimumFractionDigits = 0
            formatter.maximumFractionDigits = 12
        }

        return formatter.string(from: NSDecimalNumber(decimal: absValue)) ?? DecimalCodec.encode(absValue)
    }

    private static func attachUnit(
        sign: String,
        number: String,
        unitLabel: String,
        position: UnitPosition
    ) -> String {
        let unit = unitLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !unit.isEmpty else {
            return "\(sign)\(number)"
        }
        switch position {
        case .prefix:
            return "\(sign)\(unit)\(number)"
        case .suffix:
            return "\(sign)\(number) \(unit)"
        }
    }
}
