import XCTest

final class Pass5BugHuntTests: XCTestCase {
    private let deLocale = Locale(identifier: "de_DE")
    private let usLocale = Locale(identifier: "en_US")

    func testEuropeanLocaleEditRoundTripNeverCorruptsDecimal() {
        let original = Decimal(string: "12.50")!
        let prefilledDE = DecimalCodec.encodeForUserInput(original, locale: deLocale)
        XCTAssertEqual(prefilledDE, "12,50")
        XCTAssertEqual(DecimalCodec.parseUserInput(prefilledDE, locale: deLocale), original)

        // Even if a user pastes POSIX "12.50" into a de_DE text field, it must NOT become 1250!
        XCTAssertEqual(DecimalCodec.parseUserInput("12.50", locale: deLocale), original)

        // Valid German thousands grouping still parses as thousands
        XCTAssertEqual(DecimalCodec.parseUserInput("1.234", locale: deLocale), Decimal(1234))
        XCTAssertEqual(DecimalCodec.parseUserInput("1.234,50", locale: deLocale), Decimal(string: "1234.50"))

        // US round-trip & grouping
        let prefilledUS = DecimalCodec.encodeForUserInput(original, locale: usLocale)
        XCTAssertEqual(prefilledUS, "12.50")
        XCTAssertEqual(DecimalCodec.parseUserInput(prefilledUS, locale: usLocale), original)
        XCTAssertEqual(DecimalCodec.parseUserInput("1,234.50", locale: usLocale), Decimal(string: "1234.50"))
    }
}
