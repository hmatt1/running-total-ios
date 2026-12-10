import XCTest

final class Pass6BugHuntTests: XCTestCase {
    func testDecimalDecodeRejectsTrailingGarbageAndDoubleDots() {
        XCTAssertNil(DecimalCodec.decode("12abc"))
        XCTAssertNil(DecimalCodec.decode("12.5.6"))
        XCTAssertNil(DecimalCodec.decode("10+5"))
        XCTAssertNil(DecimalCodec.decode("--5"))
        XCTAssertNil(DecimalCodec.decode("."))
        XCTAssertNil(DecimalCodec.decode("-"))
        XCTAssertNil(DecimalCodec.decode("NaN"))
        XCTAssertNil(DecimalCodec.decode("inf"))

        XCTAssertEqual(DecimalCodec.decode("0"), Decimal(0))
        XCTAssertEqual(DecimalCodec.decode("-12.50"), Decimal(string: "-12.50"))
        XCTAssertEqual(DecimalCodec.decode(".5"), Decimal(string: "0.5"))
        XCTAssertEqual(DecimalCodec.decode("5."), Decimal(5))
    }

    func testQuickPresetsFilterOutZeroAndNaN() {
        let encoded = DecimalCodec.encodeList([Decimal(0), Decimal.nan, Decimal(8), Decimal(-5), Decimal(16), Decimal(32)])
        let decoded = DecimalCodec.decodeList(encoded)
        XCTAssertEqual(decoded, [Decimal(8), Decimal(-5), Decimal(16)])

        let dirtyDecoded = DecimalCodec.decodeList("[\"0\", \"NaN\", \"12abc\", \"+5\", \"10\"]")
        XCTAssertEqual(dirtyDecoded, [Decimal(10)])
    }
}
