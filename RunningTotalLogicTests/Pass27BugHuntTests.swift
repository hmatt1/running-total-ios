import XCTest

final class Pass27BugHuntTests: XCTestCase {
    func testExportFilePrefixTrimsHyphensAndFallsBackSafely() {
        XCTAssertEqual(AppSettingsView.sanitizedFilePrefix(for: "Water Intake"), "water-intake")
        XCTAssertEqual(AppSettingsView.sanitizedFilePrefix(for: "---"), "my-running-total")
        XCTAssertEqual(AppSettingsView.sanitizedFilePrefix(for: " - "), "my-running-total")
        XCTAssertEqual(AppSettingsView.sanitizedFilePrefix(for: "  Coffee!  "), "coffee")
        XCTAssertEqual(AppSettingsView.sanitizedFilePrefix(for: "💰"), "my-running-total")
    }
}
