import Foundation
import Combine

@MainActor
final class CollectionsViewModel: ObservableObject {
    @Published var collections: [ScreenshotCollection] = []
    @Published var isLoading = false
    @Published var digestSummary: String = ""
    @Published var digestHighlights: [DemoDataProvider.DigestHighlight] = []
    @Published var aiSuggestion: DemoDataProvider.AISuggestion?

    // Cache screenshots for card thumbnails and item counts
    private var allScreenshots: [Screenshot] = []

    func loadCollections() async {
        isLoading = true

        do {
            // Load collections
            let collectionResponse = try await BackendClient.shared.send(
                "GET", "/v1/collections",
                as: CollectionListResponse.self
            )
            collections = collectionResponse.collections.map { $0.toScreenshotCollection() }

            // Load processed screenshots for thumbnail mosaics and item counts
            let screenshotResponse = try await BackendClient.shared.send(
                "GET", "/v1/screenshots",
                as: ScreenshotListResponse.self
            )
            allScreenshots = screenshotResponse.screenshots
                .filter { $0.status == "done" }
                .map { $0.toScreenshot() }
        } catch {
            print("Error loading collections: \(error)")
        }
        isLoading = false
    }

    // MARK: - Screenshots for a collection (by category match)

    func screenshotsForCollection(_ collection: ScreenshotCollection) -> [Screenshot] {
        guard let category = collection.category else { return [] }
        return allScreenshots.filter { $0.category?.lowercased() == category.lowercased() }
    }

    func weeklyDelta(for collection: ScreenshotCollection) -> Int {
        guard let category = collection.category else { return 0 }
        let weekAgo = Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? Date()
        return allScreenshots.filter {
            $0.category?.lowercased() == category.lowercased() &&
            ($0.createdAt ?? Date.distantPast) > weekAgo
        }.count
    }

    // MARK: - Digest Generation

    func generateDigest() async {
        let doneScreenshots = allScreenshots
        guard !doneScreenshots.isEmpty else { return }

        let weekAgo = Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? Date()
        let recentScreenshots = doneScreenshots.filter { ($0.createdAt ?? Date.distantPast) > weekAgo }
        let screenshotsForDigest = recentScreenshots.isEmpty ? doneScreenshots : recentScreenshots
        let categories = Set(screenshotsForDigest.compactMap { $0.category })

        // Build smart summary
        let count = screenshotsForDigest.count
        let topCategory = categories.max(by: { a, b in
            screenshotsForDigest.filter { $0.category == a }.count <
            screenshotsForDigest.filter { $0.category == b }.count
        })
        let topLabel = topCategory.map { labelForCategory($0) } ?? "items"

        if recentScreenshots.isEmpty {
            digestSummary = "\(count) screenshots across \(categories.count) categories — mostly \(topLabel)."
        } else {
            digestSummary = "\(count) new this week across \(categories.count) categories — mostly \(topLabel)."
        }

        // Build highlight chips — prefer specific items over counts
        var highlights: [DemoDataProvider.DigestHighlight] = []

        // Featured product with price
        if let product = screenshotsForDigest.first(where: {
            $0.category == "product" && $0.extractedData?["price"]?.stringValue != nil
        }) {
            let name = product.title ?? "Product"
            let price = product.extractedData?["price"]?.stringValue ?? ""
            highlights.append(DemoDataProvider.DigestHighlight(icon: "tag", text: "\(name) \(price)"))
        }

        // Category counts as chips
        for category in categories.sorted() {
            let catCount = screenshotsForDigest.filter { $0.category == category }.count
            highlights.append(DemoDataProvider.DigestHighlight(
                icon: iconForCategory(category),
                text: "\(catCount) \(labelForCategory(category))"
            ))
        }

        digestHighlights = Array(highlights.prefix(3))
    }

    // MARK: - Accept Suggestion

    func acceptSuggestion(_ suggestion: DemoDataProvider.AISuggestion) {
        let newCollection = ScreenshotCollection(
            id: UUID(),
            userId: "00000000-0000-0000-0000-000000000001",
            name: suggestion.name,
            type: "ai_suggested",
            category: suggestion.categories.first,
            icon: "✨",
            createdAt: Date(),
            itemCount: suggestion.screenshotIds.count
        )
        collections.insert(newCollection, at: 0)
        aiSuggestion = nil
    }

    // MARK: - Helpers

    private func iconForCategory(_ category: String) -> String {
        switch category {
        case "product": return "cart"
        case "article": return "doc.text"
        case "flight", "travel": return "airplane"
        case "recipe": return "fork.knife"
        case "event": return "ticket"
        case "receipt", "finance": return "receipt"
        default: return "square.grid.2x2"
        }
    }

    private func labelForCategory(_ category: String) -> String {
        switch category {
        case "product": return "products"
        case "article": return "articles"
        case "flight", "travel": return "travel items"
        case "recipe": return "recipes"
        case "event": return "events"
        case "receipt", "finance": return "receipts"
        default: return "items"
        }
    }
}

// MARK: - Backend payloads

private struct CollectionListResponse: Decodable {
    let collections: [CollectionListItem]
}

/// One row from GET /v1/collections.
private struct CollectionListItem: Decodable {
    let id: UUID
    let name: String
    let type: String?
    let category: String?
    let icon: String?
    let createdAt: Date?
    let itemCount: Int?

    func toScreenshotCollection() -> ScreenshotCollection {
        ScreenshotCollection(
            id: id,
            // ScreenshotCollection still requires a UUID owner; the list does not return one and nothing reads it here.
            userId: collectionPlaceholderUserId,
            name: name,
            type: type ?? "custom",
            category: category,
            icon: icon,
            createdAt: createdAt ?? Date(),
            itemCount: itemCount
        )
    }
}

private let collectionPlaceholderUserId = "00000000-0000-0000-0000-000000000000"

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
