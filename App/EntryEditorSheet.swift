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

    static func initialIsNegative(amount: Decimal, kind: LedgerEntryKind, allowNegativeTotals: Bool) -> Bool {
        amount < 0
    }

    static func signedAmount(_ magnitude: Decimal, isNegative: Bool) -> Decimal {
        (isNegative && magnitude != 0) ? -magnitude : magnitude
    }

    static func showsSignPicker(kind: LedgerEntryKind, allowNegativeTotals: Bool, amount: Decimal) -> Bool {
        switch kind {
        case .delta:
            return true
        case .set:
            return allowNegativeTotals || amount < 0
        }
    }

    init(counter: Counter, entry: LedgerEntry) {
        self.counter = counter
        self.entry = entry
        let amt = entry.amount
        _isNegative = State(
            initialValue: Self.initialIsNegative(
                amount: amt,
                kind: entry.kind,
                allowNegativeTotals: counter.allowNegativeTotals
            )
        )
        _magnitudeText = State(initialValue: DecimalCodec.encodeForUserInput(amt < 0 ? -amt : amt))
        _timestamp = State(initialValue: entry.timestamp)
        _note = State(initialValue: entry.note)
    }

    private var hasUnsavedChanges: Bool {
        let initialAmt = entry.amount
        let initialNegative = Self.initialIsNegative(
            amount: initialAmt,
            kind: entry.kind,
            allowNegativeTotals: counter.allowNegativeTotals
        )
        let initialMag = DecimalCodec.encodeForUserInput(initialAmt < 0 ? -initialAmt : initialAmt)
        return isNegative != initialNegative
            || magnitudeText != initialMag
            || timestamp != entry.timestamp
            || note != entry.note
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(entry.kind == .set ? "Set Total (=)" : "Value") {
                    if Self.showsSignPicker(kind: entry.kind, allowNegativeTotals: counter.allowNegativeTotals, amount: entry.amount) {
                        if entry.kind == .delta {
                            Picker("Sign", selection: $isNegative) {
                                Text("Add (+)").tag(false)
                                Text("Subtract (−)").tag(true)
                            }
                            .pickerStyle(.segmented)
                        } else {
                            Picker("Sign", selection: $isNegative) {
                                Text("Positive / Zero").tag(false)
                                Text("Negative (−)").tag(true)
                            }
                            .pickerStyle(.segmented)
                        }
                    }

                    TextField("Amount", text: $magnitudeText)
                        .keyboardType(counter.decimalPrecision.allowsDecimalInput ? .decimalPad : .numberPad)
                        .font(.system(.title3, design: .monospaced))
                        .onChange(of: magnitudeText) { _, _ in
                            errorMessage = nil
                        }
                }

                Section("Date & Time") {
                    DatePicker("Date", selection: $timestamp)
                        .onChange(of: timestamp) { _, _ in
                            errorMessage = nil
                        }
                }

                Section("Note") {
                    TextField("Add a note", text: $note, axis: .vertical)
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

                Section {
                    Button(role: .destructive) {
                        do {
                            try RunningTotalStore.trySoftDeleteEntry(entry, in: modelContext)
                            Haptics.undoAction()
                            dismiss()
                        } catch RunningTotalStoreError.negativeTotalBlocked {
                            Haptics.negativeBlocked()
                            errorMessage = "Deleting this entry would make a period total negative."
                        } catch {
                            Haptics.negativeBlocked()
                            errorMessage = "Could not delete entry."
                        }
                    } label: {
                        Label("Delete Entry", systemImage: "trash")
                    }
                }
            }
            .navigationTitle("Edit Entry")
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(hasUnsavedChanges)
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
        let signed = Self.signedAmount(unsigned, isNegative: isNegative)

        if !counter.allowNegativeTotals && (signed != entry.amount || timestamp != entry.timestamp) {
            let liveEntries = RunningTotalStore.fetchActiveEntries(for: counter.id, in: modelContext)
                .map(EntryValue.init)
            if LedgerCalculator.wouldEditViolateNonNegative(
                allEntries: liveEntries,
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
