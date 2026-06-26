import SwiftUI

/// Design tokens — mirrors apps/desktop/src/styles/global.css
enum VocaTheme {
    // MARK: - Accent colours (coral gradient from Tauri version)
    static let accent = Color(hex: "#FF5F6D")
    static let accentWarm = Color(hex: "#FFC371")

    // MARK: - Surfaces
    static let background = Color(hex: "#1a1a1e")   // dark bg
    static let surface = Color(hex: "#232328")       // card/popover bg
    static let surfaceElevated = Color(hex: "#2c2c32")

    // MARK: - Text
    static let textPrimary = Color(hex: "#f4f4f5")   // ~zinc-100
    static let textSecondary = Color(hex: "#a1a1aa")  // ~zinc-400
    static let textMuted = Color(hex: "#71717a")      // ~zinc-500

    // MARK: - Semantic
    static let error = Color(hex: "#ef4444")
    static let success = Color(hex: "#22c55e")
    static let warning = Color(hex: "#f59e0b")

    // MARK: - Spacing (8px grid)
    static let space1: CGFloat = 4
    static let space2: CGFloat = 8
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
}

extension Color {
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch hex.count {
        case 3:
            (a, r, g, b) = (255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6:
            (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8:
            (a, r, g, b) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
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
