import CloudKit
import Combine
import CoreData
import Foundation
import os

public enum CloudKitStoreState: Equatable, Sendable {
    case notInitialized
    case enabled(containerID: String)
    case disabledInMemory
    case disabledAppExtension
    case disabledNoAppGroup
    case fallbackLocal(error: String)
}

public enum CloudKitAccountState: Equatable, Sendable {
    case unknown
    case available
    case noAccount
    case restricted
    case temporarilyUnavailable
    case couldNotDetermine
    case error(String)
}

public struct CloudKitSyncSummary: Equatable, Sendable {
    public let title: String
    public let detail: String?
    public let isHealthy: Bool
    public let systemImage: String

    public init(title: String, detail: String?, isHealthy: Bool, systemImage: String) {
        self.title = title
        self.detail = detail
        self.isHealthy = isHealthy
        self.systemImage = systemImage
    }

    public static func summarize(
        storeState: CloudKitStoreState,
        accountState: CloudKitAccountState,
        lastSyncDate: Date?,
        lastEventError: String?,
        isSyncing: Bool
    ) -> CloudKitSyncSummary {
        switch storeState {
        case .fallbackLocal(let error):
            return CloudKitSyncSummary(
                title: "Local Only (Fallback)",
                detail: "CloudKit store failed to initialize: \(error)",
                isHealthy: false,
                systemImage: "exclamationmark.icloud"
            )
        case .disabledNoAppGroup:
            return CloudKitSyncSummary(
                title: "Local Only",
                detail: "App Group container unavailable; CloudKit sync disabled.",
                isHealthy: false,
                systemImage: "icloud.slash"
            )
        case .disabledInMemory:
            return CloudKitSyncSummary(
                title: "Demo Mode",
                detail: "In-memory store; iCloud sync disabled.",
                isHealthy: true,
                systemImage: "icloud.slash"
            )
        case .disabledAppExtension:
            return CloudKitSyncSummary(
                title: "Synced by App",
                detail: nil,
                isHealthy: true,
                systemImage: "icloud"
            )
        case .notInitialized, .enabled:
            break
        }

        switch accountState {
        case .noAccount:
            return CloudKitSyncSummary(
                title: "No iCloud Account",
                detail: "Sign in to iCloud in iOS Settings to sync counters across devices.",
                isHealthy: false,
                systemImage: "icloud.slash"
            )
        case .restricted:
            return CloudKitSyncSummary(
                title: "iCloud Restricted",
                detail: "iCloud access is restricted on this device.",
                isHealthy: false,
                systemImage: "icloud.slash"
            )
        case .temporarilyUnavailable:
            return CloudKitSyncSummary(
                title: "Temporarily Unavailable",
                detail: "iCloud is temporarily unavailable. Changes are saved locally and will sync automatically.",
                isHealthy: false,
                systemImage: "exclamationmark.icloud"
            )
        case .couldNotDetermine:
            return CloudKitSyncSummary(
                title: "Status Unavailable",
                detail: "Could not determine iCloud account status.",
                isHealthy: false,
                systemImage: "exclamationmark.icloud"
            )
        case .error(let message):
            return CloudKitSyncSummary(
                title: "Account Check Failed",
                detail: message,
                isHealthy: false,
                systemImage: "exclamationmark.icloud"
            )
        case .unknown, .available:
            break
        }

        if let eventError = lastEventError, !eventError.isEmpty {
            return CloudKitSyncSummary(
                title: "Sync Error",
                detail: eventError,
                isHealthy: false,
                systemImage: "exclamationmark.icloud"
            )
        }

        if isSyncing {
            return CloudKitSyncSummary(
                title: "Syncing…",
                detail: "Syncing with private iCloud database.",
                isHealthy: true,
                systemImage: "arrow.triangle.2.circlepath.icloud"
            )
        }

        if let lastSyncDate {
            let formatted = lastSyncDate.formatted(date: .abbreviated, time: .shortened)
            return CloudKitSyncSummary(
                title: "Active",
                detail: "Last synced \(formatted).",
                isHealthy: true,
                systemImage: "checkmark.icloud"
            )
        }

        if accountState == .available {
            return CloudKitSyncSummary(
                title: "Active",
                detail: "Private iCloud sync enabled.",
                isHealthy: true,
                systemImage: "icloud"
            )
        }

        return CloudKitSyncSummary(
            title: "Checking…",
            detail: nil,
            isHealthy: true,
            systemImage: "icloud"
        )
    }
}

@MainActor
public final class CloudKitSyncMonitor: ObservableObject {
    public static let shared = CloudKitSyncMonitor()

    private static let log = Logger(subsystem: "com.hmatt1.myrunningtotal", category: "CloudKitSync")

    @Published public private(set) var accountState: CloudKitAccountState = .unknown
    @Published public private(set) var lastSyncDate: Date?
    @Published public private(set) var lastEventError: String?
    @Published public private(set) var isSyncing: Bool = false

    private var eventObserver: NSObjectProtocol?

    private init() {}

    public func startMonitoring() {
        guard eventObserver == nil else { return }
        eventObserver = NotificationCenter.default.addObserver(
            forName: NSPersistentCloudKitContainer.eventChangedNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let event = notification.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                as? NSPersistentCloudKitContainer.Event
            else {
                return
            }
            let typeLabel: String
            switch event.type {
            case .setup: typeLabel = "setup"
            case .import: typeLabel = "import"
            case .export: typeLabel = "export"
            @unknown default: typeLabel = "sync"
            }
            let isDataTransfer = event.type == .import || event.type == .export
            let endDate = event.endDate
            let errorDescription = event.error?.localizedDescription
            let rawErrorDescription = event.error.map { String(describing: $0) }
            Task { @MainActor [weak self] in
                self?.recordEvent(
                    typeLabel: typeLabel,
                    isDataTransfer: isDataTransfer,
                    endDate: endDate,
                    errorDescription: errorDescription,
                    rawErrorDescription: rawErrorDescription
                )
            }
        }
    }

    public func refreshAccountStatus() async {
        do {
            let status = try await CKContainer(identifier: AppGroup.cloudKitContainerIdentifier).accountStatus()
            switch status {
            case .available:
                accountState = .available
            case .noAccount:
                accountState = .noAccount
            case .restricted:
                accountState = .restricted
            case .temporarilyUnavailable:
                accountState = .temporarilyUnavailable
            case .couldNotDetermine:
                accountState = .couldNotDetermine
            @unknown default:
                accountState = .couldNotDetermine
            }
        } catch {
            Self.log.error("CKContainer.accountStatus failed: \(String(describing: error), privacy: .public)")
            accountState = .error(error.localizedDescription)
        }
    }

    public var summary: CloudKitSyncSummary {
        CloudKitSyncSummary.summarize(
            storeState: RunningTotalStore.cloudKitStoreState,
            accountState: accountState,
            lastSyncDate: lastSyncDate,
            lastEventError: lastEventError,
            isSyncing: isSyncing
        )
    }

    private func recordEvent(
        typeLabel: String,
        isDataTransfer: Bool,
        endDate: Date?,
        errorDescription: String?,
        rawErrorDescription: String?
    ) {
        if endDate == nil {
            isSyncing = true
            return
        }

        isSyncing = false
        if let errorDescription {
            let detail = "CloudKit \(typeLabel) failed: \(errorDescription)"
            Self.log.error("\(detail, privacy: .public) | raw: \(rawErrorDescription ?? "", privacy: .public)")
            lastEventError = detail
        } else {
            lastEventError = nil
            if isDataTransfer {
                lastSyncDate = endDate
            }
        }
    }
}
