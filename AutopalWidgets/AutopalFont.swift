import SwiftUI

/// Design type (UI_DESIGN-iOS §2): system font for UI text, **Archivo** for the verdict word and all numbers,
/// always with monospaced (tabular) digits. Files: `Fonts/Archivo-*.ttf` (SIL OFL, docs/design/brand/Archivo-OFL.txt),
/// listed under `UIAppFonts` in Info.plist. If the font is missing iOS falls back to the system font.
public enum AutopalFont {
    /// Verdict word / alert headline: Archivo 34 bold, scales with Dynamic Type like `.largeTitle`.
    public static var verdict: Font {
        .custom("Archivo-Bold", size: 34, relativeTo: .largeTitle).monospacedDigit()
    }

    /// Gauge values and other big numbers.
    public static func number(_ size: CGFloat, relativeTo style: Font.TextStyle = .title) -> Font {
        .custom("Archivo-Bold", size: size, relativeTo: style).monospacedDigit()
    }

    /// Values in rows (design num-md 17 / 600).
    public static var rowValue: Font {
        .custom("Archivo-SemiBold", size: 17, relativeTo: .body).monospacedDigit()
    }
}
