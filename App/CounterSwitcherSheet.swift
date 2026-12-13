import SwiftData
import SwiftUI

struct CounterSwitcherSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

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
    @State private var isConfirmingDelete = false
    @State private var undoToast: UndoToastState?
    @State private var undoDismissTask: Task<Void, Never>?
    @State private var refreshToken: Int = 0

    var body: some View {
        let _ = refreshToken
        let entriesByCounter = RunningTotalStore.fetchAllActiveEntriesGroupedByCounter(in: modelContext)
            .mapValues { $0.map(EntryValue.init) }

        NavigationStack {
            List {
                Section {
                    ForEach(activeCounters) { counter in
                        Button {
                            selectedCounterID = counter.id
                            AppPreferences.lastActiveCounterID = counter.id
                            dismiss()
                        } label: {
                            counterRow(counter, entries: entriesByCounter[counter.id] ?? [])
                        }
                        .foregroundStyle(.primary)
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                counterPendingDelete = counter
                                isConfirmingDelete = true
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                            Button {
                                archiveCounter(counter)
                            } label: {
                                Label("Archive", systemImage: "archivebox")
                            }
                            .tint(.orange)
                        }
                    }
                    .onMove(perform: reorderCounters)
                }

                if !archivedCounters.isEmpty {
                    Section {
                        DisclosureGroup("Archived (\(archivedCounters.count))") {
                            ForEach(archivedCounters) { counter in
                                HStack {
                                    Circle()
                                        .fill(counter.accentColor.tint(for: colorScheme).opacity(0.4))
                                        .frame(width: 10, height: 10)
                                    Text(counter.name)
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Text(formattedTotal(for: counter, entries: entriesByCounter[counter.id] ?? []))
                                        .font(.system(.subheadline, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                }
                                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                    Button(role: .destructive) {
                                        counterPendingDelete = counter
                                        isConfirmingDelete = true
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
                        .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Counters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarLeading) {
                    Button {
                        isShowingAppSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("App Settings")
                    .accessibilityIdentifier("open-app-settings-button")

                    if activeCounters.count >= 2 {
                        EditButton()
                    }
                }

                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        isShowingNewCounter = true
                    } label: {
                        Label("New Counter", systemImage: "plus")
                    }
                    .accessibilityIdentifier("new-total-button")

                    Button("Done") {
                        dismiss()
                    }
                }
            }
            .overlay(alignment: .bottom) {
                if let toast = undoToast {
                    UndoToastView(
                        toast: toast,
                        accentColor: AccentColorToken.slateBlue.tint(for: colorScheme)
                    ) {
                        undoArchive(toast.entryID)
                    }
                    .padding(.bottom, 16)
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.easeInOut(duration: 0.2), value: undoToast)
            .onDisappear {
                undoDismissTask?.cancel()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    refreshToken &+= 1
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
                refreshToken &+= 1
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
                isPresented: $isConfirmingDelete,
                presenting: counterPendingDelete
            ) { target in
                Button("Delete Permanently", role: .destructive) {
                    RunningTotalStore.deleteCounter(target, in: modelContext)
                    counterPendingDelete = nil
                }
                Button("Cancel", role: .cancel) {
                    counterPendingDelete = nil
                }
            } message: { _ in
                Text("This permanently deletes the counter and all of its logged entries.")
            }
        }
    }

    private func counterRow(_ counter: Counter, entries: [EntryValue]) -> some View {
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

            Text(formattedTotal(for: counter, entries: entries))
                .font(.system(.body, design: .monospaced).weight(.medium))
                .foregroundStyle(.primary)

            if counter.id == selectedCounterID {
                Image(systemName: "checkmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(counter.accentColor.tint(for: colorScheme))
            }
        }
    }

    private func formattedTotal(for counter: Counter, entries: [EntryValue]) -> String {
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
        RunningTotalStore.reloadWidgets(countersChanged: true)
    }

    private func archiveCounter(_ counter: Counter) {
        let archivedID = counter.id
        let archivedName = counter.name
        RunningTotalStore.archiveCounter(counter, in: modelContext)
        Haptics.undoAction()

        undoDismissTask?.cancel()
        undoToast = UndoToastState(entryID: archivedID, message: "Archived \(archivedName)")
        undoDismissTask = Task {
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled {
                await MainActor.run {
                    undoToast = nil
                }
            }
        }
    }

    private func undoArchive(_ counterID: UUID) {
        undoDismissTask?.cancel()
        undoToast = nil
        let descriptor = FetchDescriptor<Counter>(predicate: #Predicate { $0.id == counterID })
        if let counter = (try? modelContext.fetch(descriptor))?.first {
            RunningTotalStore.unarchiveCounter(counter, in: modelContext)
            Haptics.undoAction()
        }
    }
}
