import SwiftUI

struct WeeklyDigestSheet: View {
    @Environment(\.dismiss) private var dismiss

    let summary: String
    let highlights: [DemoDataProvider.DigestHighlight]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: AppSpacing.xl) {
                    // Header
                    VStack(alignment: .leading, spacing: AppSpacing.sm) {
                        HStack(spacing: 6) {
                            Image(systemName: "sparkles")
                                .symbolRenderingMode(.hierarchical)
                                .foregroundStyle(AppColors.accentPrimary)
                            Text("Weekly Digest")
                                .font(AppTypography.title2)
                                .foregroundColor(AppColors.textPrimary)
                        }

                        let fmt = DateFormatter()
                        let _ = fmt.dateFormat = "MMM d, yyyy"
                        Text(fmt.string(from: Date()))
                            .font(AppTypography.body)
                            .foregroundColor(AppColors.textSecondary)
                    }

                    // Summary
                    if !summary.isEmpty {
                        Text(summary)
                            .font(AppTypography.body)
                            .foregroundColor(AppColors.textPrimary)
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

                    // Highlights
                    if !highlights.isEmpty {
                        VStack(alignment: .leading, spacing: AppSpacing.md) {
                            Text("Highlights")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundColor(AppColors.textPrimary)

                            ForEach(Array(highlights.enumerated()), id: \.offset) { _, highlight in
                                HStack(spacing: AppSpacing.sm) {
                                    Image(systemName: highlight.icon)
                                        .font(.system(size: 14))
                                        .symbolRenderingMode(.hierarchical)
                                        .foregroundStyle(AppColors.accentPrimary)
                                        .frame(width: 24)
                                    Text(highlight.text)
                                        .font(AppTypography.body)
                                        .foregroundColor(AppColors.textSecondary)
                                }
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
                .padding(AppSpacing.lg)
            }
            .background(AppColors.background)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }
                        .foregroundColor(AppColors.accentPrimary)
                }
            }
        }
    }
}
