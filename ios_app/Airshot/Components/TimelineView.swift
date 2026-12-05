import SwiftUI

struct TimelineComponentView: View {
    let data: ActionComponent.TimelineData

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(data.items.enumerated()), id: \.element.id) { index, item in
                HStack(alignment: .top, spacing: AppSpacing.md) {
                    VStack(spacing: 0) {
                        Circle()
                            .fill(item.highlighted == true ? AppColors.accentPrimary : AppColors.textTertiary)
                            .frame(width: 10, height: 10)
                            .padding(.top, 4)

                        if index < data.items.count - 1 {
                            Rectangle()
                                .fill(AppColors.separator.opacity(0.4))
                                .frame(width: 1.5)
                                .frame(maxHeight: .infinity)
                        }
                    }
                    .frame(width: 10)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            if let icon = item.icon {
                                Image(systemName: icon)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(item.highlighted == true ? AppColors.accentPrimary : AppColors.textTertiary)
                            }
                            Text(item.title)
                                .font(AppTypography.body.weight(item.highlighted == true ? .semibold : .regular))
                                .foregroundColor(AppColors.textPrimary)
                        }

                        if let subtitle = item.subtitle {
                            Text(subtitle)
                                .font(AppTypography.caption)
                                .foregroundColor(AppColors.textSecondary)
                        }

                        Text(item.date)
                            .font(AppTypography.caption2)
                            .foregroundColor(AppColors.textTertiary)
                    }
                    .padding(.bottom, index < data.items.count - 1 ? AppSpacing.lg : 0)
                }
            }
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
}
