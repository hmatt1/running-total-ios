import XCTest

final class Pass7BugHuntTests: XCTestCase {
    func testFromDoubleHandlesScientificNotationAndRejectsNonFinite() {
        XCTAssertNil(DecimalCodec.fromDouble(.nan))
        XCTAssertNil(DecimalCodec.fromDouble(.infinity))
        XCTAssertNil(DecimalCodec.fromDouble(-.infinity))

        XCTAssertEqual(DecimalCodec.fromDouble(0.3), Decimal(string: "0.3"))
        XCTAssertEqual(DecimalCodec.fromDouble(0.00001), Decimal(string: "0.00001"))
        XCTAssertEqual(DecimalCodec.fromDouble(-0.00001), Decimal(string: "-0.00001"))
        XCTAssertEqual(DecimalCodec.fromDouble(1e12), Decimal(string: "1000000000000"))
        XCTAssertEqual(DecimalCodec.fromDouble(0.0), Decimal(0))
    }
}
