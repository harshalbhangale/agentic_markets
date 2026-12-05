import SwiftUI

struct CollectionInsightCard: View {
    let insight: DemoDataProvider.CollectionInsight

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            HStack(spacing: 6) {
                Image(systemName: insight.icon)
                    .font(.system(size: 12))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(AppColors.accentPrimary)
                Text(insight.title)
                    .font(AppTypography.caption)
                    .foregroundColor(AppColors.textSecondary)
            }

            Text(insight.value)
                .font(AppTypography.body.weight(.semibold))
                .foregroundColor(AppColors.textPrimary)
                .lineLimit(2)
        }
        .padding(AppSpacing.cardPadding)
        .frame(width: 160, alignment: .leading)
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
