import XCTest

final class DecimalFormattingTests: XCTestCase {
    private let posix = Locale(identifier: "en_US")

    func testPrecisionModes() {
        let value = Decimal(string: "12.5")!
        XCTAssertEqual(DecimalFormatting.formatTotal(value, precision: .zero, locale: posix), "12")
        XCTAssertEqual(DecimalFormatting.formatTotal(value, precision: .one, locale: posix), "12.5")
        XCTAssertEqual(DecimalFormatting.formatTotal(value, precision: .two, locale: posix), "12.50")
        XCTAssertEqual(DecimalFormatting.formatTotal(value, precision: .auto, locale: posix), "12.5")
        XCTAssertEqual(DecimalFormatting.formatTotal(Decimal(12), precision: .auto, locale: posix), "12")
    }

    func testPrefixAndSuffixUnits() {
        let val = Decimal(string: "42.75")!
        XCTAssertEqual(
            DecimalFormatting.formatTotal(val, precision: .two, unitLabel: "$", unitPosition: .prefix, locale: posix),
            "$42.75"
        )
        XCTAssertEqual(
            DecimalFormatting.formatTotal(-val, precision: .two, unitLabel: "$", unitPosition: .prefix, locale: posix),
            "−$42.75"
        )
        XCTAssertEqual(
            DecimalFormatting.formatTotal(Decimal(64), precision: .zero, unitLabel: "oz", unitPosition: .suffix, locale: posix),
            "64 oz"
        )
    }

    func testSignedPresets() {
        XCTAssertEqual(DecimalFormatting.formatPreset(Decimal(8), precision: .zero, locale: posix), "+8")
        XCTAssertEqual(DecimalFormatting.formatPreset(Decimal(-5), precision: .zero, locale: posix), "−5")
    }
}
