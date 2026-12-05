import SwiftUI

struct FilterChips: View {
    @Binding var selected: String?
    let categories: [String]
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                // "All" chip is always first
                chipButton(label: "All", filterValue: nil)

                // Dynamic category chips
                ForEach(categories, id: \.self) { category in
                    chipButton(label: Self.displayName(for: category), filterValue: category)
                }
            }
            .padding(.horizontal, AppSpacing.lg)
        }
    }

    private func chipButton(label: String, filterValue: String?) -> some View {
        let isSelected = selected == filterValue

        return Button {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                selected = filterValue
            }
        } label: {
            Text(label)
                .font(AppTypography.subheadline.weight(isSelected ? .semibold : .regular))
                .foregroundColor(isSelected ? AppColors.accentPrimary : AppColors.textSecondary)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(
                    Capsule().fill(
                        isSelected
                        ? AnyShapeStyle(AppColors.accentPrimary.opacity(colorScheme == .dark ? 0.24 : 0.14))
                        : AnyShapeStyle(Color(.secondarySystemFill))
                    )
                )
                .overlay(
                    Capsule()
                        .stroke(
                            isSelected
                                ? AppColors.accentPrimary.opacity(0.35)
                                : AppColors.separator.opacity(0.35),
                            lineWidth: 0.5
                        )
                )
        }
        .buttonStyle(.plain)
    }

    static func displayName(for category: String) -> String {
        switch category {
        case "product": return "Products"
        case "article": return "Articles"
        case "flight": return "Travel"
        case "hotel": return "Hotels"
        case "recipe": return "Recipes"
        case "event": return "Events"
        case "receipt": return "Receipts"
        case "coupon": return "Coupons"
        case "social": return "Social"
        case "code": return "Code"
        case "map": return "Maps"
        case "contact": return "Contacts"
        case "conversation": return "Chats"
        default: return category.capitalized
        }
    }
}
