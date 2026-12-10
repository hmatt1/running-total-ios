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
        app.launch()

        // 01: Primary entry canvas with an entry typed
        let digit1 = app.buttons["keypad-digit-1"]
        let digit2 = app.buttons["keypad-digit-2"]
        let submit = app.buttons["keypad-submit"]
        XCTAssertTrue(digit1.waitForExistence(timeout: 5))

        digit1.tap()
        digit2.tap()
        submit.tap()

        app.buttons["keypad-digit-8"].tap()
        captureScreenshot(named: "01-primary-canvas")

        // 02: History ledger
        app.buttons["open-history-button"].tap()
        sleep(1)
        captureScreenshot(named: "02-history-ledger")
        app.buttons["Done"].tap()

        // 03: Counter switcher
        app.buttons["counter-switcher-button"].tap()
        sleep(1)
        captureScreenshot(named: "03-counter-switcher")
    }
}
