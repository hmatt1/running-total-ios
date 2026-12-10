import SwiftData
import SwiftUI

struct AppSettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @Query(sort: [SortDescriptor(\Counter.sortOrder, order: .forward), SortDescriptor(\Counter.createdAt, order: .forward)])
    private var allCounters: [Counter]

    @State private var hapticsEnabled: Bool = AppPreferences.hapticsEnabled
    @State private var selectedScopeID: UUID? = nil // nil = All Counters
    @State private var exportedFileURL: URL?

    var body: some View {
        NavigationStack {
            Form {
                Section("Feedback") {
                    Toggle("Haptic Feedback", isOn: $hapticsEnabled)
                        .onChange(of: hapticsEnabled) { _, newValue in
                            AppPreferences.hapticsEnabled = newValue
                        }
                }

                Section {
                    Picker("Scope", selection: $selectedScopeID) {
                        Text("All Counters").tag(UUID?.none)
                        ForEach(allCounters) { counter in
                            Text(counter.name).tag(UUID?.some(counter.id))
                        }
                    }
                    .onChange(of: selectedScopeID) { _, _ in
                        exportedFileURL = nil
                    }

                    Button {
                        prepareExport(format: .csv)
                    } label: {
                        Label("Export as CSV", systemImage: "tablecells")
                    }

                    Button {
                        prepareExport(format: .json)
                    } label: {
                        Label("Export as JSON", systemImage: "curlybraces")
                    }

                    if let exportedFileURL {
                        ShareLink(item: exportedFileURL) {
                            Label("Share \(exportedFileURL.lastPathComponent)", systemImage: "square.and.arrow.up")
                        }
                    }
                } header: {
                    Text("Export Data")
                } footer: {
                    Text("Exports include all non-deleted entries with exact base-10 decimal values.")
                }

                Section("Privacy & Sync") {
                    LabeledContent("Storage", value: "On-Device + Private iCloud")
                    LabeledContent("Analytics & Tracking", value: "None")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private enum ExportFormat {
        case csv
        case json
    }

    private func prepareExport(format: ExportFormat) {
        let targetCounters: [Counter]
        let filePrefix: String
        if let id = selectedScopeID, let match = allCounters.first(where: { $0.id == id }) {
            targetCounters = [match]
            filePrefix = match.name
                .lowercased()
                .replacingOccurrences(of: " ", with: "-")
                .filter { $0.isLetter || $0.isNumber || $0 == "-" }
        } else {
            targetCounters = allCounters
            filePrefix = "my-running-total-all"
        }

        let safePrefix = filePrefix.isEmpty ? "my-running-total" : filePrefix
        let tempDir = FileManager.default.temporaryDirectory

        do {
            switch format {
            case .csv:
                let csv = ExportEngine.makeCSV(counters: targetCounters)
                let url = tempDir.appendingPathComponent("\(safePrefix).csv")
                try csv.write(to: url, atomically: true, encoding: .utf8)
                exportedFileURL = url
            case .json:
                let data = try ExportEngine.makeJSON(counters: targetCounters)
                let url = tempDir.appendingPathComponent("\(safePrefix).json")
                try data.write(to: url, options: .atomic)
                exportedFileURL = url
            }
        } catch {
            exportedFileURL = nil
        }
    }
}
