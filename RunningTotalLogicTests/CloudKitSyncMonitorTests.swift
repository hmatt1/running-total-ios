import XCTest

final class CloudKitSyncMonitorTests: XCTestCase {
    func testFallbackLocalTakesPrecedenceOverAccountStatus() {
        let summary = CloudKitSyncSummary.summarize(
            storeState: .fallbackLocal(error: "entitlement missing"),
            accountState: .available,
            lastSyncDate: Date(),
            lastEventError: nil,
            isSyncing: false
        )
        XCTAssertEqual(summary.title, "Local Only (Fallback)")
        XCTAssertFalse(summary.isHealthy)
        XCTAssertTrue(summary.detail?.contains("entitlement missing") == true)
    }

    func testNoAppGroupReportsLocalOnly() {
        let summary = CloudKitSyncSummary.summarize(
            storeState: .disabledNoAppGroup,
            accountState: .available,
            lastSyncDate: nil,
            lastEventError: nil,
            isSyncing: false
        )
        XCTAssertEqual(summary.title, "Local Only")
        XCTAssertFalse(summary.isHealthy)
    }

    func testNoAccountReportsUnhealthy() {
        let summary = CloudKitSyncSummary.summarize(
            storeState: .enabled(containerID: AppGroup.cloudKitContainerIdentifier),
            accountState: .noAccount,
            lastSyncDate: nil,
            lastEventError: nil,
            isSyncing: false
        )
        XCTAssertEqual(summary.title, "No iCloud Account")
        XCTAssertFalse(summary.isHealthy)
    }

    func testEventErrorSurfacesExactDetail() {
        let summary = CloudKitSyncSummary.summarize(
            storeState: .enabled(containerID: AppGroup.cloudKitContainerIdentifier),
            accountState: .available,
            lastSyncDate: Date(),
            lastEventError: "CloudKit export failed: Cannot create new type CD_Counter in production schema",
            isSyncing: false
        )
        XCTAssertEqual(summary.title, "Sync Error")
        XCTAssertFalse(summary.isHealthy)
        XCTAssertTrue(summary.detail?.contains("CD_Counter") == true)
    }

    func testActiveWithLastSyncDateIsHealthy() {
        let summary = CloudKitSyncSummary.summarize(
            storeState: .enabled(containerID: AppGroup.cloudKitContainerIdentifier),
            accountState: .available,
            lastSyncDate: Date(timeIntervalSince1970: 1_765_000_000),
            lastEventError: nil,
            isSyncing: false
        )
        XCTAssertEqual(summary.title, "Active")
        XCTAssertTrue(summary.isHealthy)
        XCTAssertTrue(summary.detail?.hasPrefix("Last synced ") == true)
    }

    func testSyncingStateIsHealthy() {
        let summary = CloudKitSyncSummary.summarize(
            storeState: .enabled(containerID: AppGroup.cloudKitContainerIdentifier),
            accountState: .available,
            lastSyncDate: nil,
            lastEventError: nil,
            isSyncing: true
        )
        XCTAssertEqual(summary.title, "Syncing…")
        XCTAssertTrue(summary.isHealthy)
    }
}
