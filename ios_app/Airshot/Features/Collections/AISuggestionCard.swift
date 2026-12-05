import SwiftUI

struct AISuggestionCard: View {
    let suggestion: DemoDataProvider.AISuggestion
    let onAccept: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .font(.system(size: 14))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(AppColors.accentPrimary)
                Text("AI Suggestion")
                    .font(AppTypography.caption)
                    .foregroundColor(AppColors.accentPrimary)
                    .textCase(.uppercase)
            }

            Text(suggestion.name)
                .font(AppTypography.cardTitle)
                .foregroundColor(AppColors.textPrimary)

            Text(suggestion.reason)
                .font(AppTypography.body)
                .foregroundColor(AppColors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: AppSpacing.md) {
                Button(action: onAccept) {
                    Text("Accept")
                        .font(AppTypography.button)
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(
                            RoundedRectangle(cornerRadius: AppSpacing.badgeCornerRadius)
                                .fill(AppColors.accentPrimary)
                        )
                }
                .buttonStyle(.plain)

                Button(action: onDismiss) {
                    Text("Dismiss")
                        .font(AppTypography.button)
                        .foregroundColor(AppColors.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(
                            RoundedRectangle(cornerRadius: AppSpacing.badgeCornerRadius)
                                .fill(AppColors.backgroundSecondary)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(AppSpacing.cardPadding)
        .background(
            RoundedRectangle(cornerRadius: AppSpacing.cornerRadius)
                .fill(AppColors.cardBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: AppSpacing.cornerRadius)
                .stroke(AppColors.separator.opacity(0.35), lineWidth: 0.5)
        )
    }
}
