import SwiftData
import SwiftUI
import UIKit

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
    @State private var draftDate: Date = Date()
    @State private var isCustomDate: Bool = false
    @State private var draftNote: String = ""
    @State private var isEditingNote: Bool = false
    @State private var isShowingDatePicker: Bool = false
    private enum TapButtonAlertMode: Equatable {
        case edit(index: Int?)
        case add
    }

    @State private var isShowingSwitcher: Bool = false
    @State private var isShowingHistory: Bool = false
    @State private var isShowingCounterSettings: Bool = false
    @State private var isShowingSetTotal: Bool = false
    @State private var tapButtonAlertMode: TapButtonAlertMode?
    @State private var isShowingTapButtonAlert: Bool = false
    @State private var tapButtonAmountText: String = ""

    @State private var undoToast: UndoToastState?
    @State private var undoDismissTask: Task<Void, Never>?
    @State private var inlineErrorMessage: String?
    @State private var errorDismissTask: Task<Void, Never>?
    @State private var shakeTrigger: CGFloat = 0

    @ScaledMetric(relativeTo: .largeTitle) private var totalFontSize: CGFloat = 64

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
        NavigationStack {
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
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let counter = activeCounter {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            isShowingHistory = true
                        } label: {
                            Image(systemName: "clock.arrow.circlepath")
                        }
                        .accessibilityLabel("History")
                        .accessibilityIdentifier("open-history-button")
                    }

                    ToolbarItem(placement: .principal) {
                        counterSwitcherTitle(for: counter, accent: counter.accentColor.tint(for: colorScheme))
                    }

                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            isShowingCounterSettings = true
                        } label: {
                            Image(systemName: "slider.horizontal.3")
                        }
                        .accessibilityLabel("Counter settings")
                        .accessibilityIdentifier("counter-settings-button")
                    }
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
            errorDismissTask?.cancel()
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
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            let now = Date()
            referenceDate = now
            if !isCustomDate {
                selectedDate = now
            }
            reloadCachedEntries()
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
                let pruned = RunningTotalStore.pruneDuplicateEmptyDefaultCounters(in: modelContext)
                let liveCounters = pruned > 0 ? RunningTotalStore.activeCounters(in: modelContext) : activeCounters
                let liveIDs = liveCounters.map(\.id)
                if let selected = selectedCounterID, !liveIDs.contains(selected),
                   let first = liveCounters.first {
                    selectCounter(first)
                } else if let current = liveCounters.first(where: { $0.id == selectedCounterID }) ?? liveCounters.first {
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
        .sheet(isPresented: $isShowingHistory, onDismiss: {
            referenceDate = Date()
            reloadCachedEntries()
        }) {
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
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $isShowingSetTotal, onDismiss: {
            referenceDate = Date()
            reloadCachedEntries()
        }) {
            if let counter = activeCounter {
                SetTotalSheet(counter: counter, onApplied: { referenceDate = Date() })
            }
        }
        .alert(
            tapButtonAlertTitle,
            isPresented: $isShowingTapButtonAlert,
            presenting: tapButtonAlertMode
        ) { mode in
            TextField("Amount (e.g. 8)", text: $tapButtonAmountText)
                .keyboardType(
                    activeCounter?.allowSubtraction == true
                        ? .numbersAndPunctuation
                        : (activeCounter?.decimalPrecision.allowsDecimalInput == false ? .numberPad : .decimalPad)
                )
            Button("Save") {
                commitTapButtonAlert(mode: mode)
            }
            Button("Cancel", role: .cancel) {
                tapButtonAlertMode = nil
            }
        } message: { _ in
            Text("Enter the amount this button logs with one tap.")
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
                .animation(reduceMotion ? .none : .easeInOut(duration: 0.22), value: counter.id)

            VStack(spacing: 0) {
                if verticalSizeClass == .compact && !isEditingNote {
                    HStack(spacing: 12) {
                        VStack(spacing: 0) {
                            upperDisplaySection(for: counter, currentTotal: currentTotal, progress: progress, accent: accent)
                            microToolbar(for: counter, accent: accent)
                        }
                        .frame(maxWidth: .infinity)

                        inputControls(for: counter, accent: accent)
                            .frame(maxWidth: .infinity)
                    }
                    .padding(.top, 4)
                } else {
                    upperDisplaySection(for: counter, currentTotal: currentTotal, progress: progress, accent: accent)

                    if isEditingNote {
                        noteEditorBar(accent: accent)
                            .frame(maxWidth: 520)
                    }

                    microToolbar(for: counter, accent: accent)
                        .frame(maxWidth: 520)

                    if !isEditingNote {
                        inputControls(for: counter, accent: accent)
                            .frame(maxWidth: 520)
                    }
                }
            }
        }
        .overlay(alignment: verticalSizeClass == .compact ? .bottom : .top) {
            if let toast = undoToast, !isEditingNote {
                UndoToastView(toast: toast, accentColor: accent) {
                    undoEntry(toast.entryID)
                }
                .frame(maxWidth: 420)
                .padding(verticalSizeClass == .compact ? .bottom : .top, verticalSizeClass == .compact ? 12 : 8)
                .transition(reduceMotion ? .opacity : .move(edge: verticalSizeClass == .compact ? .bottom : .top).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.32, dampingFraction: 0.85), value: undoToast)
        .onChange(of: counter.decimalPrecisionRaw) { _, _ in
            keypad.configure(allowsDecimal: counter.decimalPrecision.allowsDecimalInput)
        }
        .onChange(of: counter.showKeypad) { _, isEnabled in
            if !isEnabled {
                keypad.clear()
            }
        }
    }

    @ViewBuilder
    private func upperDisplaySection(for counter: Counter, currentTotal: Decimal, progress: Double?, accent: Color) -> some View {
        if activeCounters.count >= 2 {
            TabView(
                selection: Binding(
                    get: { counter.id },
                    set: { newID in
                        if newID != counter.id {
                            switchToCounterID(newID)
                        }
                    }
                )
            ) {
                ForEach(activeCounters) { pageCounter in
                    let isCurrent = pageCounter.id == counter.id
                    let pageEntries = isCurrent
                        ? cachedEntries
                        : allActiveEntries.filter { $0.counter?.id == pageCounter.id }.map(EntryValue.init)
                    let pageTotal = isCurrent
                        ? currentTotal
                        : LedgerCalculator.currentTotal(
                            entries: pageEntries,
                            cadence: pageCounter.resetCadence,
                            weeklyStartDay: pageCounter.weeklyStartDay,
                            monthlyStartDay: pageCounter.monthlyStartDay,
                            asOf: referenceDate
                        )
                    let pageProgress = isCurrent
                        ? progress
                        : LedgerCalculator.targetProgress(total: pageTotal, target: pageCounter.targetValue)
                    let pageAccent = pageCounter.accentColor.tint(for: colorScheme)

                    upperDisplayArea(
                        for: pageCounter,
                        currentTotal: pageTotal,
                        progress: pageProgress,
                        accent: pageAccent,
                        isEmptyCounter: pageEntries.isEmpty
                    )
                    .tag(pageCounter.id)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
        } else {
            upperDisplayArea(
                for: counter,
                currentTotal: currentTotal,
                progress: progress,
                accent: accent,
                isEmptyCounter: cachedEntries.isEmpty
            )
        }
    }

    @ViewBuilder
    private func inputControls(for counter: Counter, accent: Color) -> some View {
        if counter.showKeypad {
            keypadSection(for: counter, accent: accent)
        } else {
            simpleTapSection(for: counter, accent: accent)
        }
    }

    private func simpleTapSection(for counter: Counter, accent: Color) -> some View {
        let buttonHeight: CGFloat = verticalSizeClass == .compact ? 52 : 64
        let configured = counter.quickPresets
        let indexedConfigured: [(index: Int, amount: Decimal)] = configured.enumerated().map { ($0.offset, $0.element) }
        let indexedPositives = indexedConfigured.filter { $0.amount > 0 }
        let indexedNegatives = indexedConfigured.filter { $0.amount < 0 }

        return VStack(spacing: 8) {
            if configured.isEmpty || (configured.count == 1 && configured[0] > 0) {
                let step = configured.first ?? Decimal(1)
                let addLabel = DecimalFormatting.formatPreset(step, precision: counter.decimalPrecision)
                let subLabel = DecimalFormatting.formatPreset(-step, precision: counter.decimalPrecision)

                HStack(spacing: 12) {
                    if counter.allowSubtraction {
                        Button {
                            dismissUndoToastImmediately()
                            clearInlineError()
                            submitAmount(-step, for: counter)
                        } label: {
                            Text(subLabel)
                                .font(.system(.title2, design: .monospaced).weight(.semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                                .frame(width: 96, height: buttonHeight)
                                .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.primary)
                        .accessibilityLabel("Subtract \(DecimalCodec.encodeForUserInput(step))")
                        .accessibilityIdentifier("simple-subtract-button")
                    }

                    Button {
                        dismissUndoToastImmediately()
                        clearInlineError()
                        submitAmount(step, for: counter)
                    } label: {
                        Text(addLabel)
                            .font(.system(.title2, design: .monospaced).weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .frame(maxWidth: .infinity, minHeight: buttonHeight, maxHeight: buttonHeight)
                            .background(accent, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(counter.accentColor.buttonForeground(for: colorScheme))
                    .contextMenu {
                        tapButtonContextMenu(for: counter, index: configured.isEmpty ? nil : 0, currentAmount: step)
                    }
                    .accessibilityLabel("Add \(DecimalCodec.encodeForUserInput(step))")
                    .accessibilityHint("Hold to change amount or add buttons")
                    .accessibilityIdentifier("simple-add-button")
                }
            } else if !counter.allowSubtraction {
                let shownPositives: [(index: Int?, amount: Decimal)] = indexedPositives.isEmpty
                    ? [(index: nil, amount: Decimal(1))]
                    : indexedPositives.map { (index: $0.index, amount: $0.amount) }
                HStack(spacing: 10) {
                    ForEach(Array(shownPositives.enumerated()), id: \.offset) { idx, item in
                        let label = DecimalFormatting.formatPreset(item.amount, precision: counter.decimalPrecision)
                        Button {
                            dismissUndoToastImmediately()
                            clearInlineError()
                            submitAmount(item.amount, for: counter)
                        } label: {
                            Text(label)
                                .font(.system(.title2, design: .monospaced).weight(.semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.65)
                                .frame(maxWidth: .infinity, minHeight: buttonHeight, maxHeight: buttonHeight)
                                .background(accent, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(counter.accentColor.buttonForeground(for: colorScheme))
                        .contextMenu {
                            tapButtonContextMenu(for: counter, index: item.index, currentAmount: item.amount)
                        }
                        .accessibilityLabel("Log \(label)")
                        .accessibilityHint("Hold to change amount or add buttons")
                        .accessibilityIdentifier(idx == 0 ? "simple-add-button" : "quick-preset-button-\(idx)")
                    }
                }
            } else if !indexedNegatives.isEmpty {
                let ordered = indexedNegatives + indexedPositives
                HStack(spacing: 10) {
                    ForEach(Array(ordered.enumerated()), id: \.offset) { idx, item in
                        let label = DecimalFormatting.formatPreset(item.amount, precision: counter.decimalPrecision)
                        let isNeg = item.amount < 0
                        Button {
                            dismissUndoToastImmediately()
                            clearInlineError()
                            submitAmount(item.amount, for: counter)
                        } label: {
                            Text(label)
                                .font(.system(.title2, design: .monospaced).weight(.semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.65)
                                .frame(maxWidth: .infinity, minHeight: buttonHeight, maxHeight: buttonHeight)
                                .background(
                                    isNeg ? Color(.tertiarySystemFill) : accent,
                                    in: RoundedRectangle(cornerRadius: 20, style: .continuous)
                                )
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(isNeg ? Color.primary : counter.accentColor.buttonForeground(for: colorScheme))
                        .contextMenu {
                            tapButtonContextMenu(for: counter, index: item.index, currentAmount: item.amount)
                        }
                        .accessibilityLabel("Log \(label)")
                        .accessibilityHint("Hold to change amount or add buttons")
                        .accessibilityIdentifier(isNeg ? "simple-subtract-button" : "quick-preset-button-\(idx)")
                    }
                }
            } else {
                HStack(spacing: 10) {
                    ForEach(Array(indexedPositives.enumerated()), id: \.offset) { idx, item in
                        let label = DecimalFormatting.formatPreset(item.amount, precision: counter.decimalPrecision)
                        Button {
                            dismissUndoToastImmediately()
                            clearInlineError()
                            submitAmount(item.amount, for: counter)
                        } label: {
                            Text(label)
                                .font(.system(.title2, design: .monospaced).weight(.semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.65)
                                .frame(maxWidth: .infinity, minHeight: buttonHeight, maxHeight: buttonHeight)
                                .background(accent, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(counter.accentColor.buttonForeground(for: colorScheme))
                        .contextMenu {
                            tapButtonContextMenu(for: counter, index: item.index, currentAmount: item.amount)
                        }
                        .accessibilityLabel("Log \(label)")
                        .accessibilityHint("Hold to change amount or add buttons")
                        .accessibilityIdentifier(idx == 0 ? "simple-add-button" : "quick-preset-button-\(idx)")
                    }
                }

                HStack(spacing: 10) {
                    ForEach(Array(indexedPositives.enumerated()), id: \.offset) { _, item in
                        let subLabel = DecimalFormatting.formatPreset(-item.amount, precision: counter.decimalPrecision)
                        Button {
                            dismissUndoToastImmediately()
                            clearInlineError()
                            submitAmount(-item.amount, for: counter)
                        } label: {
                            Text(subLabel)
                                .font(.system(.subheadline, design: .monospaced).weight(.semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                                .frame(maxWidth: .infinity, minHeight: 44, maxHeight: 44)
                                .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.primary)
                        .accessibilityLabel("Subtract \(DecimalCodec.encodeForUserInput(item.amount))")
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, verticalSizeClass == .compact ? 8 : 16)
    }

    @ViewBuilder
    private func tapButtonContextMenu(for counter: Counter, index: Int?, currentAmount: Decimal) -> some View {
        Button {
            tapButtonAmountText = DecimalCodec.encodeForUserInput(currentAmount)
            tapButtonAlertMode = .edit(index: index)
            isShowingTapButtonAlert = true
        } label: {
            Label("Change Amount…", systemImage: "pencil")
        }

        if counter.quickPresets.count < 3 {
            Button {
                tapButtonAmountText = ""
                tapButtonAlertMode = .add
                isShowingTapButtonAlert = true
            } label: {
                Label("Add Button…", systemImage: "plus.circle")
            }
        }

        if let index, !counter.quickPresets.isEmpty {
            Button(role: .destructive) {
                removeTapButton(at: index, for: counter)
            } label: {
                Label(counter.quickPresets.count == 1 ? "Reset to +1" : "Remove Button", systemImage: "trash")
            }
        }
    }

    private func keypadSection(for counter: Counter, accent: Color) -> some View {
        NumericKeypadView(
            allowsDecimal: counter.decimalPrecision.allowsDecimalInput,
            allowSubtraction: counter.allowSubtraction,
            hasInput: !keypad.isEmpty,
            isSubmitEnabled: keypad.isSubmittable,
            accentColor: accent,
            submitForeground: counter.accentColor.buttonForeground(for: colorScheme),
            onDigit: { digit in
                dismissUndoToastImmediately()
                clearInlineError()
                keypad.appendDigit(digit)
            },
            onDecimal: {
                dismissUndoToastImmediately()
                clearInlineError()
                keypad.appendDecimalPoint()
            },
            onBackspace: {
                dismissUndoToastImmediately()
                clearInlineError()
                keypad.backspace()
            },
            onClearAll: {
                dismissUndoToastImmediately()
                clearInlineError()
                keypad.clear()
            },
            onAdd: {
                submitEntry(for: counter, isSubtraction: false)
            },
            onSubtract: {
                submitEntry(for: counter, isSubtraction: true)
            }
        )
    }

    private func counterSwitcherTitle(for counter: Counter, accent: Color) -> some View {
        Button {
            isShowingSwitcher = true
        } label: {
            VStack(spacing: 3) {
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
            .frame(minHeight: 44)
            .padding(.horizontal, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Switch counter. Current counter: \(counter.name)")
        .accessibilityIdentifier("counter-switcher-button")
    }

    private func upperDisplayArea(for counter: Counter, currentTotal: Decimal, progress: Double?, accent: Color, isEmptyCounter: Bool) -> some View {
        let formattedTotal = DecimalFormatting.formatTotal(
            currentTotal,
            precision: counter.decimalPrecision,
            unitLabel: counter.unitLabel,
            unitPosition: counter.unitPosition
        )

        return VStack(spacing: 10) {
            Spacer(minLength: 12)

            let primaryStep = counter.quickPresets.first(where: { $0 > 0 }) ?? Decimal(1)

            Text(formattedTotal)
                .font(.system(size: min(totalFontSize, 84), weight: .semibold, design: .monospaced))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.32)
                .padding(.horizontal, 20)
                .contentShape(Rectangle())
                .contentTransition(reduceMotion ? .opacity : .numericText(value: NSDecimalNumber(decimal: currentTotal).doubleValue))
                .animation(reduceMotion ? .easeInOut(duration: 0.15) : .snappy(duration: 0.28), value: currentTotal)
                .modifier(ShakeEffect(animatableData: shakeTrigger))
                .onTapGesture {
                    if isEditingNote {
                        isNoteFieldFocused = false
                        isEditingNote = false
                        return
                    }
                    guard !counter.showKeypad else { return }
                    dismissUndoToastImmediately()
                    clearInlineError()
                    submitAmount(primaryStep, for: counter)
                }
                .accessibilityLabel("Current total")
                .accessibilityValue(formattedTotal)
                .accessibilityHint(counter.showKeypad ? "" : "Tap to add \(DecimalCodec.encodeForUserInput(primaryStep))")
                .accessibilityIdentifier("current-total-display")
                .contextMenu {
                    Button {
                        UIPasteboard.general.string = formattedTotal
                    } label: {
                        Label("Copy Total", systemImage: "doc.on.doc")
                    }

                    Button {
                        isShowingSetTotal = true
                    } label: {
                        Label("Set Current Total…", systemImage: "equal.circle")
                    }
                }

            contextLine(for: counter, progress: progress, accent: accent)

            activeInputLine(for: counter, currentTotal: currentTotal, accent: accent, isEmptyCounter: isEmptyCounter)
                .frame(minHeight: 32)

            Spacer(minLength: 10)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func contextLine(for counter: Counter, progress: Double?, accent: Color) -> some View {
        let periodLabel: String? = {
            switch counter.resetCadence {
            case .never: return nil
            case .daily: return "Today"
            case .weekly: return "This Week"
            case .monthly: return "This Month"
            }
        }()

        let targetSummary: String? = {
            guard let target = counter.targetValue, let progress else { return nil }
            let formattedTarget = DecimalFormatting.formatTotal(
                target,
                precision: counter.decimalPrecision,
                unitLabel: counter.unitLabel,
                unitPosition: counter.unitPosition
            )
            let pct = Int((progress * 100).rounded())
            return "\(pct)% of \(formattedTarget)"
        }()

        let parts = [periodLabel, targetSummary].compactMap { $0 }
        if !parts.isEmpty {
            VStack(spacing: 6) {
                Text(parts.joined(separator: " · "))
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .accessibilityIdentifier("counter-context-label")

                if let progress {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(accent.opacity(0.18))
                            Capsule()
                                .fill(accent)
                                .frame(width: geo.size.width * min(max(progress, 0), 1))
                                .animation(reduceMotion ? .none : .easeOut(duration: 0.25), value: progress)
                        }
                    }
                    .frame(width: 150, height: 4)
                    .accessibilityLabel("Target progress")
                    .accessibilityValue("\(Int((progress * 100).rounded())) percent")
                }
            }
            .padding(.horizontal, 20)
        }
    }

    @ViewBuilder
    private func activeInputLine(for counter: Counter, currentTotal: Decimal, accent: Color, isEmptyCounter: Bool) -> some View {
        if let error = inlineErrorMessage {
            Label(error, systemImage: "exclamationmark.circle.fill")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.red)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
                .accessibilityIdentifier("inline-error-label")
        } else if !counter.showKeypad || keypad.isEmpty {
            if isEmptyCounter && counter.id == activeCounter?.id {
                let hint: String = {
                    if counter.showKeypad {
                        return counter.allowSubtraction
                            ? "Enter a number, then tap + or −"
                            : "Enter a number, then tap +"
                    } else {
                        return "Tap to count"
                    }
                }()
                Text(hint)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 20)
            } else {
                Text(" ")
                    .font(.system(.title3, design: .monospaced))
            }
        } else {
            let sep = Locale.current.decimalSeparator ?? "."
            let localizedMagnitude = sep == "." ? keypad.rawText : keypad.rawText.replacingOccurrences(of: ".", with: sep)
            let displayText = counter.allowSubtraction ? localizedMagnitude : "+\(localizedMagnitude)"

            HStack(spacing: 10) {
                Text(displayText)
                    .font(.system(.title2, design: .monospaced).weight(.medium))
                    .foregroundStyle(accent)
                    .accessibilityIdentifier("active-input-display")

                if !counter.allowSubtraction, let delta = keypad.parsedUnsignedDecimal, delta != 0 {
                    let entryDate = isCustomDate ? selectedDate : referenceDate
                    let showCurrentPreview = ResetPeriodCalculator.isInCurrentPeriod(
                        entryDate,
                        cadence: counter.resetCadence,
                        weeklyStartDay: counter.weeklyStartDay,
                        monthlyStartDay: counter.monthlyStartDay,
                        asOf: referenceDate
                    )
                    if showCurrentPreview {
                        let preview = LedgerCalculator.currentTotal(
                            entries: cachedEntries + [EntryValue(id: UUID(), amount: delta, timestamp: entryDate, note: "")],
                            cadence: counter.resetCadence,
                            weeklyStartDay: counter.weeklyStartDay,
                            monthlyStartDay: counter.monthlyStartDay,
                            asOf: referenceDate
                        )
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
            }
            .padding(.horizontal, 20)
        }
    }

    private func microToolbar(for counter: Counter, accent: Color) -> some View {
        HStack(spacing: 6) {
            Button {
                isEditingNote = false
                isNoteFieldFocused = false
                draftDate = isCustomDate ? selectedDate : Date()
                isShowingDatePicker = true
            } label: {
                if isCustomDate {
                    HStack(spacing: 5) {
                        Image(systemName: "calendar")
                            .font(.caption.weight(.semibold))
                        Text(datePillLabel)
                            .font(.subheadline.weight(.medium))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(accent.opacity(0.16), in: Capsule())
                    .foregroundStyle(accent)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                } else {
                    Image(systemName: "calendar")
                        .font(.body.weight(.medium))
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Entry date: \(datePillLabel)")
            .accessibilityIdentifier("date-pill-button")

            Button {
                isEditingNote = true
            } label: {
                if !draftNote.isEmpty {
                    HStack(spacing: 5) {
                        Image(systemName: "note.text")
                            .font(.caption.weight(.semibold))
                        Text(draftNote)
                            .font(.subheadline.weight(.medium))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(accent.opacity(0.16), in: Capsule())
                    .foregroundStyle(accent)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                } else {
                    Image(systemName: "note.text")
                        .font(.body.weight(.medium))
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(draftNote.isEmpty ? "Add note" : "Note: \(draftNote)")
            .accessibilityIdentifier("note-pill-button")

            Spacer(minLength: 4)

            if !isEditingNote {
                HStack(spacing: 4) {
                    Button {
                        Haptics.keypadTap()
                        counter.allowSubtraction.toggle()
                        try? modelContext.save()
                        RunningTotalStore.reloadWidgets()
                    } label: {
                        Image(systemName: counter.allowSubtraction ? "minus.circle.fill" : "minus.circle")
                            .font(.body.weight(.medium))
                            .foregroundStyle(counter.allowSubtraction ? accent : .secondary)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Allow subtraction")
                    .accessibilityValue(counter.allowSubtraction ? "On" : "Off")
                    .accessibilityIdentifier("toggle-subtraction-button")

                    Button {
                        Haptics.keypadTap()
                        counter.showKeypad.toggle()
                        if !counter.showKeypad {
                            keypad.clear()
                        }
                        try? modelContext.save()
                        RunningTotalStore.reloadWidgets()
                    } label: {
                        Image(systemName: "circle.grid.3x3")
                            .font(.body.weight(.medium))
                            .foregroundStyle(counter.showKeypad ? accent : .secondary)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Numeric keypad")
                    .accessibilityValue(counter.showKeypad ? "Shown" : "Hidden")
                    .accessibilityIdentifier("toggle-keypad-button")
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 6)
    }

    private func noteEditorBar(accent: Color) -> some View {
        VStack(alignment: .trailing, spacing: 4) {
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    TextField("Add a note", text: $draftNote)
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
                        .accessibilityIdentifier("note-text-field")

                    if !draftNote.isEmpty {
                        Button {
                            draftNote = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear note")
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))

                Button("Done") {
                    isNoteFieldFocused = false
                    isEditingNote = false
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(accent)
                .frame(minHeight: 44)
            }

            if draftNote.count >= 110 {
                Text("\(140 - draftNote.count) characters remaining")
                    .font(.caption)
                    .foregroundStyle(draftNote.count >= 135 ? .orange : .secondary)
                    .monospacedDigit()
            }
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
            ScrollView {
                VStack(spacing: 12) {
                    DatePicker(
                        "Entry Date & Time",
                        selection: $draftDate,
                        displayedComponents: [.date, .hourAndMinute]
                    )
                    .datePickerStyle(.graphical)
                    .padding(.horizontal)

                    if isCustomDate || !Calendar.current.isDateInToday(draftDate) {
                        Button("Reset to Today") {
                            selectedDate = Date()
                            isCustomDate = false
                            isShowingDatePicker = false
                        }
                        .font(.subheadline.weight(.medium))
                        .frame(minHeight: 44)
                    }
                }
                .padding(.bottom, 16)
            }
            .navigationTitle("Entry Date")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        isShowingDatePicker = false
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        selectedDate = draftDate
                        isCustomDate = true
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
        let cal = Calendar.current
        if cal.isDateInToday(selectedDate) {
            return selectedDate.formatted(date: .omitted, time: .shortened)
        }
        if cal.isDateInYesterday(selectedDate) {
            return "Yesterday"
        }
        let sameYear = cal.component(.year, from: selectedDate) == cal.component(.year, from: referenceDate)
        if sameYear {
            return selectedDate.formatted(.dateTime.month(.abbreviated).day())
        }
        return selectedDate.formatted(date: .abbreviated, time: .omitted)
    }

    private var tapButtonAlertTitle: String {
        switch tapButtonAlertMode {
        case .edit: return "Change Button Amount"
        case .add: return "Add Tap Button"
        case nil: return ""
        }
    }

    private func commitTapButtonAlert(mode: TapButtonAlertMode) {
        defer { tapButtonAlertMode = nil }
        guard let counter = activeCounter else { return }
        guard let parsed = DecimalCodec.parseSignedUserInput(tapButtonAmountText), parsed != 0 else {
            showInlineError("Enter a valid non-zero number")
            return
        }
        let amount = counter.allowSubtraction ? parsed : (parsed < 0 ? -parsed : parsed)
        var presets = counter.quickPresets
        switch mode {
        case .edit(let index):
            if let index, presets.indices.contains(index) {
                presets[index] = amount
            } else if presets.isEmpty {
                presets = [amount]
            } else if presets.count < 3 {
                presets.append(amount)
            } else {
                presets[0] = amount
            }
        case .add:
            if presets.isEmpty {
                presets = [Decimal(1), amount]
            } else if presets.count < 3 {
                presets.append(amount)
            }
        }
        counter.quickPresets = Array(presets.prefix(3))
        try? modelContext.save()
        RunningTotalStore.reloadWidgets()
    }

    private func removeTapButton(at index: Int, for counter: Counter) {
        var presets = counter.quickPresets
        guard presets.indices.contains(index) else { return }
        presets.remove(at: index)
        counter.quickPresets = presets
        try? modelContext.save()
        RunningTotalStore.reloadWidgets()
    }

    private func submitEntry(for counter: Counter, isSubtraction: Bool) {
        guard let unsigned = keypad.parsedUnsignedDecimal, unsigned != 0 else {
            return
        }
        let amount = isSubtraction ? -unsigned : unsigned
        submitAmount(amount, for: counter)
    }

    private func submitAmount(_ amount: Decimal, for counter: Counter) {
        guard amount != 0 else { return }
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
            clearInlineError()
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
                monthlyStartDay: counter.monthlyStartDay,
                asOf: now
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
            showInlineError("Total can't go below 0")
            if !reduceMotion {
                withAnimation(.default) {
                    shakeTrigger += 1
                }
            }
        } catch {
            Haptics.negativeBlocked()
            showInlineError("Couldn't save entry. Try again.")
        }
    }

    private func showInlineError(_ message: String) {
        errorDismissTask?.cancel()
        inlineErrorMessage = message
        AccessibilityNotification.Announcement(message).post()
        errorDismissTask = Task {
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled {
                await MainActor.run {
                    inlineErrorMessage = nil
                }
            }
        }
    }

    private func clearInlineError() {
        guard inlineErrorMessage != nil else { return }
        errorDismissTask?.cancel()
        inlineErrorMessage = nil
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
            do {
                try RunningTotalStore.trySoftDeleteEntry(entry, in: modelContext)
                reloadCachedEntries()
                Haptics.undoAction()
            } catch RunningTotalStoreError.negativeTotalBlocked {
                Haptics.negativeBlocked()
                showInlineError("Total can't go below 0")
            } catch {
                Haptics.negativeBlocked()
                showInlineError("Couldn't undo entry.")
            }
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
        isShowingSetTotal = false
    }

    private func switchToCounterID(_ id: UUID) {
        if let match = activeCounters.first(where: { $0.id == id })
            ?? RunningTotalStore.activeCounter(with: id, in: modelContext) {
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
        clearInlineError()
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
