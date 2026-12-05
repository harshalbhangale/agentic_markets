import Foundation
import SwiftUI

@MainActor
final class FeedViewModel: ObservableObject {
    @Published var allScreenshots: [Screenshot] = []
    @Published var selectedCategory: String? = nil
    @Published var isLoading = false
    @Published var quickActionScreenshot: Screenshot? = nil
    @Published var insightCard: InsightCard? = nil
    @Published var searchText: String = ""
    @Published var searchResults: [UUID]? = nil  // nil = not searching, [] = no results
    @Published var isSearching = false

    struct InsightCard: Identifiable {
        let id = UUID()
        let icon: String
        let title: String
        let subtitle: String
        let actionLabel: String
        let actionPrompt: String
    }

    /// Polling loop that re-fetches the feed while the view is visible.
    private var pollTask: Task<Void, Never>?
    private static let pollInterval: UInt64 = 15_000_000_000  // 15 seconds

    /// Filtered screenshots based on selected category and search results
    var screenshots: [Screenshot] {
        var base: [Screenshot]
        if let category = selectedCategory {
            base = allScreenshots.filter { $0.category == category }
        } else {
            base = allScreenshots
        }
        if let results = searchResults {
            let idOrder = Dictionary(uniqueKeysWithValues: results.enumerated().map { ($1, $0) })
            base = base.filter { idOrder[$0.id] != nil }.sorted { (idOrder[$0.id] ?? 999) < (idOrder[$1.id] ?? 999) }
        }
        return base
    }

    /// Unique categories from all screenshots, sorted by count (most first)
    var availableCategories: [String] {
        let categoryCounts = allScreenshots
            .compactMap { $0.category }
            .reduce(into: [String: Int]()) { counts, category in
                counts[category, default: 0] += 1
            }
        return categoryCounts
            .sorted { $0.value > $1.value }
            .map { $0.key }
    }

    func loadScreenshots() async {
        isLoading = true
        await refreshScreenshots()
        isLoading = false
    }

    /// Fetches the feed from the backend and announces screenshots that finished processing.
    private func refreshScreenshots() async {
        do {
            let response = try await BackendClient.shared.send(
                "GET", "/v1/screenshots",
                as: ScreenshotListResponse.self
            )
            let fresh = response.screenshots.map { $0.toScreenshot() }
            let previousStatus = Dictionary(
                allScreenshots.map { ($0.id, $0.status) },
                uniquingKeysWith: { first, _ in first }
            )
            allScreenshots = fresh
            for shot in fresh where previousStatus[shot.id] == "processing" && shot.status == "done" {
                announceCompleted(shot)
            }
        } catch {
            print("Error loading screenshots: \(error)")
        }
    }

    private func announceCompleted(_ shot: Screenshot) {
        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
            quickActionScreenshot = shot
        }
        Task {
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            if quickActionScreenshot?.id == shot.id {
                withAnimation { quickActionScreenshot = nil }
            }
        }
    }

    /// Re-fetches the feed every 15 seconds while the caller's task is alive.
    /// Cancelled when the calling task is cancelled (view disappears) or when `unsubscribe()` runs.
    func subscribeToRealtime() async {
        pollTask?.cancel()
        let task = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: FeedViewModel.pollInterval)
                guard !Task.isCancelled, let self else { return }
                await self.refreshScreenshots()
            }
        }
        pollTask = task
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    func retryScreenshot(_ screenshot: Screenshot) async {
        // Set status back to processing locally for immediate UI feedback
        if let idx = allScreenshots.firstIndex(where: { $0.id == screenshot.id }) {
            allScreenshots[idx] = Screenshot(
                id: screenshot.id,
                userId: screenshot.userId,
                imagePath: screenshot.imagePath,
                sourceApp: screenshot.sourceApp,
                capturedAt: screenshot.capturedAt,
                processedAt: nil,
                status: "processing",
                category: nil,
                title: nil,
                summary: nil,
                extractedData: nil,
                sourceUrl: nil,
                createdAt: screenshot.createdAt
            )
        }

        do {
            // Re-run analysis on the existing record
            try await BackendClient.shared.sendVoid(
                "POST", "/v1/screenshots/\(screenshot.id.uuidString)/process"
            )
        } catch {
            print("Retry failed: \(error)")
        }
        // Reload to show current state
        await refreshScreenshots()
    }

    func deleteScreenshot(_ screenshot: Screenshot) async {
        do {
            // NOTE: the backend does not expose DELETE /v1/screenshots/:id yet.
            try await BackendClient.shared.sendVoid(
                "DELETE", "/v1/screenshots/\(screenshot.id.uuidString)"
            )
            allScreenshots.removeAll { $0.id == screenshot.id }
        } catch {
            print("Delete error: \(error)")
        }
    }

    func semanticSearch() async {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            searchResults = nil
            return
        }
        isSearching = true
        do {
            let response = try await BackendClient.shared.send(
                "POST", "/v1/semantic-search",
                body: SemanticSearchRequest(query: query),
                as: SemanticSearchResponse.self
            )
            searchResults = response.results.compactMap { UUID(uuidString: $0) }
        } catch {
            print("Search error: \(error)")
        }
        isSearching = false
    }

    func clearSearch() {
        searchText = ""
        searchResults = nil
    }

    func generateInsight() {
        let done = allScreenshots.filter { $0.status == "done" }
        guard done.count >= 3 else { return }

        // Check for travel connections (flight + hotel in same city)
        let flights = done.filter { $0.category == "flight" }
        let hotels = done.filter { $0.category == "hotel" }
        if let flight = flights.first, !hotels.isEmpty {
            let dest = flight.extractedData?["arrival"]?.stringValue ?? flight.extractedData?["destination"]?.stringValue
            if dest != nil {
                insightCard = InsightCard(
                    icon: "sparkles",
                    title: "Trip detected",
                    subtitle: "You have a flight and hotel saved — want me to organize a trip collection?",
                    actionLabel: "Create Trip",
                    actionPrompt: "Create a trip collection with my flight and hotel screenshots"
                )
                return
            }
        }

        // Check for multiple recipes
        let recipes = done.filter { $0.category == "recipe" }
        if recipes.count >= 2 {
            insightCard = InsightCard(
                icon: "fork.knife",
                title: "\(recipes.count) recipes saved",
                subtitle: "Want a combined shopping list for all your recipes?",
                actionLabel: "Shopping List",
                actionPrompt: "Generate a combined shopping list from all my saved recipes"
            )
            return
        }

        // Check for duplicate products (price comparison opportunity)
        let products = done.filter { $0.category == "product" }
        if products.count >= 3 {
            insightCard = InsightCard(
                icon: "tag",
                title: "\(products.count) products tracked",
                subtitle: "Want me to find the best deals across your saved products?",
                actionLabel: "Compare Prices",
                actionPrompt: "Compare prices for all the products I've saved and find the best deals"
            )
            return
        }

        // Weekly summary if 5+ screenshots this week
        let weekAgo = Calendar.current.date(byAdding: .day, value: -7, to: Date())!
        let thisWeek = done.filter { ($0.createdAt ?? Date.distantPast) > weekAgo }
        if thisWeek.count >= 5 {
            insightCard = InsightCard(
                icon: "chart.bar",
                title: "Busy week!",
                subtitle: "You saved \(thisWeek.count) screenshots — want a summary?",
                actionLabel: "Summarize",
                actionPrompt: "Summarize what I saved this week"
            )
        }
    }

    func unsubscribe() {
        pollTask?.cancel()
        pollTask = nil
    }
}

// MARK: - Backend payloads

private struct ScreenshotListResponse: Decodable {
    let screenshots: [ScreenshotListItem]
}

/// One row from GET /v1/screenshots. The list omits user_id, image_path and extracted_data.
private struct ScreenshotListItem: Decodable {
    let id: UUID
    let title: String?
    let category: String?
    let summary: String?
    let sourceUrl: String?
    let sourceApp: String?
    let status: String
    let capturedAt: Date?
    let createdAt: Date?

    func toScreenshot() -> Screenshot {
        Screenshot(
            id: id,
            userId: nil,
            imagePath: nil,
            sourceApp: sourceApp,
            capturedAt: capturedAt,
            processedAt: nil,
            status: status,
            category: category,
            title: title,
            summary: summary,
            extractedData: nil,
            sourceUrl: sourceUrl,
            createdAt: createdAt
        )
    }
}

private struct SemanticSearchRequest: Encodable {
    let query: String
}

private struct SemanticSearchResponse: Decodable {
    let results: [String]
}

extension JSONDecoder {
    static var iso8601: JSONDecoder {
        let decoder = JSONDecoder()
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let dateString = try container.decode(String.self)
            if let date = formatter.date(from: dateString) {
                return date
            }
            formatter.formatOptions = [.withInternetDateTime]
            if let date = formatter.date(from: dateString) {
                return date
            }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Cannot decode date: \(dateString)")
        }
        return decoder
    }
}
