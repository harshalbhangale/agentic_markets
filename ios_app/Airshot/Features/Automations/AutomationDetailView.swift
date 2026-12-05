import SwiftUI
import Charts

struct AutomationDetailView: View {
    @StateObject var viewModel: AutomationDetailViewModel
    @State private var editedConfig: [String: AnyCodable]
    @State private var showSettings = false
    @State private var hasUnsavedChanges = false
    @State private var showDeleteConfirmation = false
    @State private var showSaveError = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    init(automation: Automation) {
        _viewModel = StateObject(wrappedValue: AutomationDetailViewModel(automation: automation))
        _editedConfig = State(initialValue: automation.config ?? [:])
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                // 1. Hero header
                heroHeader
                    .padding(.horizontal, AppSpacing.lg)
                    .padding(.top, AppSpacing.md)

                // 2. At-a-glance stats
                statsRow
                    .padding(.horizontal, AppSpacing.lg)
                    .padding(.top, AppSpacing.lg)

                // 3. Activity timeline
                activitySection
                    .padding(.horizontal, AppSpacing.lg)
                    .padding(.top, AppSpacing.xl)

                // 4. Expandable settings
                settingsSection
                    .padding(.horizontal, AppSpacing.lg)
                    .padding(.top, AppSpacing.xl)

                // 5. Footer actions
                footerActions
                    .padding(.horizontal, AppSpacing.lg)
                    .padding(.top, AppSpacing.xxl)
                    .padding(.bottom, AppSpacing.xxl)
            }
        }
        .background(AppColors.background.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text(labelForType(viewModel.automation.type))
                    .font(AppTypography.cardTitle)
                    .foregroundColor(AppColors.textPrimary)
            }
        }
        .task {
            await viewModel.loadChecks()
        }
        .alert("Delete Automation?", isPresented: $showDeleteConfirmation) {
            Button("Cancel", role: .cancel) { }
            Button("Delete", role: .destructive) {
                Task {
                    if await viewModel.deleteAutomation() {
                        dismiss()
                    }
                }
            }
        } message: {
            Text("This will stop all monitoring and remove the automation permanently.")
        }
        .alert("Save Failed", isPresented: $showSaveError) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(viewModel.errorMessage ?? "Failed to save changes")
        }
        .onChange(of: editedConfig) { _, _ in
            hasUnsavedChanges = editedConfig != viewModel.automation.config
        }
    }

    // MARK: - 1. Hero Header

    private var heroHeader: some View {
        VStack(spacing: AppSpacing.lg) {
            // Large thumbnail
            thumbnailView
                .frame(width: 100, height: 100)
                .clipShape(RoundedRectangle(cornerRadius: 24))
                .shadow(
                    color: colorScheme == .dark ? .clear : colorForType(viewModel.automation.type).opacity(0.2),
                    radius: 12, y: 4
                )

            // Product name
            VStack(spacing: AppSpacing.sm) {
                Text(productName)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(AppColors.textPrimary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)

                if let retailer = viewModel.automation.config?["retailer"]?.stringValue,
                   retailer != "Unknown" {
                    Text(retailer)
                        .font(AppTypography.caption)
                        .foregroundColor(AppColors.textSecondary)
                }
            }

            // Status toggle pill
            statusTogglePill
        }
        .frame(maxWidth: .infinity)
    }

    private var statusTogglePill: some View {
        Button {
            let impact = UIImpactFeedbackGenerator(style: .medium)
            impact.impactOccurred()
            Task { await viewModel.toggleStatus() }
        } label: {
            HStack(spacing: 6) {
                Circle()
                    .fill(isActive ? AppColors.success : AppColors.warning)
                    .frame(width: 8, height: 8)

                Text(isActive ? "Active" : "Paused")
                    .font(AppTypography.caption.weight(.semibold))
                    .foregroundColor(isActive ? AppColors.success : AppColors.warning)

                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundColor(isActive ? AppColors.success.opacity(0.6) : AppColors.warning.opacity(0.6))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(
                Capsule()
                    .fill(
                        (isActive ? AppColors.success : AppColors.warning)
                            .opacity(colorScheme == .dark ? 0.15 : 0.1)
                    )
            )
            .overlay(
                Capsule()
                    .stroke(
                        (isActive ? AppColors.success : AppColors.warning).opacity(0.2),
                        lineWidth: 0.5
                    )
            )
        }
        .disabled(viewModel.isLoading)
    }

    @ViewBuilder
    private var thumbnailView: some View {
        if let imagePath = viewModel.automation.config?["image_path"]?.stringValue,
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
            RoundedRectangle(cornerRadius: 24)
                .fill(
                    LinearGradient(
                        colors: gradientForType(viewModel.automation.type),
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            Image(systemName: systemIconForType(viewModel.automation.type))
                .font(.system(size: 36, weight: .medium))
                .foregroundColor(.white.opacity(0.9))
        }
    }

    // MARK: - 2. Stats Row

    private var statsRow: some View {
        HStack(spacing: AppSpacing.sm) {
            if viewModel.automation.type == "price_watch" {
                statChip(
                    icon: "tag.fill",
                    label: formatPrice(viewModel.automation.config?["current_price"]?.stringValue),
                    color: colorForType(viewModel.automation.type)
                )
                statChip(
                    icon: "target",
                    label: formatTarget(viewModel.automation.config?["target"]?.stringValue),
                    color: AppColors.textSecondary
                )
            } else if viewModel.automation.type == "restock" {
                statChip(
                    icon: "bell.badge.fill",
                    label: "Back in stock",
                    color: colorForType(viewModel.automation.type)
                )
            } else if viewModel.automation.type == "flight_status" {
                if let departure = viewModel.automation.config?["departure"]?.stringValue {
                    statChip(icon: "airplane.departure", label: departure, color: AppColors.textSecondary)
                }
                if let arrival = viewModel.automation.config?["arrival"]?.stringValue {
                    statChip(icon: "airplane.arrival", label: arrival, color: AppColors.textSecondary)
                }
            }

            statChip(
                icon: "clock",
                label: lastCheckLabel,
                color: AppColors.textSecondary
            )
        }
    }

    private func statChip(icon: String, label: String, color: Color) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(color.opacity(0.7))
            Text(label)
                .font(AppTypography.caption.weight(.medium))
                .foregroundColor(AppColors.textSecondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(AppColors.backgroundSecondary)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(AppColors.separator.opacity(0.3), lineWidth: 0.5)
        )
    }

    // MARK: - 3. Activity Timeline

    private var activitySection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            Text("Activity")
                .font(AppTypography.subheadline.weight(.semibold))
                .foregroundColor(AppColors.textSecondary)

            if let chartData = viewModel.priceChartData {
                PriceChartView(data: chartData)
                    .padding(.bottom, AppSpacing.sm)
            }

            if viewModel.isLoadingChecks {
                HStack(spacing: AppSpacing.sm) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Loading history...")
                        .font(AppTypography.caption)
                        .foregroundColor(AppColors.textTertiary)
                }
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, AppSpacing.lg)
            } else if viewModel.checks.isEmpty {
                emptyActivityView
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(viewModel.checks.prefix(5).enumerated()), id: \.element.id) { index, check in
                        timelineRow(check: check, isLast: index == min(4, viewModel.checks.count - 1))
                    }
                }
            }
        }
    }

    private var emptyActivityView: some View {
        HStack(spacing: AppSpacing.sm) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 16))
                .foregroundColor(AppColors.textTertiary)
            VStack(alignment: .leading, spacing: 2) {
                Text("No checks yet")
                    .font(AppTypography.caption.weight(.medium))
                    .foregroundColor(AppColors.textSecondary)
                Text("Monitoring runs \(formatFrequency(editedConfig["check_frequency"]?.stringValue))")
                    .font(AppTypography.caption2)
                    .foregroundColor(AppColors.textTertiary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(AppSpacing.md)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(AppColors.backgroundSecondary.opacity(0.6))
        )
    }

    private func timelineRow(check: AutomationCheck, isLast: Bool) -> some View {
        HStack(alignment: .top, spacing: AppSpacing.md) {
            // Timeline dot + line
            VStack(spacing: 0) {
                Circle()
                    .fill(check.triggered ? AppColors.success : AppColors.textTertiary.opacity(0.4))
                    .frame(width: 8, height: 8)
                    .padding(.top, 5)

                if !isLast {
                    Rectangle()
                        .fill(AppColors.separator.opacity(0.3))
                        .frame(width: 1)
                        .frame(maxHeight: .infinity)
                }
            }
            .frame(width: 8)

            // Content
            VStack(alignment: .leading, spacing: 2) {
                Text(checkSummary(check))
                    .font(AppTypography.caption.weight(check.triggered ? .semibold : .regular))
                    .foregroundColor(check.triggered ? AppColors.success : AppColors.textSecondary)

                Text(timeAgo(check.checkedAt))
                    .font(AppTypography.caption2)
                    .foregroundColor(AppColors.textTertiary)
            }
            .padding(.bottom, isLast ? 0 : AppSpacing.md)

            Spacer()
        }
    }

    private func checkSummary(_ check: AutomationCheck) -> String {
        if check.triggered {
            return check.result["summary"]?.stringValue ?? "Condition met!"
        }
        if let summary = check.result["summary"]?.stringValue {
            return summary
        }
        return "No changes detected"
    }

    // MARK: - 4. Settings Section

    private var settingsSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Disclosure header
            Button {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                    showSettings.toggle()
                }
            } label: {
                HStack {
                    Image(systemName: "gearshape")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(AppColors.textTertiary)
                    Text("Settings")
                        .font(AppTypography.subheadline.weight(.semibold))
                        .foregroundColor(AppColors.textSecondary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(AppColors.textTertiary)
                        .rotationEffect(.degrees(showSettings ? 90 : 0))
                }
                .padding(.vertical, AppSpacing.md)
            }
            .buttonStyle(.plain)

            if showSettings {
                VStack(spacing: AppSpacing.lg) {
                    Divider()
                        .background(AppColors.separator)

                    configurationEditor

                    // Save button — only when changes exist
                    if hasUnsavedChanges {
                        Button {
                            Task {
                                if await viewModel.updateAutomation(config: editedConfig) {
                                    hasUnsavedChanges = false
                                    let impact = UINotificationFeedbackGenerator()
                                    impact.notificationOccurred(.success)
                                } else {
                                    showSaveError = true
                                }
                            }
                        } label: {
                            HStack(spacing: AppSpacing.sm) {
                                if viewModel.isLoading {
                                    ProgressView()
                                        .controlSize(.small)
                                        .tint(.white)
                                } else {
                                    Text("Save Changes")
                                        .font(AppTypography.caption.weight(.semibold))
                                }
                            }
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(
                                RoundedRectangle(cornerRadius: 10)
                                    .fill(AppColors.accentPrimary)
                            )
                        }
                        .disabled(viewModel.isLoading)
                        .transition(.move(edge: .top).combined(with: .opacity))
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.horizontal, AppSpacing.cardPadding)
        .padding(.vertical, AppSpacing.xs)
        .glassBackground()
    }

    @ViewBuilder
    private var configurationEditor: some View {
        switch viewModel.automation.type {
        case "price_watch":
            PriceWatchConfigView(config: $editedConfig)
        case "restock":
            RestockConfigView(config: $editedConfig)
        case "flight_status":
            FlightStatusConfigView(config: $editedConfig)
        default:
            Text("No configuration available for this type.")
                .font(AppTypography.body)
                .foregroundColor(AppColors.textSecondary)
        }
    }

    // MARK: - 5. Footer Actions

    private var footerActions: some View {
        VStack(spacing: AppSpacing.lg) {
            // View Screenshot link
            if viewModel.automation.config?["image_path"]?.stringValue != nil {
                HStack(spacing: AppSpacing.sm) {
                    Image(systemName: "photo")
                        .font(.system(size: 13))
                        .foregroundColor(AppColors.textTertiary)
                    Text("View Original Screenshot")
                        .font(AppTypography.caption)
                        .foregroundColor(AppColors.textSecondary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(AppColors.textTertiary)
                }
                .padding(.vertical, AppSpacing.sm)
            }

            // Delete — subtle text button
            Button {
                showDeleteConfirmation = true
            } label: {
                Text("Delete Automation")
                    .font(AppTypography.caption)
                    .foregroundColor(AppColors.danger.opacity(0.8))
            }
            .disabled(viewModel.isLoading)
        }
    }

    // MARK: - Computed Properties

    private var productName: String {
        viewModel.automation.config?["product_name"]?.stringValue ?? "Automation"
    }

    private var isActive: Bool {
        viewModel.automation.status == "active"
    }

    private var lastCheckLabel: String {
        if let lastChecked = viewModel.automation.lastCheckedAt {
            return timeAgo(lastChecked)
        }
        return "Pending"
    }

    // MARK: - Helpers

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

    private func formatPrice(_ raw: String?) -> String {
        guard let raw = raw else { return "N/A" }
        let pattern = #"[\$\u00A3\u20AC][\d,]+(?:\.\d{2})?"#
        if let regex = try? NSRegularExpression(pattern: pattern),
           let match = regex.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)),
           let range = Range(match.range, in: raw) {
            return String(raw[range])
        }
        if raw.count > 15 {
            return String(raw.prefix(12)) + "..."
        }
        return raw
    }

    private func formatTarget(_ target: String?) -> String {
        switch target {
        case "any_drop": return "Any drop"
        case let t? where t.hasPrefix("$"): return "Below \(t)"
        case let t? where t.hasPrefix("\u{00A3}"): return "Below \(t)"
        case let t? where t.hasSuffix("%"): return "Drop \(t)"
        case let t?: return t.replacingOccurrences(of: "_", with: " ").capitalized
        default: return "Any drop"
        }
    }

    private func formatFrequency(_ freq: String?) -> String {
        switch freq {
        case "hourly": return "hourly"
        case "every_6h": return "every 6 hours"
        case "daily": return "daily"
        case "weekly": return "weekly"
        default: return freq ?? "periodically"
        }
    }

    private func timeAgo(_ date: Date) -> String {
        let interval = Date().timeIntervalSince(date)
        if interval < 60 { return "just now" }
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
