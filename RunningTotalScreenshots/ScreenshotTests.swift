import XCTest

final class ScreenshotTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func captureScreenshot(named name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testCaptureAppStoreScreenshots() {
        let app = XCUIApplication()
        app.launchArguments = ["-screenshot-demo-data"]
        app.launch()

        let digit8 = app.buttons["keypad-digit-8"]
        XCTAssertTrue(digit8.waitForExistence(timeout: 5))

        // 01: Primary entry canvas with active input + live preview + target bar
        digit8.tap()
        captureScreenshot(named: "01-primary-canvas")

        // Submit +8 so total updates and shows Undo toast
        app.buttons["keypad-submit"].tap()
        sleep(1)
        captureScreenshot(named: "02-logged-undo-toast")

        // 03: History ledger with period grouping & notes
        app.buttons["open-history-button"].tap()
        sleep(1)
        captureScreenshot(named: "03-history-ledger")
        app.buttons["Done"].tap()

        // 04: Counter switcher with multiple counters
        app.buttons["counter-switcher-button"].tap()
        sleep(1)
        captureScreenshot(named: "04-counter-switcher")
        app.staticTexts["Eating Out"].tap()
        sleep(1)

        // 05: Counter settings sheet
        app.buttons["counter-settings-button"].tap()
        sleep(1)
        captureScreenshot(named: "05-counter-settings")
    }
}
