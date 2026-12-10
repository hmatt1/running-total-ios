import SwiftData
import SwiftUI

struct PrimaryEntryView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    @Query(
        filter: #Predicate<Counter> { !$0.isArchived },
        sort: [SortDescriptor(\Counter.sortOrder, order: .forward), SortDescriptor(\Counter.createdAt, order: .forward)]
    )
    private var activeCounters: [Counter]

    @Query(filter: #Predicate<LedgerEntry> { !$0.isSoftDeleted })
    private var allActiveEntries: [LedgerEntry]

    @Binding var requestedCounterID: UUID?

    @State private var selectedCounterID: UUID?
    @State private var referenceDate: Date = Date()
    @State private var cachedEntries: [EntryValue] = []
    @State private var keypad = KeypadEngine(allowsDecimal: true)
    @State private var selectedDate: Date = Date()
    @State private var isCustomDate: Bool = false
    @State private var draftNote: String = ""
    @State private var isEditingNote: Bool = false
    @State private var isShowingDatePicker: Bool = false
    @State private var isShowingSwitcher: Bool = false
    @State private var isShowingHistory: Bool = false
    @State private var isShowingCounterSettings: Bool = false

    @State private var undoToast: UndoToastState?
    @State private var undoDismissTask: Task<Void, Never>?
    @State private var shakeTrigger: CGFloat = 0

    @FocusState private var isNoteFieldFocused: Bool

    private var activeCounter: Counter? {
        if let id = selectedCounterID, let match = activeCounters.first(where: { $0.id == id }) {
            return match
        }
        return activeCounters.first
    }

    private var activeIndex: Int {
        guard let activeCounter else { return 0 }
        return activeCounters.firstIndex(where: { $0.id == activeCounter.id }) ?? 0
    }

    var body: some View {
        ZStack(alignment: .top) {
            if let counter = activeCounter {
                canvas(for: counter)
            } else {
                Color(.systemGroupedBackground)
                    .ignoresSafeArea()
                    .onAppear {
                        let created = RunningTotalStore.ensureDefaultCounterExists(in: modelContext)
                        selectCounter(created)
                    }
            }
        }
        .onAppear {
            bootstrapInitialCounter()
            consumePendingDeepLink()
            if let id = requestedCounterID {
                dismissAllSheets()
                switchToCounterID(id)
                requestedCounterID = nil
            }
        }
        .onDisappear {
            undoDismissTask?.cancel()
        }
        .onChange(of: requestedCounterID) { _, newValue in
            if let id = newValue {
                dismissAllSheets()
                switchToCounterID(id)
                requestedCounterID = nil
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: DeepLink.counterNavigationNotification)) { notification in
            if let id = notification.object as? UUID {
                AppPreferences.pendingDeepLinkCounterID = nil
                dismissAllSheets()
                switchToCounterID(id)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                let now = Date()
                referenceDate = now
                if !isCustomDate {
                    selectedDate = now
                }
                _ = RunningTotalStore.pruneDuplicateEmptyDefaultCounters(in: modelContext)
                consumePendingDeepLink()
                reloadCachedEntries()
            }
        }
        .onChange(of: allActiveEntries.map(\.updatedAt)) { _, _ in
            reloadCachedEntries()
        }
        .onChange(of: activeCounters.map(\.id)) { _, ids in
            if activeCounters.isEmpty {
                let created = RunningTotalStore.ensureDefaultCounterExists(in: modelContext)
                selectCounter(created)
            } else {
                _ = RunningTotalStore.pruneDuplicateEmptyDefaultCounters(in: modelContext)
                if let selected = selectedCounterID, !ids.contains(selected),
                   let first = activeCounters.first {
                    selectCounter(first)
                } else if let current = activeCounter {
                    keypad.configure(allowsDecimal: current.decimalPrecision.allowsDecimalInput)
                    reloadCachedEntries(for: current.id)
                }
            }
        }
        .sheet(isPresented: $isShowingSwitcher, onDismiss: { reloadCachedEntries() }) {
            CounterSwitcherSheet(
                selectedCounterID: Binding(
                    get: { activeCounter?.id },
                    set: { id in
                        if let id { switchToCounterID(id) }
                    }
                )
            )
        }
        .sheet(isPresented: $isShowingHistory, onDismiss: { reloadCachedEntries() }) {
            if let counter = activeCounter {
                HistoryLedgerView(counter: counter)
            }
        }
        .sheet(isPresented: $isShowingCounterSettings, onDismiss: { reloadCachedEntries() }) {
            if let counter = activeCounter {
                CounterSettingsSheet(mode: .edit(counter))
            }
        }
        .sheet(isPresented: $isShowingDatePicker) {
            datePickerSheet
                .presentationDetents([.medium])
        }
    }

    @ViewBuilder
    private func canvas(for counter: Counter) -> some View {
        let accent = counter.accentColor.tint(for: colorScheme)
        let wash = counter.accentColor.backgroundWash(for: colorScheme)
        let currentTotal = LedgerCalculator.currentTotal(
            entries: cachedEntries,
            cadence: counter.resetCadence,
            weeklyStartDay: counter.weeklyStartDay,
            monthlyStartDay: counter.monthlyStartDay,
            asOf: referenceDate
        )
        let progress = LedgerCalculator.targetProgress(total: currentTotal, target: counter.targetValue)

        ZStack {
            Color(.systemGroupedBackground)
                .ignoresSafeArea()
            wash
                .ignoresSafeArea()

            VStack(spacing: 0) {
                if let progress {
                    targetProgressBar(progress: progress, accent: accent)
                }

                if verticalSizeClass == .compact && !isEditingNote {
                    HStack(spacing: 12) {
                        VStack(spacing: 0) {
                            header(for: counter, accent: accent)
                            upperDisplayArea(for: counter, currentTotal: currentTotal, accent: accent)
                                .contentShape(Rectangle())
                                .gesture(canvasSwipeGesture)
                            microToolbar(accent: accent)
                        }
                        .frame(maxWidth: .infinity)

                        keypadSection(for: counter, accent: accent)
                            .frame(maxWidth: .infinity)
                    }
                    .padding(.top, 4)
                } else {
                    header(for: counter, accent: accent)

                    upperDisplayArea(for: counter, currentTotal: currentTotal, accent: accent)
                        .contentShape(Rectangle())
                        .gesture(canvasSwipeGesture)

                    if isEditingNote {
                        noteEditorBar(accent: accent)
                            .frame(maxWidth: 520)
                    }

                    microToolbar(accent: accent)
                        .frame(maxWidth: 520)

                    if !isEditingNote {
                        keypadSection(for: counter, accent: accent)
                            .frame(maxWidth: 520)
                    }
                }
            }
        }
        .overlay(alignment: .top) {
            if let toast = undoToast, !isEditingNote {
                UndoToastView(toast: toast, accentColor: accent) {
                    undoEntry(toast.entryID)
                }
                .frame(maxWidth: 420)
                .padding(.top, 56)
                .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.32, dampingFraction: 0.85), value: undoToast)
        .onChange(of: counter.decimalPrecisionRaw) { _, _ in
            keypad.configure(allowsDecimal: counter.decimalPrecision.allowsDecimalInput)
        }
    }

    private func keypadSection(for counter: Counter, accent: Color) -> some View {
        NumericKeypadView(
            allowsDecimal: counter.decimalPrecision.allowsDecimalInput,
            isNegative: keypad.sign == .negative,
            isSubmitEnabled: keypad.isSubmittable,
            accentColor: accent,
            submitForeground: counter.accentColor.buttonForeground(for: colorScheme),
            onDigit: { digit in
                dismissUndoToastImmediately()
                keypad.appendDigit(digit)
            },
            onDecimal: {
                dismissUndoToastImmediately()
                keypad.appendDecimalPoint()
            },
            onToggleSign: {
                dismissUndoToastImmediately()
                keypad.toggleSign()
            },
            onBackspace: {
                dismissUndoToastImmediately()
                keypad.backspace()
            },
            onClearAll: {
                dismissUndoToastImmediately()
                keypad.clear()
            },
            onSubmit: {
                submitEntry(for: counter)
            }
        )
    }

    private func targetProgressBar(progress: Double, accent: Color) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(accent.opacity(0.15))
                Rectangle()
                    .fill(accent)
                    .frame(width: geo.size.width * progress)
                    .animation(reduceMotion ? .none : .easeOut(duration: 0.25), value: progress)
            }
        }
        .frame(height: 3)
        .accessibilityLabel("Target progress")
        .accessibilityValue("\(Int((progress * 100).rounded())) percent")
    }

    private func header(for counter: Counter, accent: Color) -> some View {
        HStack {
            Button {
                isShowingHistory = true
            } label: {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.body.weight(.medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 40, height: 40)
            }
            .accessibilityLabel("History")
            .accessibilityIdentifier("open-history-button")

            Spacer()

            Button {
                isShowingSwitcher = true
            } label: {
                VStack(spacing: 4) {
                    HStack(spacing: 4) {
                        Text(counter.name)
                            .font(.headline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.secondary)
                    }

                    if activeCounters.count >= 2 {
                        let visibleCount = min(activeCounters.count, 7)
                        let activeDot = activeCounters.count <= 7
                            ? activeIndex
                            : Int((Double(activeIndex) / Double(max(activeCounters.count - 1, 1))) * Double(visibleCount - 1))
                        HStack(spacing: 5) {
                            ForEach(0..<visibleCount, id: \.self) { idx in
                                Circle()
                                    .fill(idx == activeDot ? accent : Color.secondary.opacity(0.3))
                                    .frame(width: 5, height: 5)
                            }
                        }
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Switch counter. Current counter: \(counter.name)")
            .accessibilityIdentifier("counter-switcher-button")

            Spacer()

            Button {
                isShowingCounterSettings = true
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.body.weight(.medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 40, height: 40)
            }
            .accessibilityLabel("Counter settings")
            .accessibilityIdentifier("counter-settings-button")
        }
        .padding(.horizontal, 12)
        .padding(.top, 6)
    }

    private func upperDisplayArea(for counter: Counter, currentTotal: Decimal, accent: Color) -> some View {
        let formattedTotal = DecimalFormatting.formatTotal(
            currentTotal,
            precision: counter.decimalPrecision,
            unitLabel: counter.unitLabel,
            unitPosition: counter.unitPosition
        )

        return VStack(spacing: 12) {
            Spacer(minLength: 16)

            Text(formattedTotal)
                .font(.system(size: 64, weight: .semibold, design: .monospaced))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.32)
                .padding(.horizontal, 20)
                .contentTransition(reduceMotion ? .opacity : .numericText(value: NSDecimalNumber(decimal: currentTotal).doubleValue))
                .animation(reduceMotion ? .easeInOut(duration: 0.15) : .snappy(duration: 0.28), value: currentTotal)
                .modifier(ShakeEffect(animatableData: shakeTrigger))
                .accessibilityLabel("Current total")
                .accessibilityValue(formattedTotal)
                .accessibilityIdentifier("current-total-display")

            activeInputLine(for: counter, currentTotal: currentTotal, accent: accent)
                .frame(minHeight: 32)

            Spacer(minLength: 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func activeInputLine(for counter: Counter, currentTotal: Decimal, accent: Color) -> some View {
        if keypad.isEmpty {
            Text(" ")
                .font(.system(.title3, design: .monospaced))
        } else {
            HStack(spacing: 10) {
                Text(keypad.displayInputString)
                    .font(.system(.title2, design: .monospaced).weight(.medium))
                    .foregroundStyle(accent)
                    .accessibilityIdentifier("active-input-display")

                let entryDate = isCustomDate ? selectedDate : referenceDate
                let showCurrentPreview = ResetPeriodCalculator.isInCurrentPeriod(
                    entryDate,
                    cadence: counter.resetCadence,
                    weeklyStartDay: counter.weeklyStartDay,
                    monthlyStartDay: counter.monthlyStartDay,
                    asOf: referenceDate
                )
                if showCurrentPreview, let delta = keypad.parsedSignedDecimal, delta != 0 {
                    let preview: Decimal
                    if isCustomDate {
                        let candidate = EntryValue(id: UUID(), amount: delta, timestamp: entryDate, note: "")
                        preview = LedgerCalculator.currentTotal(
                            entries: cachedEntries + [candidate],
                            cadence: counter.resetCadence,
                            weeklyStartDay: counter.weeklyStartDay,
                            monthlyStartDay: counter.monthlyStartDay,
                            asOf: referenceDate
                        )
                    } else {
                        preview = currentTotal + delta
                    }
                    let previewString = DecimalFormatting.formatTotal(
                        preview,
                        precision: counter.decimalPrecision,
                        unitLabel: counter.unitLabel,
                        unitPosition: counter.unitPosition
                    )
                    Text("→ \(previewString)")
                        .font(.system(.body, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .accessibilityLabel("Resulting total \(previewString)")
                        .accessibilityIdentifier("preview-total-display")
                }
            }
            .padding(.horizontal, 20)
        }
    }

    private func microToolbar(accent: Color) -> some View {
        HStack(spacing: 10) {
            Button {
                isEditingNote = false
                isNoteFieldFocused = false
                if !isCustomDate {
                    selectedDate = Date()
                }
                isShowingDatePicker = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "calendar")
                        .font(.caption.weight(.semibold))
                    Text(datePillLabel)
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(
                    isCustomDate ? accent.opacity(0.18) : Color(.secondarySystemGroupedBackground),
                    in: Capsule()
                )
                .foregroundStyle(isCustomDate ? accent : .secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Entry date: \(datePillLabel)")
            .accessibilityIdentifier("date-pill-button")

            Button {
                isEditingNote = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "note.text")
                        .font(.caption.weight(.semibold))
                    Text(draftNote.isEmpty ? "Note" : draftNote)
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(
                    !draftNote.isEmpty ? accent.opacity(0.18) : Color(.secondarySystemGroupedBackground),
                    in: Capsule()
                )
                .foregroundStyle(!draftNote.isEmpty ? accent : .secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(draftNote.isEmpty ? "Add note" : "Note: \(draftNote)")
            .accessibilityIdentifier("note-pill-button")

            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
    }

    private func noteEditorBar(accent: Color) -> some View {
        HStack(spacing: 10) {
            TextField("Optional note (up to 140 chars)", text: $draftNote)
                .focused($isNoteFieldFocused)
                .submitLabel(.done)
                .onChange(of: draftNote) { _, newValue in
                    if newValue.count > 140 {
                        draftNote = String(newValue.prefix(140))
                    }
                }
                .onSubmit {
                    isNoteFieldFocused = false
                    isEditingNote = false
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
                .accessibilityIdentifier("note-text-field")

            Button("Done") {
                isNoteFieldFocused = false
                isEditingNote = false
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(accent)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .onAppear {
            isNoteFieldFocused = true
        }
        .onChange(of: isNoteFieldFocused) { _, focused in
            if !focused {
                isEditingNote = false
            }
        }
    }

    private var datePickerSheet: some View {
        NavigationStack {
            VStack(spacing: 12) {
                DatePicker(
                    "Entry Date & Time",
                    selection: Binding(
                        get: { selectedDate },
                        set: { newDate in
                            selectedDate = newDate
                            isCustomDate = true
                        }
                    ),
                    displayedComponents: [.date, .hourAndMinute]
                )
                .datePickerStyle(.graphical)
                .padding(.horizontal)

                if isCustomDate {
                    Button("Reset to Today") {
                        selectedDate = Date()
                        isCustomDate = false
                        isShowingDatePicker = false
                    }
                    .font(.subheadline.weight(.medium))
                }
            }
            .navigationTitle("Entry Date")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        isShowingDatePicker = false
                    }
                }
            }
        }
    }

    private var datePillLabel: String {
        if !isCustomDate {
            return "Today"
        }
        let formatter = DateFormatter()
        if Calendar.current.isDateInToday(selectedDate) {
            formatter.dateStyle = .none
            formatter.timeStyle = .short
            return "Today, \(formatter.string(from: selectedDate))"
        }
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: selectedDate)
    }

    private var canvasSwipeGesture: some Gesture {
        DragGesture(minimumDistance: 28, coordinateSpace: .local)
            .onEnded { value in
                let dx = value.translation.width
                let dy = value.translation.height
                if abs(dx) > abs(dy), abs(dx) > 40, activeCounters.count >= 2 {
                    if dx < 0 {
                        let next = (activeIndex + 1) % activeCounters.count
                        selectCounter(activeCounters[next])
                    } else {
                        let prev = (activeIndex - 1 + activeCounters.count) % activeCounters.count
                        selectCounter(activeCounters[prev])
                    }
                } else if dy < -48, abs(dy) > abs(dx) {
                    isShowingHistory = true
                }
            }
    }

    private func submitEntry(for counter: Counter) {
        guard let amount = keypad.parsedSignedDecimal, amount != 0 else {
            return
        }
        let now = Date()
        referenceDate = now
        let entryDate = isCustomDate ? selectedDate : now
        do {
            let entry = try RunningTotalStore.logEntry(
                for: counter,
                amount: amount,
                timestamp: entryDate,
                note: draftNote,
                in: modelContext
            )
            Haptics.submissionSuccess()
            reloadCachedEntries(for: counter.id)
            keypad.clear()
            draftNote = ""
            selectedDate = Date()
            isCustomDate = false

            let formattedAmount = DecimalFormatting.formatSigned(
                amount,
                precision: counter.decimalPrecision,
                unitLabel: counter.unitLabel,
                unitPosition: counter.unitPosition
            )
            let inCurrentPeriod = ResetPeriodCalculator.isInCurrentPeriod(
                entryDate,
                cadence: counter.resetCadence,
                weeklyStartDay: counter.weeklyStartDay,
                monthlyStartDay: counter.monthlyStartDay
            )
            let message: String
            if inCurrentPeriod {
                message = "Logged \(formattedAmount)"
            } else {
                let df = DateFormatter()
                df.dateStyle = .medium
                df.timeStyle = .none
                message = "Logged \(formattedAmount) on \(df.string(from: entryDate))"
            }
            showUndoToast(entryID: entry.id, message: message)
        } catch RunningTotalStoreError.negativeTotalBlocked {
            Haptics.negativeBlocked()
            if !reduceMotion {
                withAnimation(.default) {
                    shakeTrigger += 1
                }
            }
        } catch {
            Haptics.negativeBlocked()
        }
    }

    private func showUndoToast(entryID: UUID, message: String) {
        undoDismissTask?.cancel()
        undoToast = UndoToastState(entryID: entryID, message: message)
        undoDismissTask = Task {
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled {
                await MainActor.run {
                    undoToast = nil
                }
            }
        }
    }

    private func dismissUndoToastImmediately() {
        guard undoToast != nil else { return }
        undoDismissTask?.cancel()
        undoToast = nil
    }

    private func undoEntry(_ entryID: UUID) {
        undoDismissTask?.cancel()
        undoToast = nil
        let descriptor = FetchDescriptor<LedgerEntry>(predicate: #Predicate { $0.id == entryID })
        if let entry = (try? modelContext.fetch(descriptor))?.first {
            RunningTotalStore.softDeleteEntry(entry, in: modelContext)
            reloadCachedEntries()
            Haptics.undoAction()
        }
    }

    private func bootstrapInitialCounter() {
        if activeCounters.isEmpty {
            let created = RunningTotalStore.ensureDefaultCounterExists(in: modelContext)
            selectCounter(created)
            return
        }
        if selectedCounterID == nil {
            if let lastID = AppPreferences.lastActiveCounterID,
               let match = activeCounters.first(where: { $0.id == lastID }) {
                selectCounter(match)
            } else if let first = activeCounters.first {
                selectCounter(first)
            }
        }
    }

    private func consumePendingDeepLink() {
        if let pending = AppPreferences.pendingDeepLinkCounterID {
            AppPreferences.pendingDeepLinkCounterID = nil
            dismissAllSheets()
            switchToCounterID(pending)
        }
    }

    private func dismissAllSheets() {
        isShowingSwitcher = false
        isShowingHistory = false
        isShowingCounterSettings = false
        isShowingDatePicker = false
    }

    private func switchToCounterID(_ id: UUID) {
        if let match = activeCounters.first(where: { $0.id == id }) {
            selectCounter(match)
        }
    }

    private func selectCounter(_ counter: Counter) {
        selectedCounterID = counter.id
        AppPreferences.lastActiveCounterID = counter.id
        keypad.clear()
        keypad.configure(allowsDecimal: counter.decimalPrecision.allowsDecimalInput)
        draftNote = ""
        isEditingNote = false
        isNoteFieldFocused = false
        selectedDate = Date()
        isCustomDate = false
        dismissUndoToastImmediately()
        reloadCachedEntries(for: counter.id)
    }

    private func reloadCachedEntries(for counterID: UUID? = nil) {
        guard let id = counterID ?? activeCounter?.id else {
            cachedEntries = []
            return
        }
        cachedEntries = RunningTotalStore.fetchActiveEntries(for: id, in: modelContext)
            .map(EntryValue.init)
    }
}

private struct ShakeEffect: GeometryEffect {
    var animatableData: CGFloat

    func effectValue(size: CGSize) -> ProjectionTransform {
        let translation = 10 * sin(animatableData * .pi * 3)
        return ProjectionTransform(CGAffineTransform(translationX: translation, y: 0))
    }
}
