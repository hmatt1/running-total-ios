import SwiftData
import SwiftUI

struct HistoryLedgerView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let counter: Counter

    @State private var editingEntry: LedgerEntry?
    @State private var isShowingSetTotal: Bool = false
    @State private var undoToast: UndoToastState?
    @State private var undoDismissTask: Task<Void, Never>?
    @State private var refreshToken: Int = 0

    private var liveEntries: [LedgerEntry] {
        let _ = refreshToken
        return RunningTotalStore.fetchActiveEntries(for: counter.id, in: modelContext)
    }

    private var sections: [LedgerSectionSnapshot] {
        LedgerCalculator.groupedHistory(
            entries: liveEntries.map(EntryValue.init),
            cadence: counter.resetCadence,
            weeklyStartDay: counter.weeklyStartDay,
            monthlyStartDay: counter.monthlyStartDay
        )
    }

    var body: some View {
        NavigationStack {
            Group {
                if sections.isEmpty {
                    ContentUnavailableView(
                        "No Entries Yet",
                        systemImage: "list.bullet.rectangle",
                        description: Text("Logged additions and subtractions for \(counter.name) will appear here.")
                    )
                } else {
                    List {
                        ForEach(sections) { section in
                            Section {
                                ForEach(section.rows) { row in
                                    Button {
                                        if let match = liveEntries.first(where: { $0.id == row.id }) {
                                            editingEntry = match
                                        }
                                    } label: {
                                        ledgerRow(row)
                                    }
                                    .buttonStyle(.plain)
                                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                        Button(role: .destructive) {
                                            deleteRow(row)
                                        } label: {
                                            Label("Delete", systemImage: "trash")
                                        }
                                    }
                                }
                            } header: {
                                HStack {
                                    Text(section.period.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Text(
                                        DecimalFormatting.formatTotal(
                                            section.closingSum,
                                            precision: counter.decimalPrecision,
                                            unitLabel: counter.unitLabel,
                                            unitPosition: counter.unitPosition
                                        )
                                    )
                                    .font(.system(.subheadline, design: .monospaced).weight(.semibold))
                                    .foregroundStyle(.primary)
                                }
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("History")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        isShowingSetTotal = true
                    } label: {
                        Image(systemName: "equal.circle")
                    }
                    .accessibilityLabel("Set Current Total")
                    .accessibilityIdentifier("history-set-total-button")
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .overlay(alignment: .bottom) {
                if let toast = undoToast {
                    UndoToastView(
                        toast: toast,
                        accentColor: counter.accentColor.tint(for: colorScheme)
                    ) {
                        undoDelete(toast.entryID)
                    }
                    .padding(.bottom, 16)
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.easeInOut(duration: 0.2), value: undoToast)
            .sheet(item: $editingEntry, onDismiss: { refreshToken &+= 1 }) { entry in
                EntryEditorSheet(counter: counter, entry: entry)
            }
            .sheet(isPresented: $isShowingSetTotal, onDismiss: { refreshToken &+= 1 }) {
                SetTotalSheet(counter: counter)
            }
            .onDisappear {
                undoDismissTask?.cancel()
            }
        }
    }

    private func ledgerRow(_ row: LedgerRowSnapshot) -> some View {
        let valueText: String
        if row.kind == .set {
            let formatted = DecimalFormatting.formatTotal(
                row.amount,
                precision: counter.decimalPrecision,
                unitLabel: counter.unitLabel,
                unitPosition: counter.unitPosition
            )
            valueText = "= \(formatted)"
        } else {
            valueText = DecimalFormatting.formatSigned(
                row.amount,
                precision: counter.decimalPrecision,
                unitLabel: counter.unitLabel,
                unitPosition: counter.unitPosition
            )
        }

        return HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(valueText)
                    .font(.system(.body, design: .monospaced).weight(.semibold))
                    .foregroundStyle(
                        row.kind == .set
                            ? counter.accentColor.tint(for: colorScheme)
                            : Color.primary
                    )

                if !row.note.isEmpty {
                    Text(row.note)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }

                Text(row.timestamp, format: .dateTime.month(.abbreviated).day().hour().minute())
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            let runningTotalText = DecimalFormatting.formatTotal(
                row.runningTotal,
                precision: counter.decimalPrecision,
                unitLabel: counter.unitLabel,
                unitPosition: counter.unitPosition
            )
            Text(runningTotalText)
                .font(.system(.subheadline, design: .monospaced))
                .foregroundStyle(.secondary)
                .accessibilityLabel("Running total \(runningTotalText)")
        }
        .padding(.vertical, 2)
    }

    private func deleteRow(_ row: LedgerRowSnapshot) {
        guard let entry = liveEntries.first(where: { $0.id == row.id }) else { return }
        RunningTotalStore.softDeleteEntry(entry, in: modelContext)
        refreshToken &+= 1
        Haptics.undoAction()

        undoDismissTask?.cancel()
        let formatted: String
        if row.kind == .set {
            formatted = "= " + DecimalFormatting.formatTotal(
                row.amount,
                precision: counter.decimalPrecision,
                unitLabel: counter.unitLabel,
                unitPosition: counter.unitPosition
            )
        } else {
            formatted = DecimalFormatting.formatSigned(
                row.amount,
                precision: counter.decimalPrecision,
                unitLabel: counter.unitLabel,
                unitPosition: counter.unitPosition
            )
        }
        undoToast = UndoToastState(entryID: entry.id, message: "Deleted \(formatted)")
        undoDismissTask = Task {
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled {
                await MainActor.run {
                    undoToast = nil
                }
            }
        }
    }

    private func undoDelete(_ entryID: UUID) {
        undoDismissTask?.cancel()
        undoToast = nil
        let descriptor = FetchDescriptor<LedgerEntry>(predicate: #Predicate { $0.id == entryID })
        if let entry = (try? modelContext.fetch(descriptor))?.first {
            RunningTotalStore.restoreEntry(entry, in: modelContext)
            refreshToken &+= 1
            Haptics.undoAction()
        }
    }
}
