import SwiftUI

struct DemoThumbnail: View {
    let path: String

    private var config: ThumbnailConfig {
        if path.contains("processing") {
            return ThumbnailConfig(
                colors: [Color(hex: "1A1A24"), Color(hex: "242435")],
                icon: "arrow.triangle.2.circlepath",
                isProcessing: true
            )
        } else if path.contains("product-1") {
            return ThumbnailConfig(
                colors: [Color(hex: "7C5CFC"), Color(hex: "5B3CC4")],
                icon: "shoe.fill",
                subtitle: "$129.99"
            )
        } else if path.contains("product-2") {
            return ThumbnailConfig(
                colors: [Color(hex: "8B5CF6"), Color(hex: "6D28D9")],
                icon: "airpods.gen3",
                subtitle: "$249.00"
            )
        } else if path.contains("flight") {
            return ThumbnailConfig(
                colors: [Color(hex: "06B6D4"), Color(hex: "0891B2")],
                icon: "airplane.departure",
                subtitle: "LHR → MUC"
            )
        } else if path.contains("article-1") {
            return ThumbnailConfig(
                colors: [Color(hex: "3B82F6"), Color(hex: "2563EB")],
                icon: "doc.text.fill",
                subtitle: "React"
            )
        } else if path.contains("article-2") {
            return ThumbnailConfig(
                colors: [Color(hex: "2563EB"), Color(hex: "1D4ED8")],
                icon: "chevron.left.forwardslash.chevron.right",
                subtitle: "TypeScript"
            )
        } else if path.contains("article-3") {
            return ThumbnailConfig(
                colors: [Color(hex: "4F46E5"), Color(hex: "3730A3")],
                icon: "puzzlepiece.fill",
                subtitle: "Patterns"
            )
        } else if path.contains("recipe") {
            return ThumbnailConfig(
                colors: [Color(hex: "F59E0B"), Color(hex: "D97706")],
                icon: "fork.knife",
                subtitle: "Carbonara"
            )
        } else if path.contains("event") {
            return ThumbnailConfig(
                colors: [Color(hex: "F97316"), Color(hex: "EA580C")],
                icon: "music.note",
                subtitle: "Mar 15"
            )
        } else if path.contains("receipt") {
            return ThumbnailConfig(
                colors: [Color(hex: "10B981"), Color(hex: "059669")],
                icon: "receipt",
                subtitle: "£12.45"
            )
        } else {
            return ThumbnailConfig(
                colors: [Color(hex: "6B7280"), Color(hex: "4B5563")],
                icon: "photo"
            )
        }
    }

    var body: some View {
        let cfg = config

        ZStack {
            // Gradient background
            LinearGradient(
                colors: cfg.colors,
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            // Subtle pattern overlay
            VStack {
                Spacer()
                HStack {
                    Spacer()
                    Circle()
                        .fill(.white.opacity(0.05))
                        .frame(width: 120, height: 120)
                        .offset(x: 30, y: 30)
                }
            }

            // Icon + subtitle
            VStack(spacing: 8) {
                Image(systemName: cfg.icon)
                    .font(.system(size: 36, weight: .light))
                    .foregroundColor(.white.opacity(0.9))

                if let subtitle = cfg.subtitle {
                    Text(subtitle)
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundColor(.white.opacity(0.7))
                }
            }

            // Processing shimmer overlay
            if cfg.isProcessing {
                ShimmerView()
                    .opacity(0.5)
            }
        }
        .aspectRatio(3.0/4.0, contentMode: .fit)
        .frame(maxWidth: .infinity)
    }
}

private struct ThumbnailConfig {
    let colors: [Color]
    let icon: String
    var subtitle: String? = nil
    var isProcessing: Bool = false
}
