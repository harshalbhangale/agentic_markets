import SwiftUI

struct AutomationsView: View {
    @ObservedObject var viewModel: AutomationsViewModel
    @State private var selectedTab = 0

    var body: some View {
        NavigationStack {
            ZStack {
                AppColors.background.ignoresSafeArea()

                VStack(spacing: 0) {
                    // Segmented filter
                    HStack(spacing: 0) {
                        FilterTab(title: "Active", isSelected: selectedTab == 0) {
                            withAnimation(.easeInOut(duration: 0.2)) { selectedTab = 0 }
                        }
                        FilterTab(title: "History", isSelected: selectedTab == 1) {
                            withAnimation(.easeInOut(duration: 0.2)) { selectedTab = 1 }
                        }
                    }
                    .padding(3)
                    .background(
                        RoundedRectangle(cornerRadius: 12)
                            .fill(AppColors.backgroundSecondary)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(AppColors.separator.opacity(0.35), lineWidth: 0.5)
                    )
                    .padding(.horizontal, AppSpacing.lg)
                    .padding(.vertical, AppSpacing.md)

                    if filteredAutomations.isEmpty && !viewModel.isLoading {
                        Spacer()
                        emptyState
                        Spacer()
                    } else {
                        ScrollView {
                            LazyVStack(spacing: AppSpacing.md) {
                                ForEach(filteredAutomations) { automation in
                                    NavigationLink(destination: AutomationDetailView(automation: automation)) {
                                        AutomationCard(automation: automation) {
                                            Task { await viewModel.toggleAutomation(automation) }
                                        }
                                    }
                                    .buttonStyle(.plain)
                                    .padding(.horizontal, AppSpacing.lg)
                                }
                            }
                            .padding(.top, AppSpacing.sm)
                            .padding(.bottom, AppSpacing.xxl)
                        }
                    }
                }
            }
            .navigationTitle("Automations")
        }
        .task {
            // Initial load, then poll every 20s. SwiftUI cancels this task on disappear,
            // which stops the polling loop.
            await viewModel.loadAutomations()
            await viewModel.pollWhileVisible()
        }
    }

    private var emptyState: some View {
        VStack(spacing: AppSpacing.lg) {
            ZStack {
                Circle()
                    .fill(AppColors.backgroundSecondary)
                    .frame(width: 80, height: 80)
                Image(systemName: "bolt.circle")
                    .font(.system(size: 32, weight: .thin))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(AppColors.accentPrimary)
            }
            VStack(spacing: AppSpacing.sm) {
                Text("No automations yet")
                    .font(AppTypography.cardTitle)
                    .foregroundColor(AppColors.textPrimary)
                Text("Tap an action on any screenshot\nto create one.")
                    .font(AppTypography.body)
                    .foregroundColor(AppColors.textSecondary)
                    .multilineTextAlignment(.center)
            }
        }
    }

    private var filteredAutomations: [Automation] {
        if selectedTab == 0 {
            return viewModel.automations.filter { $0.status == "active" }
        } else {
            return viewModel.automations.filter {
                $0.status == "triggered" || $0.status == "completed" || $0.status == "paused"
            }
        }
    }
}

// MARK: - Filter Tab

private struct FilterTab: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(AppTypography.subheadline.weight(isSelected ? .semibold : .regular))
                .foregroundColor(isSelected ? AppColors.accentPrimary : AppColors.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(
                    Group {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 10)
                                .fill(AppColors.accentPrimary.opacity(0.14))
                        }
                    }
                )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Automation Card

struct AutomationCard: View {
    let automation: Automation
    let onToggle: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            // Header: thumbnail + name + toggle
            HStack(spacing: AppSpacing.md) {
                // Screenshot thumbnail
                thumbnailView
                    .frame(width: 56, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 12))

                VStack(alignment: .leading, spacing: 4) {
                    Text(productName)
                        .font(AppTypography.cardTitle)
                        .foregroundColor(AppColors.textPrimary)
                        .lineLimit(2)

                    if let retailer = automation.config?["retailer"]?.stringValue,
                       retailer != "Unknown" {
                        Text(retailer)
                            .font(AppTypography.caption)
                            .foregroundColor(AppColors.textSecondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                toggleButton
            }

            // Type badge
            typeBadge

            // Details section (price, target, etc.)
            detailsSection

            // Status footer
            statusFooter
        }
        .padding(AppSpacing.lg)
        .background(
            RoundedRectangle(cornerRadius: 20)
                .fill(AppColors.cardBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20)
                .stroke(
                    AppColors.separator.opacity(colorScheme == .dark ? 0.35 : 0.2),
                    lineWidth: 0.5
                )
        )
        .shadow(
            color: colorScheme == .dark ? .clear : .black.opacity(0.08),
            radius: 8, y: 3
        )
    }

    // MARK: - Thumbnail

    @ViewBuilder
    private var thumbnailView: some View {
        if let imagePath = automation.config?["image_path"]?.stringValue,
           !imagePath.isEmpty {
            StorageImage(path: imagePath, contentMode: .fill) {
                thumbnailPlaceholder
            }
            .aspectRatio(contentMode: .fill)
        } else {
            thumbnailPlaceholder
        }
    }

    private var thumbnailPlaceholder: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12)
                .fill(
                    LinearGradient(
                        colors: gradientForType(automation.type),
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            Image(systemName: systemIconForType(automation.type))
                .font(.system(size: 22, weight: .medium))
                .foregroundColor(.white.opacity(0.9))
        }
    }

    // MARK: - Toggle Button

    @ViewBuilder
    private var toggleButton: some View {
        if automation.status == "triggered" {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 28))
                .foregroundColor(AppColors.success)
        } else if automation.status == "completed" {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 28))
                .foregroundColor(AppColors.textTertiary)
        } else {
            Button {
                let impact = UIImpactFeedbackGenerator(style: .medium)
                impact.impactOccurred()
                withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                    onToggle()
                }
            } label: {
                ZStack {
                    Circle()
                        .fill(automation.status == "active"
                              ? AppColors.accentPrimary.opacity(0.1)
                              : AppColors.success.opacity(0.1))
                        .frame(width: 36, height: 36)
                    Image(systemName: automation.status == "active"
                          ? "pause.fill" : "play.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(automation.status == "active"
                                         ? AppColors.accentPrimary
                                         : AppColors.success)
                }
            }
        }
    }

    // MARK: - Type Badge

    private var typeBadge: some View {
        HStack(spacing: 6) {
            Image(systemName: systemIconForType(automation.type))
                .font(.system(size: 11, weight: .semibold))
            Text(labelForType(automation.type))
                .font(AppTypography.caption.weight(.semibold))
        }
        .foregroundColor(colorForType(automation.type))
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(
            Capsule()
                .fill(colorForType(automation.type).opacity(
                    colorScheme == .dark ? 0.15 : 0.08
                ))
        )
    }

    // MARK: - Details Section

    @ViewBuilder
    private var detailsSection: some View {
        if automation.type == "price_watch" {
            priceWatchDetails
        } else if automation.type == "restock" {
            restockDetails
        } else if automation.type == "flight_status" {
            flightDetails
        }

        // Trigger result (when automation has fired)
        if automation.status == "triggered", let triggerData = automation.triggerData {
            triggerResultView(triggerData)
        }
    }

    private var priceWatchDetails: some View {
        HStack(spacing: 0) {
            // Price
            detailChip(
                icon: "tag.fill",
                label: formatPrice(automation.config?["current_price"]?.stringValue)
            )

            Spacer(minLength: AppSpacing.sm)

            // Target
            detailChip(
                icon: "target",
                label: formatTarget(automation.config?["target"]?.stringValue)
            )
        }
    }

    private var restockDetails: some View {
        detailChip(
            icon: "bell.badge.fill",
            label: "Notify when back in stock"
        )
    }

    private var flightDetails: some View {
        HStack(spacing: AppSpacing.sm) {
            if let departure = automation.config?["departure"]?.stringValue {
                detailChip(icon: "airplane.departure", label: departure)
            }
            if let arrival = automation.config?["arrival"]?.stringValue {
                detailChip(icon: "airplane.arrival", label: arrival)
            }
            if let date = automation.config?["date"]?.stringValue {
                detailChip(icon: "calendar", label: date)
            }
        }
    }

    private func detailChip(icon: String, label: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 11))
                .foregroundColor(AppColors.textTertiary)
            Text(label)
                .font(AppTypography.caption)
                .foregroundColor(AppColors.textSecondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(AppColors.backgroundSecondary)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(AppColors.separator.opacity(0.35), lineWidth: 0.5)
        )
    }

    private func triggerResultView(_ triggerData: [String: AnyCodable]) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "sparkles")
                .font(.system(size: 12))
                .foregroundColor(AppColors.success)
            if let summary = triggerData["summary"]?.stringValue {
                Text(summary)
                    .font(AppTypography.caption.weight(.medium))
                    .foregroundColor(AppColors.success)
                    .lineLimit(2)
            } else if let drop = triggerData["drop_amount"]?.stringValue,
                      let newPrice = triggerData["new_price"]?.stringValue {
                Text("Dropped \(drop) → \(newPrice)")
                    .font(AppTypography.caption.weight(.medium))
                    .foregroundColor(AppColors.success)
            }
        }
        .padding(AppSpacing.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(AppColors.success.opacity(colorScheme == .dark ? 0.12 : 0.06))
        )
    }

    // MARK: - Status Footer

    private var statusFooter: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(statusColor)
                .frame(width: 6, height: 6)

            Text(statusText)
                .font(AppTypography.caption2)
                .foregroundColor(AppColors.textTertiary)

            if let lastChecked = automation.lastCheckedAt {
                Text("·")
                    .foregroundColor(AppColors.textTertiary)
                    .font(AppTypography.caption2)
                Text(timeAgo(lastChecked))
                    .font(AppTypography.caption2)
                    .foregroundColor(AppColors.textTertiary)
            }
        }
    }

    // MARK: - Computed Properties

    private var productName: String {
        automation.config?["product_name"]?.stringValue ?? "Automation"
    }

    private var statusColor: Color {
        switch automation.status {
        case "active": return AppColors.success
        case "triggered": return AppColors.success
        case "completed": return AppColors.textTertiary
        case "paused": return AppColors.warning
        default: return AppColors.textTertiary
        }
    }

    private var statusText: String {
        switch automation.status {
        case "active":
            return "Monitoring \(formatFrequency(automation.config?["check_frequency"]?.stringValue))"
        case "triggered": return "Triggered"
        case "completed": return "Completed"
        case "paused": return "Paused"
        default: return automation.status.capitalized
        }
    }

    // MARK: - Formatting Helpers

    private func formatPrice(_ raw: String?) -> String {
        guard let raw = raw else { return "Unknown" }
        // Extract dollar amounts from verbose AI text
        let pattern = #"\$[\d,]+(?:\.\d{2})?"#
        if let regex = try? NSRegularExpression(pattern: pattern),
           let match = regex.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)),
           let range = Range(match.range, in: raw) {
            let firstPrice = String(raw[range])
            // Check for a price range
            let remaining = raw[range.upperBound...]
            if let secondMatch = regex.firstMatch(
                in: String(remaining),
                range: NSRange(remaining.startIndex..., in: remaining)
            ),
               let secondRange = Range(secondMatch.range, in: remaining) {
                return "\(firstPrice)–\(remaining[secondRange])"
            }
            return firstPrice
        }
        // If no dollar sign, return truncated
        if raw.count > 25 {
            return String(raw.prefix(22)) + "..."
        }
        return raw
    }

    private func formatTarget(_ target: String?) -> String {
        switch target {
        case "any_drop": return "Any price drop"
        case let t? where t.hasPrefix("$"): return "Below \(t)"
        case let t?: return t.replacingOccurrences(of: "_", with: " ").capitalized
        default: return "Any price drop"
        }
    }

    private func formatFrequency(_ freq: String?) -> String {
        switch freq {
        case "hourly": return "hourly"
        case "every_6h": return "every 6h"
        case "daily": return "daily"
        case "weekly": return "weekly"
        default: return freq ?? "periodically"
        }
    }

    private func labelForType(_ type: String) -> String {
        switch type {
        case "price_watch": return "Price Alert"
        case "restock": return "Restock Alert"
        case "flight_status": return "Flight Tracker"
        case "add_calendar": return "Calendar"
        case "reminder": return "Reminder"
        case "save_note": return "Saved Note"
        default: return type.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    private func systemIconForType(_ type: String) -> String {
        switch type {
        case "price_watch": return "chart.line.downtrend.xyaxis"
        case "restock": return "bell.badge"
        case "flight_status": return "airplane"
        case "reminder": return "clock"
        case "save_note": return "note.text"
        default: return "bolt"
        }
    }

    private func colorForType(_ type: String) -> Color {
        switch type {
        case "price_watch": return Color(hex: "7C5CFC")
        case "restock": return Color(hex: "06B6D4")
        case "flight_status": return Color(hex: "F59E0B")
        case "reminder": return Color(hex: "F97316")
        default: return AppColors.accentPrimary
        }
    }

    private func gradientForType(_ type: String) -> [Color] {
        switch type {
        case "price_watch": return [Color(hex: "7C5CFC"), Color(hex: "5B3CC4")]
        case "restock": return [Color(hex: "06B6D4"), Color(hex: "0891B2")]
        case "flight_status": return [Color(hex: "F59E0B"), Color(hex: "D97706")]
        case "reminder": return [Color(hex: "F97316"), Color(hex: "EA580C")]
        default: return [Color(hex: "6B7280"), Color(hex: "4B5563")]
        }
    }

    private func timeAgo(_ date: Date) -> String {
        let interval = Date().timeIntervalSince(date)
        if interval < 60 { return "Just now" }
        if interval < 3600 {
            let mins = Int(interval / 60)
            return "\(mins)m ago"
        }
        if interval < 86400 {
            let hours = Int(interval / 3600)
            return "\(hours)h ago"
        }
        let days = Int(interval / 86400)
        return "\(days)d ago"
    }
}
