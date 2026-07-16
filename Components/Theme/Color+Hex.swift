import Combine
import SwiftUI

//
//  Color+Hex.swift
//  Apex
//
//  Convenience initializers and display utilities for hex-based colors.
//

extension Color {
    /// Creates a color from a 0xRRGGBB hex value.
    init(hex: UInt, alpha: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: alpha
        )
    }

    /// Creates a Color from a "#RRGGBB" or "RRGGBB" hex string. Returns nil
    /// if the string isn't a valid 6-digit hex.
    init?(hexString: String) {
        var s = hexString.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s = String(s.dropFirst()) }
        guard s.count == 6, let value = UInt(s, radix: 16) else { return nil }
        self.init(hex: value)
    }

    /// Converts this Color to a "#RRGGBB" hex string (sRGB, best-effort).
    /// Returns nil only if UIColor can't resolve the color space.
    func toHexString() -> String? {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a) else { return nil }
        return String(format: "#%02X%02X%02X",
                      Int((r * 255).rounded()),
                      Int((g * 255).rounded()),
                      Int((b * 255).rounded()))
    }

    /// Relative luminance per WCAG 2.1 (0 = pure black, 1 = pure white).
    var luminance: Double {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: nil)
        let linearize: (CGFloat) -> Double = { c in
            let f = Double(c)
            return f <= 0.04045 ? f / 12.92 : pow((f + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linearize(r) + 0.7152 * linearize(g) + 0.0722 * linearize(b)
    }

    /// True when this color is light enough to become unreadable against the
    /// app's dark background — callers should add a drop shadow in this case.
    var needsContrastShadow: Bool { luminance > 0.5 }

    /// Maps a "#RRGGBB" hex string to the closest basic color family name
    /// using HSB hue analysis. Falls back to "Custom Color" for invalid input.
    static func colorFamilyName(hex: String) -> String {
        guard let color = Color(hexString: hex) else { return "Custom Color" }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0
        UIColor(color).getHue(&h, saturation: &s, brightness: &b, alpha: nil)

        // Achromatic: low saturation or extreme brightness
        if s < 0.15 {
            if b < 0.25 { return "Black" }
            if b > 0.82 { return "White" }
            return "Gray"
        }

        switch h {
        case 0..<0.04, 0.95...1.0: return "Red"
        case 0.04..<0.09:          return "Orange"
        case 0.09..<0.17:          return "Yellow"
        case 0.17..<0.46:          return "Green"
        case 0.46..<0.55:          return "Teal"
        case 0.55..<0.70:          return "Blue"
        case 0.70..<0.80:          return "Purple"
        default:                    return "Pink"
        }
    }
}
