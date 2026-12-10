import Foundation

public enum InputSign: Equatable, Sendable {
    case positive
    case negative

    public var symbol: String {
        self == .positive ? "+" : "−"
    }

    public mutating func toggle() {
        self = (self == .positive) ? .negative : .positive
    }
}

/// Pure state machine for the custom numeric keypad.
/// Enforces up to 12 digits (including decimals), leading-zero stripping, and optional decimal input.
public struct KeypadEngine: Equatable, Sendable {
    public static let maxDigitCount = 12

    public private(set) var sign: InputSign = .positive
    public private(set) var rawText: String = ""
    public var allowsDecimal: Bool

    public init(allowsDecimal: Bool = true) {
        self.allowsDecimal = allowsDecimal
    }

    public var isEmpty: Bool {
        rawText.isEmpty
    }

    public var digitCount: Int {
        rawText.filter { $0.isNumber }.count
    }

    public mutating func appendDigit(_ digit: Int) {
        guard (0...9).contains(digit) else { return }
        guard digitCount < Self.maxDigitCount else { return }

        let char = String(digit)
        if rawText == "0" {
            // Strip leading zero unless followed by a decimal point
            rawText = char
            return
        }
        rawText.append(char)
    }

    public mutating func appendDecimalPoint() {
        guard allowsDecimal else { return }
        guard !rawText.contains(".") else { return }
        guard digitCount < Self.maxDigitCount else { return }

        if rawText.isEmpty {
            rawText = "0."
        } else {
            rawText.append(".")
        }
    }

    public mutating func toggleSign() {
        sign.toggle()
    }

    public mutating func backspace() {
        guard !rawText.isEmpty else {
            sign = .positive
            return
        }
        rawText.removeLast()
        if rawText.isEmpty {
            sign = .positive
        }
    }

    public mutating func clear() {
        rawText = ""
        sign = .positive
    }

    public mutating func configure(allowsDecimal: Bool) {
        self.allowsDecimal = allowsDecimal
        if !allowsDecimal, let dotIndex = rawText.firstIndex(of: ".") {
            rawText = String(rawText[..<dotIndex])
        }
    }

    public var parsedUnsignedDecimal: Decimal? {
        guard !rawText.isEmpty else { return nil }
        let normalized = rawText.hasSuffix(".") ? String(rawText.dropLast()) : rawText
        guard !normalized.isEmpty else { return nil }
        return Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX"))
    }

    public var parsedSignedDecimal: Decimal? {
        guard let unsigned = parsedUnsignedDecimal else { return nil }
        return sign == .negative ? -unsigned : unsigned
    }

    public var isSubmittable: Bool {
        guard let value = parsedSignedDecimal else { return false }
        return value != 0
    }

    public var displayInputString: String {
        displayInputString(locale: .current)
    }

    public func displayInputString(locale: Locale) -> String {
        guard !rawText.isEmpty else { return "" }
        let sep = locale.decimalSeparator ?? "."
        let localized = sep == "." ? rawText : rawText.replacingOccurrences(of: ".", with: sep)
        return "\(sign.symbol)\(localized)"
    }

    public func previewTotal(from currentTotal: Decimal) -> Decimal? {
        guard let delta = parsedSignedDecimal, delta != 0 else { return nil }
        return currentTotal + delta
    }
}
