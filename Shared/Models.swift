import Foundation
import SwiftData

public enum UnitPosition: String, CaseIterable, Codable, Identifiable, Sendable {
    case prefix
    case suffix

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .prefix: return "Prefix"
        case .suffix: return "Suffix"
        }
    }
}

public enum DecimalPrecision: String, CaseIterable, Codable, Identifiable, Sendable {
    case zero
    case one
    case two
    case auto

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .zero: return "0 (Whole)"
        case .one: return "1"
        case .two: return "2"
        case .auto: return "Auto"
        }
    }

    public var allowsDecimalInput: Bool {
        self != .zero
    }
}

public enum ResetCadence: String, CaseIterable, Codable, Identifiable, Sendable {
    case never
    case daily
    case weekly
    case monthly

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .never: return "Never"
        case .daily: return "Daily"
        case .weekly: return "Weekly"
        case .monthly: return "Monthly"
        }
    }
}

public enum TotalTimeframe: String, CaseIterable, Codable, Sendable {
    case currentPeriod
    case today
    case allTime
}

public enum LedgerEntryKind: String, CaseIterable, Codable, Sendable {
    case delta
    case set
}

/// Exact base-10 string <-> Decimal conversion so CloudKit sync never loses precision to Double.
public enum DecimalCodec {
    private static let posixLocale = Locale(identifier: "en_US_POSIX")

    public static func encode(_ value: Decimal) -> String {
        guard !value.isNaN else { return "0" }
        var mutable = value
        return NSDecimalString(&mutable, posixLocale)
    }

    public static func decode(_ string: String?) -> Decimal? {
        guard let raw = string?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        guard isValidPosixDecimalSyntax(raw) else {
            return nil
        }
        guard let val = Decimal(string: raw, locale: posixLocale), !val.isNaN else {
            return nil
        }
        return val
    }

    /// Rejects Foundation's permissive prefix parsing (e.g., "12abc" -> 12, "12.5.6" -> 12.5).
    private static func isValidPosixDecimalSyntax(_ s: String) -> Bool {
        var idx = s.startIndex
        if idx < s.endIndex && s[idx] == "-" {
            idx = s.index(after: idx)
        }
        guard idx < s.endIndex else { return false }
        var sawDigit = false
        var sawDot = false
        while idx < s.endIndex {
            let ch = s[idx]
            if ch >= "0" && ch <= "9" {
                sawDigit = true
            } else if ch == "." && !sawDot {
                sawDot = true
            } else {
                return false
            }
            idx = s.index(after: idx)
        }
        return sawDigit
    }

    /// Converts a finite Double (e.g. from AppIntents/Shortcuts) into exact base-10 Decimal
    /// via its shortest decimal string representation, supporting scientific notation like "1e-05".
    public static func fromDouble(_ value: Double) -> Decimal? {
        guard value.isFinite else { return nil }
        guard let dec = Decimal(string: String(value), locale: posixLocale), !dec.isNaN else {
            return nil
        }
        return dec
    }

    /// Formats a Decimal for editable text fields using the user's locale decimal separator
    /// (with no grouping separators) so editing and re-saving never corrupts decimals across locales.
    public static func encodeForUserInput(_ value: Decimal, locale: Locale = .current) -> String {
        let posix = encode(value)
        let decimalSep = locale.decimalSeparator ?? "."
        guard decimalSep != "." else { return posix }
        return posix.replacingOccurrences(of: ".", with: decimalSep)
    }

    /// Parses user-typed unsigned/signed decimal text respecting the given locale's decimal
    /// and grouping separators (e.g., "12,50" and "1.234,50" in de_DE, "1,234.50" in en_US).
    public static func parseUserInput(_ string: String?, locale: Locale = .current) -> Decimal? {
        guard let raw = string?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        let decimalSep = locale.decimalSeparator ?? "."
        let groupingSep = locale.groupingSeparator ?? (decimalSep == "," ? "." : ",")

        func hasValidGroupingParts(_ parts: [String]) -> Bool {
            guard parts.count >= 2,
                  !parts[0].isEmpty,
                  !parts[0].hasPrefix("0"),
                  parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) })
            else {
                return false
            }
            let isWestern = parts[0].count <= 3
                && parts.dropFirst().allSatisfy { $0.count == 3 }
            if isWestern {
                return true
            }
            // Indian grouping (e.g. en_IN "1,00,000"): first group 1-2 digits,
            // middle groups exactly 2 digits, last group exactly 3 digits.
            // Only accepted for IN-region locales so en_US "1,23,456" stays invalid.
            let isINRegion = locale.region?.identifier == "IN"
                || locale.identifier.split(whereSeparator: { $0 == "_" || $0 == "-" }).map(String.init).contains("IN")
            guard isINRegion, parts.count >= 3, parts[0].count <= 2 else {
                return false
            }
            let middleParts = parts.dropFirst().dropLast()
            return middleParts.allSatisfy { $0.count == 2 } && parts.last?.count == 3
        }

        let whitespaceGroupingChars: Set<Character> = [" ", "\u{00A0}", "\u{202F}", "\u{2009}"]

        var normalized = raw.replacingOccurrences(of: "−", with: "-")

        if normalized.hasPrefix("+") {
            normalized.removeFirst()
            guard !normalized.hasPrefix("-") && !normalized.hasPrefix("+") else {
                return nil
            }
        }

        let preStripUnsignedRaw = normalized.hasPrefix("-") ? String(normalized.dropFirst()) : normalized
        // A space/grouping char between the sign and the digits (e.g. "+ 8",
        // "− 5,25") is not grouping: trim edge whitespace-group chars so the
        // validation below does not see an empty leading/trailing group.
        var preStripUnsigned = preStripUnsignedRaw
        while let first = preStripUnsigned.first, whitespaceGroupingChars.contains(first) {
            preStripUnsigned.removeFirst()
        }
        while let last = preStripUnsigned.last, whitespaceGroupingChars.contains(last) {
            preStripUnsigned.removeLast()
        }
        let preStripIntegerPart: String
        if let decimalRange = preStripUnsigned.range(of: decimalSep) {
            preStripIntegerPart = String(preStripUnsigned[..<decimalRange.lowerBound])
        } else {
            preStripIntegerPart = preStripUnsigned
        }
        if preStripIntegerPart.contains(where: { whitespaceGroupingChars.contains($0) }) {
            let parts = preStripIntegerPart
                .split(omittingEmptySubsequences: false, whereSeparator: { whitespaceGroupingChars.contains($0) })
                .map(String.init)
            guard hasValidGroupingParts(parts) else {
                return nil
            }
        }

        normalized = normalized
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "\u{00A0}", with: "")

        let hasDecimalSep = normalized.contains(decimalSep)
        let hasGroupingSep = !groupingSep.isEmpty && groupingSep != decimalSep && normalized.contains(groupingSep)

        if hasGroupingSep {
            let unsignedPart = normalized.hasPrefix("-") ? String(normalized.dropFirst()) : normalized

            if hasDecimalSep {
                // Both separators present: validate decimalSep appears once, groupingSep only in integer part
                let decParts = unsignedPart.components(separatedBy: decimalSep)
                guard decParts.count == 2, !decParts[1].contains(groupingSep) else {
                    return nil
                }
                if decParts[0].contains(groupingSep) {
                    guard hasValidGroupingParts(decParts[0].components(separatedBy: groupingSep)) else {
                        return nil
                    }
                }
                normalized = normalized.replacingOccurrences(of: groupingSep, with: "")
            } else {
                // Only groupingSep present: only treat as grouping if it forms valid 3-digit groups
                // (e.g. "1.234" or "1.234.567"). Otherwise (e.g. pasted "12.50" in de_DE), treat "." as decimal!
                if hasValidGroupingParts(unsignedPart.components(separatedBy: groupingSep)) {
                    normalized = normalized.replacingOccurrences(of: groupingSep, with: "")
                } else if groupingSep == "." {
                    // Leave "." as decimal separator
                } else {
                    return nil
                }
            }
        }

        if decimalSep != "." && normalized.contains(decimalSep) {
            normalized = normalized.replacingOccurrences(of: decimalSep, with: ".")
        }
        return decode(normalized)
    }

    public static func parseSignedUserInput(_ string: String?, locale: Locale = .current) -> Decimal? {
        parseUserInput(string, locale: locale)
    }

    public static func encodeList(_ values: [Decimal]) -> String {
        let strings = values
            .filter { !$0.isNaN && $0 != 0 }
            .prefix(3)
            .map { encode($0) }
        guard let data = try? JSONEncoder().encode(strings),
              let json = String(data: data, encoding: .utf8)
        else {
            return "[]"
        }
        return json
    }

    public static func decodeList(_ json: String) -> [Decimal] {
        guard let data = json.data(using: .utf8),
              let strings = try? JSONDecoder().decode([String].self, from: data)
        else {
            return []
        }
        return strings
            .compactMap { decode($0) }
            .filter { !$0.isNaN && $0 != 0 }
            .prefix(3)
            .map { $0 }
    }
}

@Model
public final class Counter {
    public var id: UUID = UUID()
    public var name: String = "Total"
    public var unitLabel: String = ""
    public var unitPositionRaw: String = UnitPosition.suffix.rawValue
    public var decimalPrecisionRaw: String = DecimalPrecision.auto.rawValue
    public var showKeypad: Bool = false
    public var allowSubtraction: Bool = false
    public var allowNegativeTotals: Bool = true
    public var resetCadenceRaw: String = ResetCadence.never.rawValue
    /// 1 = Sunday ... 7 = Saturday (Calendar.Component.weekday)
    public var weeklyStartDay: Int = 1
    /// 1...31, clamped to the last valid day in shorter months.
    public var monthlyStartDay: Int = 1
    public var targetValueString: String? = nil
    public var accentColorRaw: String = AccentColorToken.slateBlue.rawValue
    public var quickPresetsJSON: String = "[]"
    public var sortOrder: Int = 0
    public var isArchived: Bool = false
    public var createdAt: Date = Date()

    @Relationship(deleteRule: .cascade, inverse: \LedgerEntry.counter)
    public var entries: [LedgerEntry]? = []

    public init(
        id: UUID = UUID(),
        name: String = "Total",
        unitLabel: String = "",
        unitPosition: UnitPosition = .suffix,
        decimalPrecision: DecimalPrecision = .auto,
        showKeypad: Bool = false,
        allowSubtraction: Bool = false,
        allowNegativeTotals: Bool = true,
        resetCadence: ResetCadence = .never,
        weeklyStartDay: Int = 1,
        monthlyStartDay: Int = 1,
        targetValue: Decimal? = nil,
        accentColor: AccentColorToken = .slateBlue,
        quickPresets: [Decimal] = [],
        sortOrder: Int = 0,
        isArchived: Bool = false,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = Counter.sanitizedName(name)
        self.unitLabel = Counter.sanitizedUnit(unitLabel)
        self.unitPositionRaw = unitPosition.rawValue
        self.decimalPrecisionRaw = decimalPrecision.rawValue
        self.showKeypad = showKeypad
        self.allowSubtraction = allowSubtraction
        self.allowNegativeTotals = allowNegativeTotals
        self.resetCadenceRaw = resetCadence.rawValue
        self.weeklyStartDay = min(max(weeklyStartDay, 1), 7)
        self.monthlyStartDay = min(max(monthlyStartDay, 1), 31)
        self.targetValueString = targetValue.flatMap { $0 > 0 ? DecimalCodec.encode($0) : nil }
        self.accentColorRaw = accentColor.rawValue
        self.quickPresetsJSON = DecimalCodec.encodeList(quickPresets)
        self.sortOrder = sortOrder
        self.isArchived = isArchived
        self.createdAt = createdAt
        self.entries = []
    }

    public static func sanitizedName(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "Total" }
        return String(trimmed.prefix(40))
    }

    public static func sanitizedUnit(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return String(trimmed.prefix(6))
    }

    public var unitPosition: UnitPosition {
        get { UnitPosition(rawValue: unitPositionRaw) ?? .suffix }
        set { unitPositionRaw = newValue.rawValue }
    }

    public var decimalPrecision: DecimalPrecision {
        get { DecimalPrecision(rawValue: decimalPrecisionRaw) ?? .auto }
        set { decimalPrecisionRaw = newValue.rawValue }
    }

    public var resetCadence: ResetCadence {
        get { ResetCadence(rawValue: resetCadenceRaw) ?? .never }
        set { resetCadenceRaw = newValue.rawValue }
    }

    public var accentColor: AccentColorToken {
        get { AccentColorToken(rawValue: accentColorRaw) ?? .slateBlue }
        set { accentColorRaw = newValue.rawValue }
    }

    public var targetValue: Decimal? {
        get {
            guard let val = DecimalCodec.decode(targetValueString), val > 0 else { return nil }
            return val
        }
        set {
            if let v = newValue, v > 0 {
                targetValueString = DecimalCodec.encode(v)
            } else {
                targetValueString = nil
            }
        }
    }

    public var quickPresets: [Decimal] {
        get { DecimalCodec.decodeList(quickPresetsJSON) }
        set { quickPresetsJSON = DecimalCodec.encodeList(newValue) }
    }

    public var activeEntries: [LedgerEntry] {
        (entries ?? []).filter { !$0.isSoftDeleted }
    }
}

@Model
public final class LedgerEntry {
    public var id: UUID = UUID()
    public var amountString: String = "0"
    public var timestamp: Date = Date()
    public var note: String = ""
    public var kindRaw: String = LedgerEntryKind.delta.rawValue
    public var isSoftDeleted: Bool = false
    public var deletedAt: Date? = nil
    public var createdAt: Date = Date()
    public var updatedAt: Date = Date()
    public var counter: Counter? = nil

    public init(
        id: UUID = UUID(),
        amount: Decimal,
        timestamp: Date = Date(),
        note: String = "",
        kind: LedgerEntryKind = .delta,
        isSoftDeleted: Bool = false,
        deletedAt: Date? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        counter: Counter? = nil
    ) {
        self.id = id
        self.amountString = DecimalCodec.encode(amount)
        self.timestamp = timestamp
        self.note = LedgerEntry.sanitizedNote(note)
        self.kindRaw = kind.rawValue
        self.isSoftDeleted = isSoftDeleted
        self.deletedAt = deletedAt
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.counter = counter
    }

    public var kind: LedgerEntryKind {
        get { LedgerEntryKind(rawValue: kindRaw) ?? .delta }
        set {
            kindRaw = newValue.rawValue
            updatedAt = Date()
        }
    }

    public static func sanitizedNote(_ value: String) -> String {
        String(value.trimmingCharacters(in: .whitespacesAndNewlines).prefix(140))
    }

    public var amount: Decimal {
        get { DecimalCodec.decode(amountString) ?? 0 }
        set {
            amountString = DecimalCodec.encode(newValue)
            updatedAt = Date()
        }
    }
}
