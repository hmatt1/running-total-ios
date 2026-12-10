import SwiftUI

public struct RGBColor: Equatable, Sendable {
    public let r: Double
    public let g: Double
    public let b: Double

    public init(r: Double, g: Double, b: Double) {
        self.r = r
        self.g = g
        self.b = b
    }

    public var swiftUIColor: Color {
        Color(red: r, green: g, blue: b)
    }

    /// Relative luminance per WCAG 2.1.
    public var relativeLuminance: Double {
        func linearize(_ c: Double) -> Double {
            c <= 0.03928 ? (c / 12.92) : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linearize(r) + 0.7152 * linearize(g) + 0.0722 * linearize(b)
    }

    public func contrastRatio(with other: RGBColor) -> Double {
        let l1 = max(relativeLuminance, other.relativeLuminance)
        let l2 = min(relativeLuminance, other.relativeLuminance)
        return (l1 + 0.05) / (l2 + 0.05)
    }
}

/// Curated palette of muted, WCAG AA-accessible accent colors tuned for Light and Dark Mode.
public enum AccentColorToken: String, CaseIterable, Codable, Identifiable, Sendable {
    case slateBlue
    case sageGreen
    case terracotta
    case plum
    case ochre
    case deepTeal
    case dustyRose
    case graphite

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .slateBlue: return "Slate Blue"
        case .sageGreen: return "Sage"
        case .terracotta: return "Terracotta"
        case .plum: return "Plum"
        case .ochre: return "Ochre"
        case .deepTeal: return "Teal"
        case .dustyRose: return "Rose"
        case .graphite: return "Graphite"
        }
    }

    /// Primary button / accent tint in Light Mode (designed for >= 4.5:1 against white text).
    public var lightTintRGB: RGBColor {
        switch self {
        case .slateBlue:  return RGBColor(r: 0.20, g: 0.38, b: 0.62)
        case .sageGreen:  return RGBColor(r: 0.21, g: 0.45, b: 0.34)
        case .terracotta: return RGBColor(r: 0.65, g: 0.29, b: 0.20)
        case .plum:       return RGBColor(r: 0.45, g: 0.27, b: 0.52)
        case .ochre:      return RGBColor(r: 0.56, g: 0.38, b: 0.12)
        case .deepTeal:   return RGBColor(r: 0.14, g: 0.44, b: 0.48)
        case .dustyRose:  return RGBColor(r: 0.62, g: 0.25, b: 0.37)
        case .graphite:   return RGBColor(r: 0.28, g: 0.31, b: 0.35)
        }
    }

    /// Primary button / accent tint in Dark Mode (designed for >= 4.5:1 against near-black text).
    public var darkTintRGB: RGBColor {
        switch self {
        case .slateBlue:  return RGBColor(r: 0.53, g: 0.71, b: 0.92)
        case .sageGreen:  return RGBColor(r: 0.52, g: 0.79, b: 0.65)
        case .terracotta: return RGBColor(r: 0.92, g: 0.59, b: 0.49)
        case .plum:       return RGBColor(r: 0.78, g: 0.61, b: 0.87)
        case .ochre:      return RGBColor(r: 0.89, g: 0.72, b: 0.42)
        case .deepTeal:   return RGBColor(r: 0.45, g: 0.79, b: 0.83)
        case .dustyRose:  return RGBColor(r: 0.91, g: 0.57, b: 0.68)
        case .graphite:   return RGBColor(r: 0.69, g: 0.73, b: 0.78)
        }
    }

    public func tint(for colorScheme: ColorScheme) -> Color {
        (colorScheme == .dark ? darkTintRGB : lightTintRGB).swiftUIColor
    }

    public func buttonForeground(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark ? Color(red: 0.08, green: 0.09, blue: 0.11) : .white
    }

    public func backgroundWash(for colorScheme: ColorScheme) -> Color {
        tint(for: colorScheme).opacity(colorScheme == .dark ? 0.10 : 0.07)
    }
}
