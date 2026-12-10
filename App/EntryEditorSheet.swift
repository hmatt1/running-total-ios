import SwiftData
import SwiftUI

struct EntryEditorSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    let counter: Counter
    let entry: LedgerEntry

    @State private var isNegative: Bool
    @State private var magnitudeText: String
    @State private var timestamp: Date
    @State private var note: String
    @State private var errorMessage: String?

    init(counter: Counter, entry: LedgerEntry) {
        self.counter = counter
        self.entry = entry
        let amt = entry.amount
        _isNegative = State(initialValue: amt < 0)
        _magnitudeText = State(initialValue: DecimalCodec.encodeForUserInput(amt < 0 ? -amt : amt))
        _timestamp = State(initialValue: entry.timestamp)
        _note = State(initialValue: entry.note)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(entry.kind == .set ? "Set Total (=)" : "Value") {
                    if entry.kind == .delta {
                        Picker("Sign", selection: $isNegative) {
                            Text("Add (+)").tag(false)
                            Text("Subtract (−)").tag(true)
                        }
                        .pickerStyle(.segmented)
                    } else if counter.allowNegativeTotals {
                        Picker("Sign", selection: $isNegative) {
                            Text("Positive / Zero").tag(false)
                            Text("Negative (−)").tag(true)
                        }
                        .pickerStyle(.segmented)
                    }

                    TextField("Amount", text: $magnitudeText)
                        .keyboardType(counter.decimalPrecision.allowsDecimalInput ? .decimalPad : .numberPad)
                        .font(.system(.title3, design: .monospaced))
                }

                Section("Date & Time") {
                    DatePicker("Timestamp", selection: $timestamp)
                }

                Section("Note") {
                    TextField("Optional note (up to 140 chars)", text: $note, axis: .vertical)
                        .lineLimit(1...4)
                        .onChange(of: note) { _, newValue in
                            if newValue.count > 140 {
                                note = String(newValue.prefix(140))
                            }
                        }
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                            .font(.footnote)
                    }
                }
            }
            .navigationTitle("Edit Entry")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                }
            }
        }
    }

    private func save() {
        let isSetEntry = entry.kind == .set
        guard let unsigned = DecimalCodec.parseUserInput(magnitudeText),
              (isSetEntry ? unsigned >= 0 : unsigned > 0)
        else {
            errorMessage = isSetEntry ? "Enter a valid number." : "Enter a valid non-zero number."
            return
        }
        let signed = (isNegative && unsigned != 0) ? -unsigned : unsigned

        if !counter.allowNegativeTotals {
            if LedgerCalculator.wouldEditViolateNonNegative(
                allEntries: counter.activeEntries.map(EntryValue.init),
                editingID: entry.id,
                newAmount: signed,
                newTimestamp: timestamp,
                newKind: entry.kind,
                allowNegativeTotals: false,
                cadence: counter.resetCadence,
                weeklyStartDay: counter.weeklyStartDay,
                monthlyStartDay: counter.monthlyStartDay
            ) {
                Haptics.negativeBlocked()
                errorMessage = "This edit would make a period total negative."
                return
            }
        }

        entry.amount = signed
        entry.timestamp = timestamp
        entry.note = LedgerEntry.sanitizedNote(note)
        entry.updatedAt = Date()
        try? modelContext.save()
        RunningTotalStore.reloadWidgets()
        dismiss()
    }
}
