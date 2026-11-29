import AppKit
import SwiftUI

/// Design tokens.
/// Colours are adaptive: NSColor dynamic providers resolve per appearance,
/// so the same token renders correctly in dark and light themes.
enum VocaTheme {
    // MARK: - Accent colours (sampled from the AppIcon gradient — keep in sync)
    static let accent = Color(hex: "#FF8A80")
    static let accentWarm = Color(hex: "#FFBD82")

    static let accentGradient = LinearGradient(
        colors: [accent, accentWarm],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    // MARK: - Surfaces (light / dark)
    // Semantic AppKit colours follow contrast and accessibility appearances,
    // and make SwiftUI controls sit naturally beside native macOS chrome.
    static let background = Color(nsColor: .windowBackgroundColor)
    static let contentBackground = Color(nsColor: .underPageBackgroundColor)
    static let surface = Color(nsColor: .controlBackgroundColor)
    static let surfaceElevated = Color(nsColor: .textBackgroundColor)
    static let border = Color(nsColor: .separatorColor).opacity(0.72)
    static let borderStrong = Color(nsColor: .separatorColor)

    // MARK: - Text (light / dark)
    static let textPrimary = Color(nsColor: .labelColor)
    static let textSecondary = Color(nsColor: .secondaryLabelColor)
    static let textMuted = Color(nsColor: .tertiaryLabelColor)

    // MARK: - Semantic (same in both themes)
    static let error = Color(hex: "#ef4444")
    static let success = Color(hex: "#22c55e")
    static let warning = Color(hex: "#f59e0b")
    static let info = Color(hex: "#3b82f6")

    /// User's macOS accent colour — for native controls (segmented pickers
    /// etc.) that must not carry the brand colour.
    static let systemAccent = Color(nsColor: .controlAccentColor)
    /// Recording indicator — semantic red, distinct from the brand accent.
    static let recording = Color(nsColor: .systemRed)
    /// Text and icons on accent-/recording-filled backgrounds.
    static let textOnAccent = Color.white

    // MARK: - Flow bar HUD (always dark — floats above arbitrary content)
    static let hudText = Color.white
    static let hudTextMuted = Color.white.opacity(0.85)
    static let hudIcon = Color.white.opacity(0.9)
    static let hudIconMuted = Color.white.opacity(0.55)
    static let hudHoverFill = Color.white.opacity(0.10)
    static let hudHoverFillFaint = Color.white.opacity(0.06)

    // MARK: - Typography scale
    static let fontDisplay = Font.system(size: 24, weight: .bold)
    static let fontTitle = Font.system(size: 16, weight: .semibold)
    static let fontBody = Font.system(size: 14)
    static let fontBodyMedium = Font.system(size: 14, weight: .medium)
    static let fontCaption = Font.system(size: 12)
    static let fontCaptionMedium = Font.system(size: 12, weight: .medium)
    static let fontMicro = Font.system(size: 12, weight: .medium)
    static let fontMono = Font.system(size: 12, weight: .medium, design: .monospaced)

    // MARK: - Spacing (8px grid)
    static let space1: CGFloat = 4
    static let space2: CGFloat = 8
    static let space3: CGFloat = 12
    static let space4: CGFloat = 16
    static let space6: CGFloat = 24
    static let space8: CGFloat = 32
    static let space12: CGFloat = 48
    static let space16: CGFloat = 64

    // MARK: - Radii
    static let radiusSM: CGFloat = 6
    static let radiusMD: CGFloat = 8
    static let radiusLG: CGFloat = 12
    static let radiusXL: CGFloat = 16
    static let cardShadow = Color.black.opacity(0.045)

    // MARK: - Motion
    static let motionQuick = 0.15
    static let motionStandard = 0.2

    // MARK: - Adaptive colour helper

    private static func adaptive(light: String, dark: String) -> Color {
        Color(
            nsColor: NSColor(name: nil) { appearance in
                let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                return NSColor(Color(hex: isDark ? dark : light))
            })
    }
}

// MARK: - Theme application

extension View {
    /// Applies the user-selected theme (auto follows the system).
    func vocaColorScheme(_ theme: AppTheme) -> some View {
        preferredColorScheme(theme.colorScheme)
    }

    /// Applies the user-selected interface language — overrides the
    /// environment locale so `Text` resolves against the String Catalog
    /// instantly, without relaunching the app.
    func vocaLocale(_ language: AppLanguage) -> some View {
        environment(\.locale, Locale(identifier: language.rawValue))
    }
}

extension Color {
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let a: UInt64
        let r: UInt64
        let g: UInt64
        let b: UInt64
        switch hex.count {
        case 3:
            (a, r, g, b) = (255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6:
            (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8:
            // #RRGGBBAA
            (a, r, g, b) = (int & 0xFF, int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF)
        default:
            (a, r, g, b) = (255, 0, 0, 0)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue: Double(b) / 255,
            opacity: Double(a) / 255
        )
    }
}
