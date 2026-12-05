import SwiftUI

struct WeeklyDigestCard: View {
    let summary: String
    let highlights: [DemoDataProvider.DigestHighlight]
    @Binding var showDigestSheet: Bool

    var body: some View {
        Button {
            showDigestSheet = true
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                // Title row
                HStack {
                    Image(systemName: "sparkles")
                        .font(.system(size: 13, weight: .medium))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(AppColors.accentPrimary)
                    Text("Weekly Digest")
                        .font(AppTypography.subheadline.weight(.semibold))
                        .foregroundColor(AppColors.textPrimary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(AppColors.textTertiary)
                }

                // Summary — compact
                if !summary.isEmpty {
                    Text(summary)
                        .font(AppTypography.caption)
                        .foregroundColor(AppColors.textSecondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }

                // Highlights as inline chips (max 3)
                if !highlights.isEmpty {
                    FlowLayout(spacing: 6) {
                        ForEach(Array(highlights.prefix(3).enumerated()), id: \.offset) { _, h in
                            HStack(spacing: 4) {
                                Image(systemName: h.icon)
                                    .font(.system(size: 10))
                                    .symbolRenderingMode(.hierarchical)
                                    .foregroundStyle(AppColors.accentPrimary)
                                Text(h.text)
                                    .font(AppTypography.caption2.weight(.medium))
                                    .foregroundColor(AppColors.textSecondary)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(
                                Capsule()
                                    .fill(AppColors.backgroundSecondary)
                            )
                        }
                    }
                }
            }
            .padding(AppSpacing.cardPadding)
        }
        .buttonStyle(.plain)
        .background(
            RoundedRectangle(cornerRadius: AppSpacing.cornerRadius)
                .fill(AppColors.cardBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: AppSpacing.cornerRadius)
                .stroke(AppColors.separator.opacity(0.35), lineWidth: 0.5)
        )
        .overlay(alignment: .leading) {
            UnevenRoundedRectangle(
                topLeadingRadius: AppSpacing.cornerRadius,
                bottomLeadingRadius: AppSpacing.cornerRadius,
                bottomTrailingRadius: 0,
                topTrailingRadius: 0
            )
            .fill(AppColors.accentPrimary)
            .frame(width: 3)
        }
        .clipShape(RoundedRectangle(cornerRadius: AppSpacing.cornerRadius))
    }
}

// MARK: - Flow Layout (wrapping horizontal)

private struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let result = layout(proposal: proposal, subviews: subviews)
        return result.size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = layout(proposal: proposal, subviews: subviews)
        for (index, subview) in subviews.enumerated() {
            subview.place(at: CGPoint(
                x: bounds.minX + result.positions[index].x,
                y: bounds.minY + result.positions[index].y
            ), proposal: .unspecified)
        }
    }

    private func layout(proposal: ProposedViewSize, subviews: Subviews) -> (size: CGSize, positions: [CGPoint]) {
        let maxWidth = proposal.width ?? .infinity
        var positions: [CGPoint] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > maxWidth && x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            positions.append(CGPoint(x: x, y: y))
            rowHeight = max(rowHeight, size.height)
            x += size.width + spacing
        }

        return (CGSize(width: maxWidth, height: y + rowHeight), positions)
    }
}
