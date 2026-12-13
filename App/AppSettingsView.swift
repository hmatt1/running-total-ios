import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct AppSettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @Query(sort: [SortDescriptor(\Counter.sortOrder, order: .forward), SortDescriptor(\Counter.createdAt, order: .forward)])
    private var allCounters: [Counter]

    @State private var hapticsEnabled: Bool = AppPreferences.hapticsEnabled
    @State private var selectedScopeID: UUID? = nil // nil = All Counters
    @ObservedObject private var syncMonitor = CloudKitSyncMonitor.shared

    private var targetCounters: [Counter] {
        if let id = selectedScopeID, let match = allCounters.first(where: { $0.id == id }) {
            return [match]
        }
        return allCounters
    }

    static func sanitizedFilePrefix(for name: String) -> String {
        let cleaned = name
            .lowercased()
            .replacingOccurrences(of: " ", with: "-")
            .filter { $0.isLetter || $0.isNumber || $0 == "-" }
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return cleaned.isEmpty ? "my-running-total" : cleaned
    }

    private var exportFilePrefix: String {
        if let id = selectedScopeID, let match = allCounters.first(where: { $0.id == id }) {
            return Self.sanitizedFilePrefix(for: match.name)
        }
        return "my-running-total-all"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Feedback") {
                    Toggle("Haptic Feedback", isOn: $hapticsEnabled)
                        .onChange(of: hapticsEnabled) { _, newValue in
                            AppPreferences.hapticsEnabled = newValue
                        }
                }

                iCloudSyncSection

                Section {
                    Picker("Scope", selection: $selectedScopeID) {
                        Text("All Counters").tag(UUID?.none)
                        ForEach(allCounters) { counter in
                            Text(counter.isArchived ? "\(counter.name) (Archived)" : counter.name)
                                .tag(UUID?.some(counter.id))
                        }
                    }

                    ShareLink(
                        item: CSVExportDocument(counterIDs: targetCounters.map(\.id), filename: "\(exportFilePrefix).csv"),
                        preview: SharePreview("\(exportFilePrefix).csv")
                    ) {
                        Label("Export as CSV", systemImage: "tablecells")
                    }

                    ShareLink(
                        item: JSONExportDocument(counterIDs: targetCounters.map(\.id), filename: "\(exportFilePrefix).json"),
                        preview: SharePreview("\(exportFilePrefix).json")
                    ) {
                        Label("Export as JSON", systemImage: "curlybraces")
                    }
                } header: {
                    Text("Export Data")
                } footer: {
                    Text("Exports include all non-deleted entries with exact base-10 decimal values.")
                }

                Section {
                    tipRow(
                        icon: "hand.tap",
                        title: "Edit Tap Buttons",
                        detail: "Press and hold +1 (or any tap button) to change its amount or add more buttons."
                    )
                    tipRow(
                        icon: "circle.grid.3x3",
                        title: "Keypad & Subtraction",
                        detail: "Tap the minus or keypad icons above the button to show subtraction or type custom numbers."
                    )
                    tipRow(
                        icon: "hand.draw",
                        title: "Swipe Counters",
                        detail: "Swipe left or right on the total to glide between your counters."
                    )
                    tipRow(
                        icon: "equal.circle",
                        title: "Set Total Checkpoints",
                        detail: "Press and hold the total or tap = in History to jump to a value without erasing past logs."
                    )
                } header: {
                    Text("Tips")
                } footer: {
                    Text("Stored on-device and synced via private iCloud. Zero analytics or tracking.")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .task {
                await syncMonitor.refreshAccountStatus()
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private var iCloudSyncSection: some View {
        let summary = syncMonitor.summary
        return Section {
            HStack(spacing: 12) {
                Image(systemName: summary.systemImage)
                    .font(.body)
                    .foregroundStyle(summary.isHealthy ? Color.accentColor : Color.orange)
                    .frame(width: 24)
                    .accessibilityHidden(true)
                Text("Status")
                Spacer()
                Text(summary.title)
                    .foregroundStyle(summary.isHealthy ? Color.secondary : Color.orange)
            }
            if let detail = summary.detail {
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(summary.isHealthy ? Color.secondary : Color.orange)
                    .textSelection(.enabled)
            }
        } header: {
            Text("iCloud Sync")
        }
    }

    private func tipRow(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.body)
                .foregroundStyle(.secondary)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.medium))
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}

private struct CSVExportDocument: Transferable {
    let counterIDs: [UUID]
    let filename: String

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .commaSeparatedText) { doc in
            let context = ModelContext(RunningTotalStore.sharedContainer)
            let idSet = Set(doc.counterIDs)
            let counters = RunningTotalStore.allCounters(in: context).filter { idSet.contains($0.id) }
            return Data(ExportEngine.makeCSV(counters: counters, in: context).utf8)
        }
        .suggestedFileName { $0.filename }
    }
}

private struct JSONExportDocument: Transferable {
    let counterIDs: [UUID]
    let filename: String

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { doc in
            let context = ModelContext(RunningTotalStore.sharedContainer)
            let idSet = Set(doc.counterIDs)
            let counters = RunningTotalStore.allCounters(in: context).filter { idSet.contains($0.id) }
            return (try? ExportEngine.makeJSON(counters: counters, in: context)) ?? Data("[]".utf8)
        }
        .suggestedFileName { $0.filename }
    }
}
