import SwiftUI

struct CollectionDetailView: View {
    let collection: ScreenshotCollection
    let screenshots: [Screenshot]
    @ObservedObject var automationsViewModel: AutomationsViewModel
    @Environment(\.colorScheme) private var colorScheme
    @State private var selectedFilter: String = "All"
    @State private var selectedScreenshot: Screenshot?

    private var filterOptions: [String] {
        var filters = ["All"]
        let apps = Set(screenshots.compactMap { $0.sourceApp })
        filters.append(contentsOf: apps.sorted())
        return filters
    }

    private var filteredScreenshots: [Screenshot] {
        if selectedFilter == "All" { return screenshots }
        return screenshots.filter { $0.sourceApp == selectedFilter }
    }

    private var dateRange: String {
        let dates = screenshots.compactMap { $0.createdAt }
        guard let first = dates.min(), let last = dates.max() else { return "" }
        let fmt = DateFormatter()
        fmt.dateFormat = "MMM d"
        if Calendar.current.isDate(first, inSameDayAs: last) {
            return fmt.string(from: first)
        }
        return "\(fmt.string(from: first)) — \(fmt.string(from: last))"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.lg) {
                // Header subtitle
                if !dateRange.isEmpty {
                    Text("\(screenshots.count) items · \(dateRange)")
                        .font(AppTypography.body)
                        .foregroundColor(AppColors.textSecondary)
                        .padding(.horizontal, AppSpacing.lg)
                }

                // Quick filters
                if filterOptions.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: AppSpacing.sm) {
                            ForEach(filterOptions, id: \.self) { filter in
                                FilterChip(
                                    label: filter,
                                    isSelected: selectedFilter == filter
                                ) {
                                    withAnimation(.spring(response: 0.3)) {
                                        selectedFilter = filter
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, AppSpacing.lg)
                    }
                }

                // Screenshot masonry grid
                MasonryGrid(
                    items: filteredScreenshots,
                    columns: 2,
                    spacing: AppSpacing.cardGap
                ) { screenshot in
                    ScreenshotCard(screenshot: screenshot) {
                        selectedScreenshot = screenshot
                    }
                }
                .padding(.horizontal, AppSpacing.lg)
                .padding(.bottom, AppSpacing.xxl)
            }
            .padding(.top, AppSpacing.md)
        }
        .background(AppColors.background)
        .navigationTitle(collection.name)
        .sheet(item: $selectedScreenshot) { screenshot in
            DetailSheet(screenshot: screenshot, automationsViewModel: automationsViewModel)
        }
    }
}

// MARK: - Filter Chip

private struct FilterChip: View {
    let label: String
    let isSelected: Bool
    let onTap: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: onTap) {
            Text(label)
                .font(AppTypography.subheadline.weight(isSelected ? .semibold : .regular))
                .foregroundColor(isSelected ? AppColors.accentPrimary : AppColors.textSecondary)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(
                    Capsule()
                        .fill(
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
}
