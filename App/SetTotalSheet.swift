import SwiftData
import SwiftUI

struct SetTotalSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    let counter: Counter
    var onApplied: (() -> Void)?

    @State private var valueText: String = ""
    @State private var didLoadInitialValue: Bool = false
    @State private var note: String = ""
    @State private var errorMessage: String?
    @FocusState private var isValueFocused: Bool

    init(counter: Counter, onApplied: (() -> Void)? = nil) {
        self.counter = counter
        self.onApplied = onApplied
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("New total (e.g. 0 or 100)", text: $valueText)
                        .focused($isValueFocused)
                        .keyboardType(counter.allowNegativeTotals ? .numbersAndPunctuation : (counter.decimalPrecision.allowsDecimalInput ? .decimalPad : .numberPad))
                        .font(.system(.title3, design: .monospaced))
                        .onChange(of: valueText) { _, _ in
                            errorMessage = nil
                        }
                        .accessibilityIdentifier("set-total-value-field")
                } header: {
                    Text("Set Total")
                } footer: {
                    Text("Logs a checkpoint entry (=) that sets \(counter.name) to this exact total while preserving prior history.")
                }

                Section("Note") {
                    TextField("Add a note", text: $note)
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
            .navigationTitle("Set Current Total")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Set") { apply() }
                        .accessibilityIdentifier("confirm-set-total-button")
                }
            }
            .onAppear {
                guard !didLoadInitialValue else { return }
                didLoadInitialValue = true
                let liveEntries = RunningTotalStore.fetchActiveEntries(for: counter.id, in: modelContext)
                    .map(EntryValue.init)
                let current = LedgerCalculator.currentTotal(
                    entries: liveEntries,
                    cadence: counter.resetCadence,
                    weeklyStartDay: counter.weeklyStartDay,
                    monthlyStartDay: counter.monthlyStartDay
                )
                valueText = DecimalCodec.encodeForUserInput(current)
                isValueFocused = true
            }
        }
    }

    private func apply() {
        guard let target = DecimalCodec.parseSignedUserInput(valueText) else {
            errorMessage = "Enter a valid number."
            return
        }
        do {
            _ = try RunningTotalStore.setTotal(
                for: counter,
                to: target,
                timestamp: Date(),
                note: note,
                in: modelContext
            )
            Haptics.submissionSuccess()
            onApplied?()
            dismiss()
        } catch RunningTotalStoreError.negativeTotalBlocked {
            Haptics.negativeBlocked()
            errorMessage = "Negative totals are disabled for this counter."
        } catch {
            Haptics.negativeBlocked()
            errorMessage = "Could not set total."
        }
    }
}
