import SwiftData
import SwiftUI

enum CounterSettingsMode {
    case create
    case edit(Counter)
}

struct CounterSettingsSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    let mode: CounterSettingsMode
    var onCreated: ((Counter) -> Void)?

    @State private var name: String = ""
    @State private var unitLabel: String = ""
    @State private var unitPosition: UnitPosition = .suffix
    @State private var decimalPrecision: DecimalPrecision = .auto
    @State private var allowNegativeTotals: Bool = true
    @State private var resetCadence: ResetCadence = .never
    @State private var weeklyStartDay: Int = 1
    @State private var monthlyStartDay: Int = 1
    @State private var targetText: String = ""
    @State private var accentColor: AccentColorToken = .slateBlue
    @State private var preset1Text: String = ""
    @State private var preset2Text: String = ""
    @State private var preset3Text: String = ""
    @State private var isConfirmingDelete: Bool = false
    @State private var isShowingSetTotal: Bool = false

    private let weekdays: [(Int, String)] = [
        (1, "Sunday"), (2, "Monday"), (3, "Tuesday"), (4, "Wednesday"),
        (5, "Thursday"), (6, "Friday"), (7, "Saturday")
    ]

    init(mode: CounterSettingsMode, onCreated: ((Counter) -> Void)? = nil) {
        self.mode = mode
        self.onCreated = onCreated
        if case .edit(let counter) = mode {
            _name = State(initialValue: counter.name)
            _unitLabel = State(initialValue: counter.unitLabel)
            _unitPosition = State(initialValue: counter.unitPosition)
            _decimalPrecision = State(initialValue: counter.decimalPrecision)
            _allowNegativeTotals = State(initialValue: counter.allowNegativeTotals)
            _resetCadence = State(initialValue: counter.resetCadence)
            _weeklyStartDay = State(initialValue: counter.weeklyStartDay)
            _monthlyStartDay = State(initialValue: counter.monthlyStartDay)
            _targetText = State(initialValue: counter.targetValue.map { DecimalCodec.encodeForUserInput($0) } ?? "")
            _accentColor = State(initialValue: counter.accentColor)
            let presets = counter.quickPresets.map { DecimalCodec.encodeForUserInput($0) }
            _preset1Text = State(initialValue: presets.indices.contains(0) ? presets[0] : "")
            _preset2Text = State(initialValue: presets.indices.contains(1) ? presets[1] : "")
            _preset3Text = State(initialValue: presets.indices.contains(2) ? presets[2] : "")
        }
    }

    private var isEditing: Bool {
        if case .edit = mode { return true }
        return false
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Identity") {
                    TextField("Counter name (e.g. Water, Groceries)", text: $name)
                        .onChange(of: name) { _, newValue in
                            if newValue.count > 40 { name = String(newValue.prefix(40)) }
                        }
                        .accessibilityIdentifier("counter-name-field")

                    HStack {
                        TextField("Unit (optional, e.g. $, oz, mi)", text: $unitLabel)
                            .onChange(of: unitLabel) { _, newValue in
                                if newValue.count > 6 { unitLabel = String(newValue.prefix(6)) }
                            }
                        Picker("Position", selection: $unitPosition) {
                            ForEach(UnitPosition.allCases) { pos in
                                Text(pos.displayName).tag(pos)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(width: 140)
                    }
                }

                Section("Number Format & Rules") {
                    Picker("Decimal Places", selection: $decimalPrecision) {
                        ForEach(DecimalPrecision.allCases) { precision in
                            Text(precision.displayName).tag(precision)
                        }
                    }

                    Toggle("Allow Negative Totals", isOn: $allowNegativeTotals)

                    TextField("Target Value (optional, positive)", text: $targetText)
                        .keyboardType(.decimalPad)
                }

                Section("Reset Cadence") {
                    Picker("Reset", selection: $resetCadence) {
                        ForEach(ResetCadence.allCases) { cadence in
                            Text(cadence.displayName).tag(cadence)
                        }
                    }

                    if resetCadence == .weekly {
                        Picker("Week Starts On", selection: $weeklyStartDay) {
                            ForEach(weekdays, id: \.0) { day in
                                Text(day.1).tag(day.0)
                            }
                        }
                    }

                    if resetCadence == .monthly {
                        Picker("Day of Month", selection: $monthlyStartDay) {
                            ForEach(1...31, id: \.self) { day in
                                Text("\(day)").tag(day)
                            }
                        }
                    }
                }

                Section("Accent Color") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: 14) {
                        ForEach(AccentColorToken.allCases) { token in
                            Button {
                                accentColor = token
                            } label: {
                                VStack(spacing: 4) {
                                    Circle()
                                        .fill(token.tint(for: colorScheme))
                                        .frame(width: 34, height: 34)
                                        .overlay(
                                            Circle()
                                                .strokeBorder(Color.primary, lineWidth: accentColor == token ? 2.5 : 0)
                                                .padding(-3)
                                        )
                                    Text(token.displayName)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(token.displayName)
                            .accessibilityAddTraits(accentColor == token ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 6)
                }

                Section {
                    TextField("Preset 1 (e.g. +8 or -5)", text: $preset1Text)
                        .keyboardType(.numbersAndPunctuation)
                    TextField("Preset 2 (optional)", text: $preset2Text)
                        .keyboardType(.numbersAndPunctuation)
                    TextField("Preset 3 (optional)", text: $preset3Text)
                        .keyboardType(.numbersAndPunctuation)
                } header: {
                    Text("Quick Presets")
                } footer: {
                    Text("Up to 3 signed numbers exposed as one-tap actions on Home Screen widgets and Control Center.")
                }

                if case .edit(let counter) = mode {
                    Section("Current Total") {
                        Button {
                            isShowingSetTotal = true
                        } label: {
                            Label("Set Current Total…", systemImage: "equal.circle")
                        }
                        .accessibilityIdentifier("set-current-total-button")
                    }

                    Section {
                        Button {
                            RunningTotalStore.archiveCounter(counter, in: modelContext)
                            dismiss()
                        } label: {
                            Label("Archive Counter", systemImage: "archivebox")
                        }
                        .foregroundStyle(.orange)

                        Button(role: .destructive) {
                            isConfirmingDelete = true
                        } label: {
                            Label("Delete Counter Permanently", systemImage: "trash")
                        }
                    }
                }
            }
            .navigationTitle(isEditing ? "Counter Settings" : "New Total")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(!canSave)
                        .accessibilityIdentifier("save-counter-button")
                }
            }
            .alert("Delete Counter?", isPresented: $isConfirmingDelete) {
                Button("Delete Permanently", role: .destructive) {
                    if case .edit(let counter) = mode {
                        RunningTotalStore.deleteCounter(counter, in: modelContext)
                    }
                    dismiss()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This permanently deletes the counter and all of its entries.")
            }
            .sheet(isPresented: $isShowingSetTotal) {
                if case .edit(let counter) = mode {
                    SetTotalSheet(counter: counter) {
                        dismiss()
                    }
                }
            }
        }
    }

    private func parsedPresets() -> [Decimal] {
        [preset1Text, preset2Text, preset3Text]
            .compactMap { raw -> Decimal? in
                guard let val = DecimalCodec.parseSignedUserInput(raw), val != 0 else { return nil }
                return val
            }
    }

    private func parsedTarget() -> Decimal? {
        guard let val = DecimalCodec.parseUserInput(targetText), val > 0 else { return nil }
        return val
    }

    private func save() {
        let presets = parsedPresets()
        let target = parsedTarget()

        switch mode {
        case .create:
            let nextOrder = (RunningTotalStore.activeCounters(in: modelContext).map(\.sortOrder).max() ?? -1) + 1
            let counter = Counter(
                name: name,
                unitLabel: unitLabel,
                unitPosition: unitPosition,
                decimalPrecision: decimalPrecision,
                allowNegativeTotals: allowNegativeTotals,
                resetCadence: resetCadence,
                weeklyStartDay: weeklyStartDay,
                monthlyStartDay: monthlyStartDay,
                targetValue: target,
                accentColor: accentColor,
                quickPresets: presets,
                sortOrder: nextOrder
            )
            modelContext.insert(counter)
            try? modelContext.save()
            RunningTotalStore.reloadWidgets()
            onCreated?(counter)
            dismiss()

        case .edit(let counter):
            counter.name = Counter.sanitizedName(name)
            counter.unitLabel = Counter.sanitizedUnit(unitLabel)
            counter.unitPosition = unitPosition
            counter.decimalPrecision = decimalPrecision
            counter.allowNegativeTotals = allowNegativeTotals
            counter.resetCadence = resetCadence
            counter.weeklyStartDay = weeklyStartDay
            counter.monthlyStartDay = monthlyStartDay
            counter.targetValue = target
            counter.accentColor = accentColor
            counter.quickPresets = presets
            try? modelContext.save()
            RunningTotalStore.reloadWidgets()
            dismiss()
        }
    }
}
