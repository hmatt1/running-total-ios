import XCTest

final class AccentPaletteTests: XCTestCase {
    func testAllAccentColorsMeetWCAGAAInLightAndDarkMode() {
        let white = RGBColor(r: 1.0, g: 1.0, b: 1.0)
        let darkText = RGBColor(r: 0.08, g: 0.09, b: 0.11)

        for token in AccentColorToken.allCases {
            let lightContrast = token.lightTintRGB.contrastRatio(with: white)
            XCTAssertGreaterThanOrEqual(
                lightContrast,
                4.5,
                "\(token.displayName) Light Mode button contrast (\(lightContrast)) is below WCAG AA 4.5:1"
            )

            let darkContrast = token.darkTintRGB.contrastRatio(with: darkText)
            XCTAssertGreaterThanOrEqual(
                darkContrast,
                4.5,
                "\(token.displayName) Dark Mode button contrast (\(darkContrast)) is below WCAG AA 4.5:1"
            )
        }
    }
}
