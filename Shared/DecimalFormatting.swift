import Foundation

public enum DecimalFormatting {
    public static func formatTotal(
        _ value: Decimal,
        precision: DecimalPrecision,
        unitLabel: String = "",
        unitPosition: UnitPosition = .suffix,
        locale: Locale = .current
    ) -> String {
        let isNegative = value < 0
        let absVal = isNegative ? -value : value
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
        let sign: String
        let absVal: Decimal
        if value < 0 {
            sign = "−"
            absVal = -value
        } else if value > 0 {
            sign = "+"
            absVal = value
        } else {
            sign = ""
            absVal = 0
        }
        let numberString = formatNumber(absVal, precision: precision, locale: locale)
        return attachUnit(sign: sign, number: numberString, unitLabel: unitLabel, position: unitPosition)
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
