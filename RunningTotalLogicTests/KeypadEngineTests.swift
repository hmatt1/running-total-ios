import XCTest

final class KeypadEngineTests: XCTestCase {
    func testLeadingZerosStrippedUnlessDecimalFollows() {
        var engine = KeypadEngine(allowsDecimal: true)
        engine.appendDigit(0)
        XCTAssertEqual(engine.rawText, "0")
        engine.appendDigit(0)
        XCTAssertEqual(engine.rawText, "0")
        engine.appendDigit(7)
        XCTAssertEqual(engine.rawText, "7")

        engine.clear()
        engine.appendDigit(0)
        engine.appendDecimalPoint()
        engine.appendDigit(5)
        XCTAssertEqual(engine.rawText, "0.5")
        XCTAssertEqual(engine.parsedSignedDecimal, Decimal(string: "0.5"))
    }

    func testTwelveDigitMaximumIncludingDecimals() {
        var engine = KeypadEngine(allowsDecimal: true)
        for _ in 0..<10 { engine.appendDigit(1) }
        engine.appendDecimalPoint()
        engine.appendDigit(2)
        engine.appendDigit(3)
        // 12 digits entered; 13th must be ignored
        engine.appendDigit(4)
        XCTAssertEqual(engine.digitCount, 12)
        XCTAssertEqual(engine.rawText, "1111111111.23")
    }

    func testDecimalDisabledForIntegerCounters() {
        var engine = KeypadEngine(allowsDecimal: false)
        engine.appendDigit(5)
        engine.appendDecimalPoint()
        engine.appendDigit(2)
        XCTAssertEqual(engine.rawText, "52")
    }

    func testSignToggleAndLivePreview() {
        var engine = KeypadEngine(allowsDecimal: true)
        engine.appendDigit(1)
        engine.appendDigit(2)
        engine.appendDecimalPoint()
        engine.appendDigit(5)
        XCTAssertEqual(engine.displayInputString, "+12.5")
        XCTAssertEqual(engine.previewTotal(from: Decimal(string: "100")!), Decimal(string: "112.5"))

        engine.toggleSign()
        XCTAssertEqual(engine.displayInputString, "−12.5")
        XCTAssertEqual(engine.previewTotal(from: Decimal(string: "100")!), Decimal(string: "87.5"))
    }

    func testEmptyAndZeroAreNotSubmittable() {
        var engine = KeypadEngine(allowsDecimal: true)
        XCTAssertFalse(engine.isSubmittable)
        engine.appendDigit(0)
        XCTAssertFalse(engine.isSubmittable)
        engine.appendDecimalPoint()
        engine.appendDigit(0)
        XCTAssertFalse(engine.isSubmittable)
        engine.appendDigit(1)
        XCTAssertTrue(engine.isSubmittable)
    }

    func testBackspaceResetsSignWhenCleared() {
        var engine = KeypadEngine(allowsDecimal: true)
        engine.toggleSign()
        engine.appendDigit(9)
        engine.backspace()
        XCTAssertTrue(engine.isEmpty)
        XCTAssertEqual(engine.sign, .positive)
    }
}
