import SwiftUI

enum AppColors {
    // MARK: - Backgrounds (system semantic — auto light/dark)
    static let background = Color(UIColor.systemBackground)
    static let backgroundSecondary = Color(UIColor.secondarySystemBackground)
    static let backgroundTertiary = Color(UIColor.tertiarySystemBackground)
    static let cardBackground = Color(UIColor.secondarySystemGroupedBackground)

    // MARK: - Text (system semantic — auto light/dark)
    static let textPrimary = Color(UIColor.label)
    static let textSecondary = Color(UIColor.secondaryLabel)
    static let textTertiary = Color(UIColor.tertiaryLabel)

    // MARK: - Separator
    static let separator = Color(UIColor.separator)

    // MARK: - Accents (asset catalog — light/dark variants defined there)
    static let accentPrimary = Color("AccentPrimary")
    static let accentSecondary = Color("AccentSecondary")
    static let accentGradient = LinearGradient(
        colors: [Color("AccentPrimary"), Color("AccentSecondary")],
        startPoint: .leading,
        endPoint: .trailing
    )

    // MARK: - Status
    static let success = Color.green
    static let warning = Color.orange
    static let danger = Color.red

    // MARK: - Category Badge Colors
    static func categoryColor(_ category: String) -> Color {
        switch category.lowercased() {
        case "product", "products":
            return Color("AccentPrimary")
        case "article", "articles":
            return Color("AccentSecondary")
        case "travel", "flight", "hotel":
            return Color(hex: "06B6D4")
        case "recipe", "recipes":
            return Color(hex: "F59E0B")
        case "social":
            return Color(hex: "EC4899")
        case "event", "events":
            return Color(hex: "F97316")
        case "finance", "receipt":
            return Color(hex: "10B981")
        default:
            return Color(hex: "6B7280")
        }
    }
}

// MARK: - Hex Color Initializer

extension Color {
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch hex.count {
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
