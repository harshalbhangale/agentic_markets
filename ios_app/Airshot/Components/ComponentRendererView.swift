import SwiftUI

struct ComponentRendererView: View {
    let components: [ActionComponent]
    @Environment(\.openURL) private var openURL
    @State private var checkedItems: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            ForEach(components) { component in
                componentView(for: component)
            }
        }
    }

    // MARK: - Component Router

    @ViewBuilder
    private func componentView(for component: ActionComponent) -> some View {
        switch component {
        case .header(let data):
            headerView(data)
        case .text(let data):
            textView(data)
        case .checklist(let data):
            checklistView(data)
        case .dataCard(let data):
            dataCardView(data)
        case .linkButton(let data):
            linkButtonView(data)
        case .actionButton(let data):
            actionButtonView(data)
        case .tip(let data):
            tipView(data)
        case .divider:
            dividerView()
        case .comparisonTable(let data):
            comparisonTableView(data)
        case .mapLink(let data):
            mapLinkView(data)
        case .priceChart(let data):
            PriceChartView(data: data)
        case .imageCarousel(let data):
            ImageCarouselView(data: data)
        case .progressGauge(let data):
            ProgressGaugeView(data: data)
        case .timeline(let data):
            TimelineComponentView(data: data)
        case .numberInput, .textInput, .selectInput:
            EmptyView() // Input components rendered separately in inputRequestView
        }
    }

    // MARK: - Component Views

    private func headerView(_ data: ActionComponent.HeaderData) -> some View {
        HStack(spacing: AppSpacing.sm) {
            if let icon = data.icon {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(AppColors.accentPrimary)
            }
            Text(data.text)
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(AppColors.textPrimary)
        }
        .padding(.top, AppSpacing.xs)
    }

    private func textView(_ data: ActionComponent.TextData) -> some View {
        Group {
            switch data.style {
            case "caption":
                Text(data.text)
                    .font(AppTypography.caption)
                    .foregroundColor(AppColors.textSecondary)
            case "bold":
                Text(data.text)
                    .font(AppTypography.body.weight(.semibold))
                    .foregroundColor(AppColors.textPrimary)
            default:
                Text(data.text)
                    .font(AppTypography.body)
                    .foregroundColor(AppColors.textPrimary)
            }
        }
    }

    private func checklistView(_ data: ActionComponent.ChecklistData) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(data.items) { item in
                HStack(spacing: AppSpacing.md) {
                    Button {
                        withAnimation(.spring(response: 0.2)) {
                            if checkedItems.contains(item.label) {
                                checkedItems.remove(item.label)
                            } else {
                                checkedItems.insert(item.label)
                            }
                        }
                    } label: {
                        Image(systemName: checkedItems.contains(item.label) ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 20))
                            .foregroundColor(checkedItems.contains(item.label) ? AppColors.success : AppColors.textTertiary)
                    }
                    .buttonStyle(.plain)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.label)
                            .font(AppTypography.body)
                            .foregroundColor(checkedItems.contains(item.label) ? AppColors.textTertiary : AppColors.textPrimary)
                            .strikethrough(checkedItems.contains(item.label))
                        if let subtitle = item.subtitle {
                            Text(subtitle)
                                .font(AppTypography.caption)
                                .foregroundColor(AppColors.textTertiary)
                        }
                    }

                    Spacer()
                }
                .padding(.vertical, AppSpacing.sm)
                .padding(.horizontal, AppSpacing.cardPadding)

                if item.id != data.items.last?.id {
                    Divider()
                        .padding(.leading, 44)
                }
            }
        }
        .background(
            RoundedRectangle(cornerRadius: AppSpacing.smallCornerRadius)
                .fill(AppColors.backgroundSecondary)
        )
        .overlay(
            RoundedRectangle(cornerRadius: AppSpacing.smallCornerRadius)
                .stroke(AppColors.separator.opacity(0.35), lineWidth: 0.5)
        )
    }

    private func dataCardView(_ data: ActionComponent.DataCardData) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text(data.title)
                .font(AppTypography.caption.weight(.semibold))
                .foregroundColor(AppColors.textSecondary)
                .textCase(.uppercase)

            VStack(spacing: 0) {
                ForEach(data.rows) { row in
                    HStack {
                        if let icon = row.icon {
                            Image(systemName: icon)
                                .font(.system(size: 13))
                                .foregroundColor(AppColors.accentPrimary)
                                .frame(width: 18)
                        }
                        Text(row.label)
                            .font(AppTypography.body)
                            .foregroundColor(AppColors.textSecondary)
                        Spacer()
                        Text(row.value)
                            .font(AppTypography.body.weight(.medium))
                            .foregroundColor(AppColors.textPrimary)
                    }
                    .padding(.vertical, AppSpacing.sm)
                    .padding(.horizontal, AppSpacing.cardPadding)

                    if row.id != data.rows.last?.id {
                        Divider()
                    }
                }
            }
            .background(
                RoundedRectangle(cornerRadius: AppSpacing.smallCornerRadius)
                    .fill(AppColors.backgroundSecondary)
            )
            .overlay(
                RoundedRectangle(cornerRadius: AppSpacing.smallCornerRadius)
                    .stroke(AppColors.separator.opacity(0.35), lineWidth: 0.5)
            )
        }
    }

    private func linkButtonView(_ data: ActionComponent.LinkButtonData) -> some View {
        Button {
            if let url = URL(string: data.url) {
                openURL(url)
            }
        } label: {
            HStack {
                Image(systemName: data.icon ?? "arrow.up.right.square")
                    .font(.system(size: 15, weight: .semibold))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(AppColors.accentPrimary)
                    .frame(width: 18)
                Text(data.text)
                    .font(AppTypography.body.weight(.medium))
                    .foregroundColor(AppColors.textPrimary)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(AppColors.textTertiary)
            }
            .padding(AppSpacing.cardPadding)
            .background(
                RoundedRectangle(cornerRadius: AppSpacing.smallCornerRadius)
                    .fill(AppColors.backgroundSecondary)
            )
            .overlay(
                RoundedRectangle(cornerRadius: AppSpacing.smallCornerRadius)
                    .stroke(AppColors.separator.opacity(0.35), lineWidth: 0.5)
            )
        }
        .buttonStyle(ActionResultButtonStyle())
    }

    private func actionButtonView(_ data: ActionComponent.ActionButtonData) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            handleActionButton(data)
        } label: {
            HStack(spacing: AppSpacing.sm) {
                Image(systemName: data.icon ?? "sparkles")
                    .font(.system(size: 15, weight: .semibold))
                Text(data.text)
                    .font(AppTypography.body.weight(.semibold))
            }
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .padding(AppSpacing.cardPadding)
            .background(
                RoundedRectangle(cornerRadius: AppSpacing.smallCornerRadius)
                    .fill(AppColors.accentGradient)
            )
        }
        .buttonStyle(ActionResultButtonStyle())
    }

    private func tipView(_ data: ActionComponent.TipData) -> some View {
        HStack(alignment: .top, spacing: AppSpacing.md) {
            Image(systemName: data.icon ?? "lightbulb.fill")
                .font(.system(size: 15))
                .foregroundColor(AppColors.warning)
            Text(data.text)
                .font(AppTypography.body)
                .foregroundColor(AppColors.textSecondary)
        }
        .padding(AppSpacing.cardPadding)
        .background(
            RoundedRectangle(cornerRadius: AppSpacing.smallCornerRadius)
                .fill(AppColors.warning.opacity(0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: AppSpacing.smallCornerRadius)
                .stroke(AppColors.warning.opacity(0.2), lineWidth: 0.5)
        )
    }

    private func dividerView() -> some View {
        Rectangle()
            .fill(AppColors.separator)
            .frame(height: 0.5)
            .padding(.vertical, AppSpacing.xs)
    }

    private func comparisonTableView(_ data: ActionComponent.ComparisonTableData) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header row
            HStack(spacing: 0) {
                ForEach(data.headers, id: \.self) { header in
                    Text(header)
                        .font(AppTypography.caption.weight(.semibold))
                        .foregroundColor(AppColors.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, AppSpacing.sm)
                        .padding(.horizontal, AppSpacing.sm)
                }
            }
            .background(AppColors.backgroundTertiary)

            // Data rows
            ForEach(Array(data.rows.enumerated()), id: \.offset) { index, row in
                HStack(spacing: 0) {
                    ForEach(Array(row.enumerated()), id: \.offset) { colIndex, cell in
                        Text(cell)
                            .font(colIndex == 0 ? AppTypography.body.weight(.medium) : AppTypography.body)
                            .foregroundColor(colIndex == 0 ? AppColors.textPrimary : AppColors.textSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, AppSpacing.sm)
                            .padding(.horizontal, AppSpacing.sm)
                    }
                }

                if index < data.rows.count - 1 {
                    Divider()
                }
            }
        }
        .background(
            RoundedRectangle(cornerRadius: AppSpacing.smallCornerRadius)
                .fill(AppColors.backgroundSecondary)
        )
        .clipShape(RoundedRectangle(cornerRadius: AppSpacing.smallCornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: AppSpacing.smallCornerRadius)
                .stroke(AppColors.separator.opacity(0.35), lineWidth: 0.5)
        )
    }

    private func mapLinkView(_ data: ActionComponent.MapLinkData) -> some View {
        Button {
            let query = data.address.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
            if let url = URL(string: "maps://?q=\(query)") {
                openURL(url)
            }
        } label: {
            HStack(spacing: AppSpacing.md) {
                Image(systemName: "map.fill")
                    .font(.system(size: 18))
                    .foregroundColor(AppColors.accentPrimary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(data.label ?? "Get Directions")
                        .font(AppTypography.body.weight(.medium))
                        .foregroundColor(AppColors.textPrimary)
                    Text(data.address)
                        .font(AppTypography.caption)
                        .foregroundColor(AppColors.textSecondary)
                        .lineLimit(2)
                }
                Spacer()
                Image(systemName: "arrow.up.right.square")
                    .font(.system(size: 14))
                    .foregroundColor(AppColors.accentPrimary)
            }
            .padding(AppSpacing.cardPadding)
            .background(
                RoundedRectangle(cornerRadius: AppSpacing.smallCornerRadius)
                    .fill(AppColors.backgroundSecondary)
            )
            .overlay(
                RoundedRectangle(cornerRadius: AppSpacing.smallCornerRadius)
                    .stroke(AppColors.separator.opacity(0.35), lineWidth: 0.5)
            )
        }
        .buttonStyle(ActionResultButtonStyle())
    }

    // MARK: - Action Button Handler

    private func handleActionButton(_ data: ActionComponent.ActionButtonData) {
        switch data.actionType {
        case "share":
            // Could integrate with share sheet
            break
        case "create_automation":
            // Could trigger automation creation
            break
        default:
            break
        }
    }
}

// MARK: - Button Style

struct ActionResultButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .opacity(configuration.isPressed ? 0.8 : 1.0)
            .animation(.easeInOut(duration: 0.15), value: configuration.isPressed)
    }
}
