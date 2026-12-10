import SwiftData
import SwiftUI

struct CounterSwitcherSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @Query(
        filter: #Predicate<Counter> { !$0.isArchived },
        sort: [SortDescriptor(\Counter.sortOrder, order: .forward), SortDescriptor(\Counter.createdAt, order: .forward)]
    )
    private var activeCounters: [Counter]

    @Query(
        filter: #Predicate<Counter> { $0.isArchived },
        sort: [SortDescriptor(\Counter.createdAt, order: .reverse)]
    )
    private var archivedCounters: [Counter]

    @Binding var selectedCounterID: UUID?

    @State private var isShowingNewCounter = false
    @State private var isShowingAppSettings = false
    @State private var counterPendingDelete: Counter?

    var body: some View {
        NavigationStack {
            List {
                Section("Totals") {
                    ForEach(activeCounters) { counter in
                        counterRow(counter)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                selectedCounterID = counter.id
                                AppPreferences.lastActiveCounterID = counter.id
                                dismiss()
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) {
                                    counterPendingDelete = counter
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                                Button {
                                    RunningTotalStore.archiveCounter(counter, in: modelContext)
                                } label: {
                                    Label("Archive", systemImage: "archivebox")
                                }
                                .tint(.orange)
                            }
                    }
                    .onMove(perform: reorderCounters)
                }

                if !archivedCounters.isEmpty {
                    Section("Archived") {
                        ForEach(archivedCounters) { counter in
                            HStack {
                                Circle()
                                    .fill(counter.accentColor.tint(for: colorScheme).opacity(0.4))
                                    .frame(width: 10, height: 10)
                                Text(counter.name)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text(formattedTotal(for: counter))
                                    .font(.system(.subheadline, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) {
                                    counterPendingDelete = counter
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                                Button {
                                    RunningTotalStore.unarchiveCounter(counter, in: modelContext)
                                } label: {
                                    Label("Restore", systemImage: "arrow.uturn.backward")
                                }
                                .tint(.blue)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Counters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        isShowingAppSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("App Settings")
                    .accessibilityIdentifier("open-app-settings-button")
                }

                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 12) {
                        EditButton()
                        Button {
                            isShowingNewCounter = true
                        } label: {
                            Label("New Total", systemImage: "plus")
                        }
                        .accessibilityIdentifier("new-total-button")
                    }
                }
            }
            .sheet(isPresented: $isShowingNewCounter) {
                CounterSettingsSheet(mode: .create) { created in
                    selectedCounterID = created.id
                    AppPreferences.lastActiveCounterID = created.id
                    dismiss()
                }
            }
            .sheet(isPresented: $isShowingAppSettings) {
                AppSettingsView()
            }
            .alert(
                "Delete \"\(counterPendingDelete?.name ?? "Counter")\"?",
                isPresented: Binding(
                    get: { counterPendingDelete != nil },
                    set: { if !$0 { counterPendingDelete = nil } }
                )
            ) {
                Button("Delete Permanently", role: .destructive) {
                    if let target = counterPendingDelete {
                        RunningTotalStore.deleteCounter(target, in: modelContext)
                    }
                    counterPendingDelete = nil
                }
                Button("Cancel", role: .cancel) {
                    counterPendingDelete = nil
                }
            } message: {
                Text("This permanently deletes the counter and all of its logged entries.")
            }
        }
    }

    private func counterRow(_ counter: Counter) -> some View {
        HStack(spacing: 12) {
            Circle()
                .fill(counter.accentColor.tint(for: colorScheme))
                .frame(width: 10, height: 10)

            VStack(alignment: .leading, spacing: 2) {
                Text(counter.name)
                    .font(.body.weight(counter.id == selectedCounterID ? .semibold : .regular))
                if counter.resetCadence != .never {
                    Text(counter.resetCadence.displayName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            Text(formattedTotal(for: counter))
                .font(.system(.body, design: .monospaced).weight(.medium))
                .foregroundStyle(.primary)

            if counter.id == selectedCounterID {
                Image(systemName: "checkmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(counter.accentColor.tint(for: colorScheme))
            }
        }
    }

    private func formattedTotal(for counter: Counter) -> String {
        let entries = RunningTotalStore.fetchActiveEntries(for: counter.id, in: modelContext)
            .map(EntryValue.init)
        let total = LedgerCalculator.currentTotal(
            entries: entries,
            cadence: counter.resetCadence,
            weeklyStartDay: counter.weeklyStartDay,
            monthlyStartDay: counter.monthlyStartDay
        )
        return DecimalFormatting.formatTotal(
            total,
            precision: counter.decimalPrecision,
            unitLabel: counter.unitLabel,
            unitPosition: counter.unitPosition
        )
    }

    private func reorderCounters(from source: IndexSet, to destination: Int) {
        var reordered = activeCounters
        reordered.move(fromOffsets: source, toOffset: destination)
        for (idx, counter) in reordered.enumerated() {
            counter.sortOrder = idx
        }
        try? modelContext.save()
        RunningTotalStore.reloadWidgets()
    }
}
