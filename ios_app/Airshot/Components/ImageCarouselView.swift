import SwiftUI

struct ImageCarouselView: View {
    let data: ActionComponent.ImageCarouselData

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: AppSpacing.sm) {
                ForEach(Array(data.screenshotIds.enumerated()), id: \.offset) { index, screenshotId in
                    VStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: AppSpacing.badgeCornerRadius)
                            .fill(AppColors.backgroundTertiary)
                            .frame(width: 140, height: 100)
                            .overlay(
                                Image(systemName: "photo")
                                    .font(.system(size: 24))
                                    .foregroundColor(AppColors.textTertiary)
                            )

                        if let captions = data.captions, index < captions.count {
                            Text(captions[index])
                                .font(AppTypography.caption2)
                                .foregroundColor(AppColors.textSecondary)
                                .lineLimit(1)
                                .frame(width: 140)
                        }
                    }
                }
            }
            .padding(.horizontal, AppSpacing.cardPadding)
            .padding(.vertical, AppSpacing.sm)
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
