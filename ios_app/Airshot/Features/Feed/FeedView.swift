import SwiftUI

struct FeedView: View {
    @StateObject private var viewModel = FeedViewModel()
    @ObservedObject var automationsViewModel: AutomationsViewModel
    @EnvironmentObject private var screenshotMonitor: ScreenshotMonitor
    @State private var selectedScreenshot: Screenshot?
    @State private var cardsAppeared = false
    @State private var showSettings = false

    private let columnSpacing: CGFloat = 10

    var body: some View {
        NavigationStack {
            ZStack {
                AppColors.background.ignoresSafeArea()

                VStack(spacing: 0) {
                    // Search bar
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .foregroundColor(AppColors.textTertiary)
                            .font(.system(size: 14))

                        TextField("Search screenshots...", text: $viewModel.searchText)
                            .font(AppTypography.body)
                            .submitLabel(.search)
                            .onSubmit { Task { await viewModel.semanticSearch() } }

                        if viewModel.isSearching {
                            ProgressView()
                                .scaleEffect(0.7)
                                .tint(AppColors.accentPrimary)
                        } else if !viewModel.searchText.isEmpty {
                            Button { viewModel.clearSearch() } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundColor(AppColors.textTertiary)
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color(.systemGray6)))
                    .padding(.horizontal, AppSpacing.lg)

                    // Filter chips
                    FilterChips(selected: $viewModel.selectedCategory, categories: viewModel.availableCategories)
                        .padding(.vertical, AppSpacing.sm)

                    // Processing indicator
                    if screenshotMonitor.isProcessing {
                        processingBanner
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }

                    if let error = screenshotMonitor.errorMessage {
                        Text(error)
                            .font(.system(size: 13))
                            .foregroundColor(AppColors.danger)
                            .padding(.horizontal, AppSpacing.lg)
                            .padding(.vertical, AppSpacing.xs)
                    }

                    // Quick action banner for newly processed screenshot
                    if let qs = viewModel.quickActionScreenshot {
                        quickActionBanner(for: qs)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }

                    // Cross-screenshot insight card
                    if let insight = viewModel.insightCard, viewModel.selectedCategory == nil {
                        insightCardView(insight)
                            .transition(.move(edge: .top).combined(with: .opacity))
                            .padding(.horizontal, AppSpacing.lg)
                            .padding(.bottom, AppSpacing.sm)
                    }

                    // Screenshot feed
                    if viewModel.isLoading && viewModel.screenshots.isEmpty {
                        Spacer()
                        ProgressView()
                            .tint(AppColors.accentPrimary)
                            .scaleEffect(1.2)
                        Spacer()
                    } else if viewModel.screenshots.isEmpty {
                        Spacer()
                        emptyState
                        Spacer()
                    } else {
                        ScrollView {
                            MasonryGrid(
                                items: viewModel.screenshots,
                                spacing: columnSpacing
                            ) { screenshot, index in
                                ScreenshotCard(screenshot: screenshot) {
                                    if screenshot.status == "failed" {
                                        Task { await viewModel.retryScreenshot(screenshot) }
                                    } else {
                                        selectedScreenshot = screenshot
                                    }
                                }
                                .contextMenu {
                                    if screenshot.status == "done" {
                                        Button {
                                            let text = [screenshot.title, screenshot.summary, screenshot.sourceUrl]
                                                .compactMap { $0 }.joined(separator: "\n")
                                            let av = UIActivityViewController(activityItems: [text], applicationActivities: nil)
                                            if let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
                                               let rootVC = windowScene.windows.first?.rootViewController {
                                                rootVC.present(av, animated: true)
                                            }
                                        } label: {
                                            Label("Share", systemImage: "square.and.arrow.up")
                                        }

                                        if let url = screenshot.sourceUrl, let sourceURL = URL(string: url) {
                                            Button {
                                                UIApplication.shared.open(sourceURL)
                                            } label: {
                                                Label("Open Source", systemImage: "safari")
                                            }
                                        }

                                        Divider()
                                    }

                                    Button(role: .destructive) {
                                        Task { await viewModel.deleteScreenshot(screenshot) }
                                    } label: {
                                        Label("Delete", systemImage: "trash")
                                    }
                                }
                                .opacity(cardsAppeared ? 1 : 0)
                                .offset(y: cardsAppeared ? 0 : 20)
                                .animation(
                                    .spring(response: 0.5, dampingFraction: 0.8)
                                        .delay(Double(index) * 0.04),
                                    value: cardsAppeared
                                )
                            }
                            .padding(.horizontal, AppSpacing.lg)
                            .padding(.bottom, 100)
                        }
                        .refreshable {
                            await viewModel.loadScreenshots()
                        }
                    }
                }
            }
            .navigationTitle("Airshot")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                            .foregroundColor(AppColors.textSecondary)
                    }
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
            }
        }
        .sheet(item: $selectedScreenshot) { screenshot in
            DetailSheet(screenshot: screenshot, automationsViewModel: automationsViewModel)
        }
        .task {
            await viewModel.loadScreenshots()
            viewModel.generateInsight()
            withAnimation {
                cardsAppeared = true
            }
            await viewModel.subscribeToRealtime()
        }
        .onDisappear {
            viewModel.unsubscribe()
        }
    }

    // MARK: - Processing Banner

    private var processingBanner: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(AppColors.accentPrimary.opacity(0.1))
                    .frame(width: 32, height: 32)
                ProgressView()
                    .scaleEffect(0.8)
                    .tint(AppColors.accentPrimary)
            }

            VStack(alignment: .leading, spacing: 2) {
                if let progress = screenshotMonitor.processingProgress {
                    Text("Analyzing \(progress.current) of \(progress.total)")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(AppColors.textPrimary)
                } else {
                    Text("Analyzing screenshot")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(AppColors.textPrimary)
                }
                Text("AI is extracting information...")
                    .font(.system(size: 11))
                    .foregroundColor(AppColors.textTertiary)
            }

            Spacer()
        }
        .padding(.horizontal, AppSpacing.lg)
        .padding(.vertical, AppSpacing.sm)
        .background(Color(.systemBackground))
    }

    // MARK: - Empty State

    private var emptyState: some View {
        VStack(spacing: AppSpacing.xl) {
            ZStack {
                Circle()
                    .fill(AppColors.accentPrimary.opacity(0.08))
                    .frame(width: 100, height: 100)
                Image(systemName: "camera.viewfinder")
                    .font(.system(size: 44, weight: .thin))
                    .foregroundStyle(AppColors.accentGradient)
            }

            VStack(spacing: AppSpacing.sm) {
                Text("Take a screenshot\nanywhere")
                    .font(AppTypography.title2)
                    .foregroundColor(AppColors.textPrimary)
                    .multilineTextAlignment(.center)

                Text("Airshot will analyze it with AI,\nextract key info, and suggest actions.")
                    .font(AppTypography.body)
                    .foregroundColor(AppColors.textSecondary)
                    .multilineTextAlignment(.center)
            }

            // Hint chips
            VStack(spacing: 8) {
                HStack(spacing: 6) {
                    hintChip(icon: "bag", text: "Products")
                    hintChip(icon: "airplane", text: "Flights")
                    hintChip(icon: "fork.knife", text: "Recipes")
                }
                HStack(spacing: 6) {
                    hintChip(icon: "calendar", text: "Events")
                    hintChip(icon: "doc.text", text: "Articles")
                    hintChip(icon: "receipt", text: "Receipts")
                }
            }
        }
        .padding(.horizontal, AppSpacing.xxl)
    }

    private func hintChip(icon: String, text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 10))
            Text(text)
                .font(.system(size: 11, weight: .medium))
        }
        .foregroundColor(AppColors.textTertiary)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(
            Capsule()
                .fill(Color(.systemGray6))
        )
    }

    // MARK: - Insight Card

    private func insightCardView(_ insight: FeedViewModel.InsightCard) -> some View {
        HStack(spacing: 12) {
            Image(systemName: insight.icon)
                .font(.system(size: 20))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(AppColors.accentGradient)

            VStack(alignment: .leading, spacing: 2) {
                Text(insight.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(AppColors.textPrimary)
                Text(insight.subtitle)
                    .font(.system(size: 12))
                    .foregroundColor(AppColors.textSecondary)
                    .lineLimit(2)
            }

            Spacer()

            Button {
                withAnimation { viewModel.insightCard = nil }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundColor(AppColors.textTertiary)
                    .padding(5)
                    .background(Circle().fill(Color(.systemGray5)))
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(Color(.systemBackground))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(AppColors.accentPrimary.opacity(0.2), lineWidth: 0.5)
        )
    }

    // MARK: - Quick Action Banner

    private func quickActionBanner(for screenshot: Screenshot) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: categoryIcon(screenshot.category))
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(AppColors.accentPrimary)

                VStack(alignment: .leading, spacing: 2) {
                    Text(screenshot.title ?? "Screenshot analyzed")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(AppColors.textPrimary)
                        .lineLimit(1)
                    Text("\(FilterChips.displayName(for: screenshot.category ?? "other")) detected")
                        .font(.system(size: 11))
                        .foregroundColor(AppColors.textTertiary)
                }

                Spacer()

                Button {
                    withAnimation { viewModel.quickActionScreenshot = nil }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(AppColors.textTertiary)
                        .padding(6)
                        .background(Circle().fill(Color(.systemGray5)))
                }
            }

            // Quick action chips
            HStack(spacing: 8) {
                quickActionChip(icon: "eye", text: "View Details") {
                    viewModel.quickActionScreenshot = nil
                    selectedScreenshot = screenshot
                }
                if screenshot.category == "product" {
                    quickActionChip(icon: "bell", text: "Track Price") {
                        viewModel.quickActionScreenshot = nil
                        selectedScreenshot = screenshot
                    }
                } else if screenshot.category == "flight" {
                    quickActionChip(icon: "calendar.badge.plus", text: "Add to Calendar") {
                        viewModel.quickActionScreenshot = nil
                        selectedScreenshot = screenshot
                    }
                } else if screenshot.category == "recipe" {
                    quickActionChip(icon: "cart", text: "Shopping List") {
                        viewModel.quickActionScreenshot = nil
                        selectedScreenshot = screenshot
                    }
                }
            }
        }
        .padding(.horizontal, AppSpacing.lg)
        .padding(.vertical, AppSpacing.sm)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(.systemBackground))
                .shadow(color: .black.opacity(0.08), radius: 8, y: 2)
        )
        .padding(.horizontal, AppSpacing.lg)
        .padding(.vertical, AppSpacing.xs)
    }

    private func quickActionChip(icon: String, text: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 11))
                Text(text)
                    .font(.system(size: 12, weight: .medium))
            }
            .foregroundColor(AppColors.accentPrimary)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Capsule().fill(AppColors.accentPrimary.opacity(0.12)))
        }
        .buttonStyle(.plain)
    }

    private func categoryIcon(_ category: String?) -> String {
        switch category {
        case "product": return "bag"
        case "flight": return "airplane"
        case "recipe": return "fork.knife"
        case "article": return "doc.text"
        case "event": return "calendar"
        case "receipt": return "receipt"
        default: return "sparkles"
        }
    }

}
