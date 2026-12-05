import SwiftUI

struct ScreenshotCard: View {
    let screenshot: Screenshot
    var onTap: () -> Void = {}
    @Environment(\.colorScheme) private var colorScheme

    private var isDemoImage: Bool {
        screenshot.imagePath.hasPrefix("demo://")
    }

    var body: some View {
        Button {
            let impact = UIImpactFeedbackGenerator(style: .light)
            impact.impactOccurred()
            onTap()
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                // Image
                cardImage
                    .clipShape(
                        UnevenRoundedRectangle(
                            topLeadingRadius: 16,
                            bottomLeadingRadius: 4,
                            bottomTrailingRadius: 4,
                            topTrailingRadius: 16
                        )
                    )

                // Info section
                infoSection
            }
        }
        .buttonStyle(CardButtonStyle())
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(AppColors.cardBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(
                    AppColors.separator.opacity(colorScheme == .dark ? 0.32 : 0.2),
                    lineWidth: 0.5
                )
        )
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(
            color: colorScheme == .dark ? .clear : .black.opacity(0.08),
            radius: 8, y: 3
        )
    }

    // MARK: - Card Image

    @ViewBuilder
    private var cardImage: some View {
        if screenshot.status == "failed" {
            failedImage
        } else if screenshot.status != "done" {
            processingImage
        } else if isDemoImage {
            DemoThumbnail(path: screenshot.imagePath)
                .frame(maxWidth: .infinity)
                .aspectRatio(3.0/4.0, contentMode: .fit)
        } else {
            StorageImage(path: screenshot.imagePath, contentMode: .fill) {
                imagePlaceholder
            }
            .frame(maxWidth: .infinity)
            .aspectRatio(3.0/4.0, contentMode: .fit)
            .clipped()
        }
    }

    // MARK: - Info Section

    private var infoSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center) {
                if let category = screenshot.category, screenshot.status == "done" {
                    CategoryBadge(category: category)
                }
                Spacer()
                Text(timeAgo(screenshot.createdAt ?? Date()))
                    .font(AppTypography.caption2)
                    .foregroundColor(AppColors.textTertiary)
            }

            if screenshot.status == "failed" {
                Text("Analysis failed")
                    .font(AppTypography.cardTitle)
                    .foregroundColor(AppColors.danger)
            } else if screenshot.status != "done" {
                HStack(spacing: 6) {
                    ProgressView()
                        .scaleEffect(0.7)
                        .tint(AppColors.accentPrimary)
                    Text("Analyzing...")
                        .font(AppTypography.cardTitle)
                        .foregroundColor(AppColors.textSecondary)
                }
            } else {
                Text(screenshot.title ?? "Screenshot")
                    .font(AppTypography.cardTitle)
                    .foregroundColor(AppColors.textPrimary)
                    .lineLimit(2)
            }

            if screenshot.status == "done", let data = screenshot.extractedData {
                let subtitle = extractSubtitle(data: data, category: screenshot.category)
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(AppTypography.caption)
                        .foregroundColor(AppColors.textSecondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.horizontal, AppSpacing.md)
        .padding(.top, 10)
        .padding(.bottom, AppSpacing.md)
    }

    // MARK: - Failed State

    private var failedImage: some View {
        ZStack {
            LinearGradient(
                colors: colorScheme == .dark
                    ? [Color.red.opacity(0.24), Color.red.opacity(0.14)]
                    : [Color.red.opacity(0.14), Color.red.opacity(0.08)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            VStack(spacing: 8) {
                ZStack {
                    Circle()
                        .fill(AppColors.danger.opacity(0.15))
                        .frame(width: 48, height: 48)
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundColor(AppColors.danger.opacity(0.7))
                }
                Text("Tap to retry")
                    .font(AppTypography.caption)
                    .foregroundColor(
                        colorScheme == .dark
                            ? .white.opacity(0.4)
                            : AppColors.danger.opacity(0.6)
                    )
            }
        }
        .frame(maxWidth: .infinity)
        .aspectRatio(3.0/4.0, contentMode: .fit)
    }

    // MARK: - Processing State

    private var processingImage: some View {
        ZStack {
            // Background — AI generated image or gradient fallback
            if let img = UIImage(named: "AnalyzingPlaceholder") {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
            } else {
                LinearGradient(
                    colors: [AppColors.backgroundSecondary, AppColors.backgroundTertiary],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }

            // Scan line animation
            ScanLineOverlay()

            // Centered icon
            VStack(spacing: 6) {
                Image(systemName: "sparkle.magnifyingglass")
                    .font(.system(size: 24, weight: .light))
                    .foregroundColor(.white.opacity(0.7))
                    .symbolEffect(.pulse, options: .repeating)
            }
        }
        .frame(maxWidth: .infinity)
        .aspectRatio(3.0/4.0, contentMode: .fit)
        .clipped()
    }

    private var imagePlaceholder: some View {
        ZStack {
            Rectangle()
                .fill(Color(.systemGray6))
            Image(systemName: "photo")
                .font(.system(size: 24, weight: .light))
                .foregroundColor(AppColors.textTertiary)
        }
        .aspectRatio(3.0/4.0, contentMode: .fit)
    }

    // MARK: - Helpers

    private func extractSubtitle(data: [String: AnyCodable]?, category: String?) -> String {
        guard let data else { return "" }
        switch category {
        case "product":
            let retailer = data["retailer"]?.stringValue ?? ""
            let price = data["price"]?.stringValue ?? data["current_price"]?.stringValue ?? ""
            return [retailer, formatPriceShort(price)].filter { !$0.isEmpty }.joined(separator: " · ")
        case "flight":
            let airline = data["airline"]?.stringValue ?? ""
            let route = [data["departure"]?.stringValue, data["arrival"]?.stringValue]
                .compactMap { $0 }
                .map { $0.components(separatedBy: " (").first ?? $0 }
                .joined(separator: " → ")
            return [airline, route].filter { !$0.isEmpty }.joined(separator: " · ")
        case "article":
            return data["publication"]?.stringValue ?? data["author"]?.stringValue ?? ""
        case "recipe":
            let cuisine = data["cuisine"]?.stringValue ?? ""
            let time = data["cook_time"]?.stringValue ?? ""
            return [cuisine, time].filter { !$0.isEmpty }.joined(separator: " · ")
        case "event":
            let venue = data["venue"]?.stringValue ?? ""
            let date = data["date"]?.stringValue ?? ""
            return [venue, date].filter { !$0.isEmpty }.joined(separator: " · ")
        case "receipt", "finance":
            let store = data["store"]?.stringValue ?? ""
            let total = data["total"]?.stringValue ?? ""
            return [store, total].filter { !$0.isEmpty }.joined(separator: " · ")
        default:
            return ""
        }
    }

    private func formatPriceShort(_ raw: String) -> String {
        if raw.isEmpty { return "" }
        let pattern = #"\$[\d,]+(?:\.\d{2})?"#
        if let regex = try? NSRegularExpression(pattern: pattern),
           let match = regex.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)),
           let range = Range(match.range, in: raw) {
            return String(raw[range])
        }
        if raw.count > 15 { return String(raw.prefix(12)) + "..." }
        return raw
    }

    private func timeAgo(_ date: Date) -> String {
        let interval = Date().timeIntervalSince(date)
        if interval < 60 { return "Just now" }
        if interval < 3600 {
            let mins = Int(interval / 60)
            return "\(mins) min. ago"
        }
        if interval < 86400 {
            let hours = Int(interval / 3600)
            return "\(hours)h ago"
        }
        let days = Int(interval / 86400)
        return "\(days)d ago"
    }
}

// MARK: - Card Button Style

private struct CardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

// MARK: - Scan Line Animation

private struct ScanLineOverlay: View {
    @State private var offset: CGFloat = -0.3

    var body: some View {
        GeometryReader { geo in
            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [
                            .clear,
                            Color(hex: "7C5CFC").opacity(0.3),
                            .white.opacity(0.15),
                            Color(hex: "7C5CFC").opacity(0.3),
                            .clear
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(height: 40)
                .offset(y: geo.size.height * offset)
                .blur(radius: 6)
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 2.0).repeatForever(autoreverses: true)) {
                offset = 1.1
            }
        }
    }
}
