import SwiftUI

struct CategoryBadge: View {
    let category: String
    @Environment(\.colorScheme) private var colorScheme

    private var tintColor: Color {
        AppColors.categoryColor(category)
    }

    private var bgOpacity: Double {
        colorScheme == .dark ? 0.15 : 0.10
    }

    var body: some View {
        Text(category.capitalized)
            .font(AppTypography.badge)
            .foregroundColor(tintColor)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(
                Capsule()
                    .fill(tintColor.opacity(bgOpacity))
            )
    }
}
