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
    @State private var showKeypad: Bool = false
    @State private var allowSubtraction: Bool = false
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
    @State private var showMoreOptions: Bool = false
    @FocusState private var isNameFocused: Bool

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
            _showKeypad = State(initialValue: counter.showKeypad)
            _allowSubtraction = State(initialValue: counter.allowSubtraction)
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

    private var targetValidationError: String? {
        let trimmed = targetText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return parsedTarget() == nil ? "Enter a positive number for Target Value." : nil
    }

    private var presetsValidationError: String? {
        let nonEmpty = [preset1Text, preset2Text, preset3Text]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        for raw in nonEmpty {
            guard let val = DecimalCodec.parseSignedUserInput(raw), val != 0 else {
                return "Tap buttons must be non-zero numbers (e.g. +8 or -5)."
            }
            if !allowSubtraction && val < 0 {
                return "Enable Allow Subtraction to use negative tap buttons."
            }
        }
        return nil
    }

    private var shouldShowDecimalPrecision: Bool {
        if showKeypad || decimalPrecision != .auto {
            return true
        }
        return [preset1Text, preset2Text, preset3Text].contains { $0.contains(".") || $0.contains(",") }
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && targetValidationError == nil
            && presetsValidationError == nil
    }

    private var hasUnsavedChanges: Bool {
        switch mode {
        case .create:
            return !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || !unitLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || !targetText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || showKeypad
                || allowSubtraction
                || !allowNegativeTotals
                || decimalPrecision != .auto
                || resetCadence != .never
                || accentColor != .slateBlue
                || !preset1Text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || !preset2Text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || !preset3Text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .edit(let counter):
            let initialTarget = counter.targetValue.map { DecimalCodec.encodeForUserInput($0) } ?? ""
            let initialPresets = counter.quickPresets.map { DecimalCodec.encodeForUserInput($0) }
            let p1 = initialPresets.indices.contains(0) ? initialPresets[0] : ""
            let p2 = initialPresets.indices.contains(1) ? initialPresets[1] : ""
            let p3 = initialPresets.indices.contains(2) ? initialPresets[2] : ""
            return name != counter.name
                || unitLabel != counter.unitLabel
                || unitPosition != counter.unitPosition
                || decimalPrecision != counter.decimalPrecision
                || showKeypad != counter.showKeypad
                || allowSubtraction != counter.allowSubtraction
                || allowNegativeTotals != counter.allowNegativeTotals
                || resetCadence != counter.resetCadence
                || weeklyStartDay != counter.weeklyStartDay
                || monthlyStartDay != counter.monthlyStartDay
                || targetText != initialTarget
                || accentColor != counter.accentColor
                || preset1Text != p1
                || preset2Text != p2
                || preset3Text != p3
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Identity") {
                    TextField("Counter name (e.g. Water, Groceries)", text: $name)
                        .focused($isNameFocused)
                        .onChange(of: name) { _, newValue in
                            if newValue.count > 40 { name = String(newValue.prefix(40)) }
                        }
                        .accessibilityIdentifier("counter-name-field")

                    HStack {
                        TextField("Unit (optional, e.g. $, oz, mi)", text: $unitLabel)
                            .onChange(of: unitLabel) { _, newValue in
                                if newValue.count > 6 { unitLabel = String(newValue.prefix(6)) }
                            }
                        if !unitLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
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
                }

                accentColorSection

                if isEditing {
                    inputSection
                    numberFormatSection
                    resetCadenceSection
                    quickPresetsSection
                } else {
                    Section {
                        DisclosureGroup("More Options", isExpanded: $showMoreOptions) {
                            Toggle("Numeric Keypad", isOn: $showKeypad)
                            Toggle("Allow Subtraction", isOn: $allowSubtraction)

                            if shouldShowDecimalPrecision {
                                Picker("Decimal Places", selection: $decimalPrecision) {
                                    ForEach(DecimalPrecision.allCases) { precision in
                                        Text(precision.displayName).tag(precision)
                                    }
                                }
                            }

                            Toggle("Allow Negative Totals", isOn: $allowNegativeTotals)

                            TextField("Target Value (optional, positive)", text: $targetText)
                                .keyboardType(.decimalPad)
                            if let targetValidationError {
                                Text(targetValidationError)
                                    .font(.footnote)
                                    .foregroundStyle(.red)
                            }

                            Picker("Reset Cadence", selection: $resetCadence) {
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

                            VStack(alignment: .leading, spacing: 6) {
                                Text("Tap Buttons")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                quickPresetFields
                            }
                            if let presetsValidationError {
                                Text(presetsValidationError)
                                    .font(.footnote)
                                    .foregroundStyle(.red)
                            }
                        }
                    } footer: {
                        Text("Optional keypad, target, reset schedule, and custom tap buttons.")
                    }
                }

                if case .edit(let counter) = mode {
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
            .navigationTitle(isEditing ? "Counter Settings" : "New Counter")
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(hasUnsavedChanges)
            .onAppear {
                if !isEditing {
                    isNameFocused = true
                }
            }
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
        }
    }

    private var accentColorSection: some View {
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
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(token.displayName)
                    .accessibilityAddTraits(accentColor == token ? .isSelected : [])
                }
            }
            .padding(.vertical, 6)
        }
    }

    private var inputSection: some View {
        Section {
            Toggle("Numeric Keypad", isOn: $showKeypad)
            Toggle("Allow Subtraction", isOn: $allowSubtraction)
        } header: {
            Text("Input")
        } footer: {
            Text("Keep Keypad off for simple one-tap +1 counting.")
        }
    }

    private var numberFormatSection: some View {
        Section("Number Format & Rules") {
            if shouldShowDecimalPrecision {
                Picker("Decimal Places", selection: $decimalPrecision) {
                    ForEach(DecimalPrecision.allCases) { precision in
                        Text(precision.displayName).tag(precision)
                    }
                }
            }

            Toggle("Allow Negative Totals", isOn: $allowNegativeTotals)

            TextField("Target Value (optional, positive)", text: $targetText)
                .keyboardType(.decimalPad)

            if let targetValidationError {
                Text(targetValidationError)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
    }

    private var resetCadenceSection: some View {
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
    }

    private var quickPresetsSection: some View {
        Section {
            quickPresetFields
            if let presetsValidationError {
                Text(presetsValidationError)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        } header: {
            Text("Tap Buttons")
        } footer: {
            Text("Up to 3 amounts for one-tap logging on the main screen, widgets, and Control Center.")
        }
    }

    private var quickPresetFields: some View {
        HStack(spacing: 8) {
            presetField("+8", text: $preset1Text, label: "Tap button 1")
            presetField("+16", text: $preset2Text, label: "Tap button 2")
            presetField("−5", text: $preset3Text, label: "Tap button 3")
        }
    }

    private func presetField(_ placeholder: String, text: Binding<String>, label: String) -> some View {
        TextField(placeholder, text: text)
            .keyboardType(.numbersAndPunctuation)
            .multilineTextAlignment(.center)
            .font(.system(.body, design: .monospaced))
            .padding(.vertical, 8)
            .padding(.horizontal, 6)
            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .accessibilityLabel(label)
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
                showKeypad: showKeypad,
                allowSubtraction: allowSubtraction,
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
            AppPreferences.registerLocallyCreatedCounter(counter.id)
            try? modelContext.save()
            RunningTotalStore.reloadWidgets(countersChanged: true)
            onCreated?(counter)
            dismiss()

        case .edit(let counter):
            counter.name = Counter.sanitizedName(name)
            counter.unitLabel = Counter.sanitizedUnit(unitLabel)
            counter.unitPosition = unitPosition
            counter.decimalPrecision = decimalPrecision
            counter.showKeypad = showKeypad
            counter.allowSubtraction = allowSubtraction
            counter.allowNegativeTotals = allowNegativeTotals
            counter.resetCadence = resetCadence
            counter.weeklyStartDay = weeklyStartDay
            counter.monthlyStartDay = monthlyStartDay
            counter.targetValue = target
            counter.accentColor = accentColor
            counter.quickPresets = presets
            try? modelContext.save()
            RunningTotalStore.reloadWidgets(countersChanged: true)
            dismiss()
        }
    }
}
