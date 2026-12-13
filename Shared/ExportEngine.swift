import Foundation
import SwiftData

public struct ExportCounterPayload: Codable, Equatable, Sendable {
    public let id: UUID
    public let name: String
    public let unitLabel: String
    public let unitPosition: String
    public let decimalPrecision: String
    public let showKeypad: Bool
    public let allowSubtraction: Bool
    public let allowNegativeTotals: Bool
    public let resetCadence: String
    public let weeklyStartDay: Int
    public let monthlyStartDay: Int
    public let targetValue: String?
    public let accentColor: String
    public let quickPresets: [String]
    public let isArchived: Bool
    public let createdAt: Date
    public let entries: [ExportEntryPayload]
}

public struct ExportEntryPayload: Codable, Equatable, Sendable {
    public let id: UUID
    public let kind: String
    public let amount: String
    public let timestamp: Date
    public let note: String
}

public struct ExportDatabasePayload: Codable, Equatable, Sendable {
    public let exportedAt: Date
    public let counters: [ExportCounterPayload]
}

public enum ExportEngine {
    private static func sortEntries(_ entries: [LedgerEntry]) -> [LedgerEntry] {
        entries.sorted {
            if $0.timestamp != $1.timestamp {
                return $0.timestamp < $1.timestamp
            }
            if $0.createdAt != $1.createdAt {
                return $0.createdAt < $1.createdAt
            }
            return $0.id.uuidString < $1.id.uuidString
        }
    }

    public static func makeCSV(counters: [Counter], in context: ModelContext? = nil) -> String {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let grouped = context.map { RunningTotalStore.fetchAllActiveEntriesGroupedByCounter(in: $0) }

        var lines: [String] = [
            "counter_id,counter_name,entry_id,timestamp_iso8601,kind,amount,unit,note"
        ]

        for counter in counters {
            let rawEntries = grouped?[counter.id] ?? (grouped != nil ? [] : counter.activeEntries)
            let sortedEntries = sortEntries(rawEntries)
            for entry in sortedEntries {
                let row = [
                    csvEscape(counter.id.uuidString),
                    csvEscape(counter.name),
                    csvEscape(entry.id.uuidString),
                    csvEscape(iso.string(from: entry.timestamp)),
                    csvEscape(entry.kindRaw),
                    csvEscape(entry.amountString),
                    csvEscape(counter.unitLabel),
                    csvEscape(entry.note)
                ].joined(separator: ",")
                lines.append(row)
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    public static func makeJSON(
        counters: [Counter],
        exportedAt: Date = Date(),
        in context: ModelContext? = nil
    ) throws -> Data {
        let grouped = context.map { RunningTotalStore.fetchAllActiveEntriesGroupedByCounter(in: $0) }
        let payloads = counters.map { counter in
            let rawEntries = grouped?[counter.id] ?? (grouped != nil ? [] : counter.activeEntries)
            return ExportCounterPayload(
                id: counter.id,
                name: counter.name,
                unitLabel: counter.unitLabel,
                unitPosition: counter.unitPositionRaw,
                decimalPrecision: counter.decimalPrecisionRaw,
                showKeypad: counter.showKeypad,
                allowSubtraction: counter.allowSubtraction,
                allowNegativeTotals: counter.allowNegativeTotals,
                resetCadence: counter.resetCadenceRaw,
                weeklyStartDay: counter.weeklyStartDay,
                monthlyStartDay: counter.monthlyStartDay,
                targetValue: counter.targetValueString,
                accentColor: counter.accentColorRaw,
                quickPresets: counter.quickPresets.map(DecimalCodec.encode),
                isArchived: counter.isArchived,
                createdAt: counter.createdAt,
                entries: sortEntries(rawEntries)
                    .map { entry in
                        ExportEntryPayload(
                            id: entry.id,
                            kind: entry.kindRaw,
                            amount: entry.amountString,
                            timestamp: entry.timestamp,
                            note: entry.note
                        )
                    }
            )
        }
        let db = ExportDatabasePayload(exportedAt: exportedAt, counters: payloads)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(db)
    }

    public static func csvEscape(_ field: String) -> String {
        if field.contains(",") || field.contains("\"") || field.contains("\n") || field.contains("\r") {
            let escaped = field.replacingOccurrences(of: "\"", with: "\"\"")
            return "\"\(escaped)\""
        }
        return field
    }
}
