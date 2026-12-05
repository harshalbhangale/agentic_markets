import SwiftUI

struct CollectionsView: View {
    @StateObject private var viewModel = CollectionsViewModel()
    @ObservedObject var automationsViewModel: AutomationsViewModel
    @State private var showDigestSheet = false
    @State private var showSearch = false
    @State private var searchText = ""
    @State private var showSuggestion = true

    private let columns = [
        GridItem(.flexible(), spacing: AppSpacing.cardGap),
        GridItem(.flexible(), spacing: AppSpacing.cardGap),
    ]

    var body: some View {
        NavigationStack {
            ZStack {
                AppColors.background.ignoresSafeArea()

                if viewModel.collections.isEmpty && !viewModel.isLoading {
                    emptyState
                } else {
                    ScrollView {
                        VStack(spacing: AppSpacing.lg) {
                            // Search bar (expandable)
                            if showSearch {
                                searchBar
                                    .padding(.horizontal, AppSpacing.lg)
                                    .transition(.move(edge: .top).combined(with: .opacity))
                            }

                            // Weekly Digest card — always show when we have data
                            if !viewModel.collections.isEmpty && searchText.isEmpty {
                                WeeklyDigestCard(
                                    summary: viewModel.digestSummary,
                                    highlights: viewModel.digestHighlights,
                                    showDigestSheet: $showDigestSheet
                                )
                                .padding(.horizontal, AppSpacing.lg)
                                .transition(.opacity)
                            }

                            // AI Suggestion card
                            if showSuggestion && searchText.isEmpty,
                               let suggestion = viewModel.aiSuggestion {
                                AISuggestionCard(
                                    suggestion: suggestion,
                                    onAccept: {
                                        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                                            viewModel.acceptSuggestion(suggestion)
                                            showSuggestion = false
                                        }
                                    },
                                    onDismiss: {
                                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                                            showSuggestion = false
                                        }
                                    }
                                )
                                .padding(.horizontal, AppSpacing.lg)
                                .transition(.asymmetric(
                                    insertion: .scale(scale: 0.95).combined(with: .opacity),
                                    removal: .scale(scale: 0.9).combined(with: .opacity)
                                ))
                            }

                            // Smart Collections Grid
                            LazyVGrid(columns: columns, spacing: AppSpacing.cardGap) {
                                ForEach(filteredCollections) { collection in
                                    NavigationLink(value: collection) {
                                        SmartCollectionCard(
                                            collection: collection,
                                            screenshots: viewModel.screenshotsForCollection(collection),
                                            weeklyDelta: viewModel.weeklyDelta(for: collection)
                                        )
                                    }
                                    .buttonStyle(CardPressStyle())
                                }
                            }
                            .padding(.horizontal, AppSpacing.lg)
                            .padding(.bottom, AppSpacing.xxl)
                        }
                        .padding(.top, AppSpacing.md)
                    }
                }
            }
            .navigationTitle("Collections")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        withAnimation(.spring(response: 0.3)) {
                            showSearch.toggle()
                            if !showSearch { searchText = "" }
                        }
                    } label: {
                        Image(systemName: showSearch ? "xmark.circle.fill" : "magnifyingglass")
                            .foregroundColor(AppColors.textSecondary)
                    }
                }
            }
            .navigationDestination(for: ScreenshotCollection.self) { collection in
                CollectionDetailView(
                    collection: collection,
                    screenshots: viewModel.screenshotsForCollection(collection),
                    automationsViewModel: automationsViewModel
                )
            }
        }
        .task {
            await viewModel.loadCollections()
            await viewModel.generateDigest()
        }
        .sheet(isPresented: $showDigestSheet) {
            WeeklyDigestSheet(
                summary: viewModel.digestSummary,
                highlights: viewModel.digestHighlights
            )
        }
    }

    // MARK: - Filtered collections (for search)

    private var filteredCollections: [ScreenshotCollection] {
        guard !searchText.isEmpty else { return viewModel.collections }
        let query = searchText.lowercased()
        return viewModel.collections.filter {
            $0.name.lowercased().contains(query) ||
            ($0.category?.lowercased().contains(query) ?? false)
        }
    }

    // MARK: - Search Bar

    private var searchBar: some View {
        HStack(spacing: AppSpacing.sm) {
            Image(systemName: "magnifyingglass")
                .foregroundColor(AppColors.textTertiary)
            TextField("Search collections...", text: $searchText)
                .font(AppTypography.body)
                .foregroundColor(AppColors.textPrimary)
        }
        .padding(AppSpacing.md)
        .background(
            RoundedRectangle(cornerRadius: AppSpacing.smallCornerRadius)
                .fill(AppColors.backgroundSecondary)
        )
        .overlay(
            RoundedRectangle(cornerRadius: AppSpacing.smallCornerRadius)
                .stroke(AppColors.separator.opacity(0.35), lineWidth: 0.5)
        )
    }

    // MARK: - Empty State

    private var emptyState: some View {
        VStack(spacing: AppSpacing.lg) {
            ZStack {
                Circle()
                    .fill(AppColors.backgroundSecondary)
                    .frame(width: 80, height: 80)
                Image(systemName: "folder")
                    .font(.system(size: 32, weight: .thin))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(AppColors.accentPrimary)
            }
            Text("Smart collections appear\nautomatically as you save screenshots")
                .font(AppTypography.body)
                .foregroundColor(AppColors.textSecondary)
                .multilineTextAlignment(.center)
        }
    }
}

// MARK: - Smart Collection Card

struct SmartCollectionCard: View {
    let collection: ScreenshotCollection
    let screenshots: [Screenshot]
    let weeklyDelta: Int
    @Environment(\.colorScheme) private var colorScheme

    private var catColor: Color {
        AppColors.categoryColor(collection.category ?? "other")
    }

    private var sfIcon: String {
        switch (collection.category ?? "").lowercased() {
        case "product", "products": return "bag.fill"
        case "article", "articles": return "doc.text.fill"
        case "flight", "travel": return "airplane"
        case "recipe", "recipes": return "fork.knife"
        case "event", "events": return "ticket.fill"
        case "receipt", "finance": return "creditcard.fill"
        default: return "square.grid.2x2.fill"
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Thumbnail mosaic
            ZStack {
                catColor.opacity(colorScheme == .dark ? 0.15 : 0.08)

                if screenshots.isEmpty {
                    // Category icon fallback
                    Image(systemName: sfIcon)
                        .font(.system(size: 26, weight: .light))
                        .foregroundStyle(catColor.opacity(0.5))
                } else {
                    // Real screenshot thumbnails
                    GeometryReader { geo in
                        let thumbs = Array(screenshots.prefix(3))
                        let thumbWidth = (geo.size.width - CGFloat(thumbs.count - 1) * 2) / CGFloat(thumbs.count)
                        HStack(spacing: 2) {
                            ForEach(thumbs) { screenshot in
                                StorageImage(path: screenshot.imagePath, contentMode: .fill) {
                                    catColor.opacity(colorScheme == .dark ? 0.2 : 0.1)
                                }
                                .aspectRatio(contentMode: .fill)
                                .frame(width: thumbWidth, height: geo.size.height)
                                .clipped()
                            }
                        }
                    }
                }
            }
            .frame(height: 90)
            .clipShape(
                UnevenRoundedRectangle(
                    topLeadingRadius: AppSpacing.cornerRadius,
                    bottomLeadingRadius: 0,
                    bottomTrailingRadius: 0,
                    topTrailingRadius: AppSpacing.cornerRadius
                )
            )

            // Info bar
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(collection.name)
                        .font(AppTypography.subheadline.weight(.semibold))
                        .foregroundColor(AppColors.textPrimary)
                        .lineLimit(1)

                    HStack(spacing: 4) {
                        let count = screenshots.isEmpty ? (collection.itemCount ?? 0) : screenshots.count
                        Text("\(count) items")
                            .font(AppTypography.caption)
                            .foregroundColor(AppColors.textSecondary)

                        if weeklyDelta > 0 {
                            Text("+\(weeklyDelta)")
                                .font(AppTypography.caption2.weight(.semibold))
                                .foregroundColor(AppColors.success)
                        }
                    }
                }
                Spacer()
                Image(systemName: sfIcon)
                    .font(.system(size: 14, weight: .medium))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundColor(catColor.opacity(0.6))
            }
            .padding(.horizontal, AppSpacing.cardPadding)
            .padding(.vertical, 10)
        }
        .background(
            RoundedRectangle(cornerRadius: AppSpacing.cornerRadius)
                .fill(AppColors.cardBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: AppSpacing.cornerRadius)
                .stroke(
                    AppColors.separator.opacity(colorScheme == .dark ? 0.35 : 0.2),
                    lineWidth: 0.5
                )
        )
        .clipShape(RoundedRectangle(cornerRadius: AppSpacing.cornerRadius))
        .shadow(
            color: colorScheme == .dark ? .clear : .black.opacity(0.06),
            radius: 6, y: 2
        )
    }
}

// MARK: - Card Press Style

private struct CardPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: configuration.isPressed)
    }
}
