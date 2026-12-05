import Foundation
import Supabase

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
            let userId = try await SupabaseManager.shared.client.auth.session.user.id

            // Load collections
            collections = try await SupabaseManager.shared.client
                .from("collections")
                .select()
                .eq("user_id", value: userId)
                .order("created_at", ascending: false)
                .execute()
                .value

            // Load all processed screenshots for thumbnail mosaics and item counts
            let response = try await SupabaseManager.shared.client
                .from("screenshots")
                .select("id, user_id, image_path, source_app, captured_at, processed_at, status, category, title, summary, extracted_data, source_url, created_at")
                .eq("user_id", value: userId)
                .eq("status", value: "done")
                .order("created_at", ascending: false)
                .execute()

            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .custom { decoder in
                let container = try decoder.singleValueContainer()
                let dateString = try container.decode(String.self)
                let fmt = ISO8601DateFormatter()
                fmt.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                if let date = fmt.date(from: dateString) { return date }
                fmt.formatOptions = [.withInternetDateTime]
                if let date = fmt.date(from: dateString) { return date }
                return Date()
            }
            allScreenshots = try decoder.decode([Screenshot].self, from: response.data)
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

        // Try LLM-powered upgrade via Edge Function
        await generateLLMDigest(screenshots: screenshotsForDigest)
    }

    // MARK: - LLM Digest via Edge Function

    private func generateLLMDigest(screenshots: [Screenshot]) async {
        do {
            var screenshotSummaries: [[String: String]] = []
            for s in screenshots.prefix(20) {
                var entry: [String: String] = [:]
                entry["title"] = s.title ?? "Untitled"
                entry["category"] = s.category ?? "other"
                if let data = s.extractedData {
                    if let price = data["price"]?.stringValue { entry["price"] = price }
                    if let retailer = data["retailer"]?.stringValue { entry["retailer"] = retailer }
                    if let topic = data["topic"]?.stringValue { entry["topic"] = topic }
                    if let date = data["date"]?.stringValue { entry["date"] = date }
                }
                screenshotSummaries.append(entry)
            }

            struct DigestRequest: Encodable {
                let screenshots: [[String: String]]
                let type: String
            }

            struct DigestResponse: Decodable {
                let summary: String?
                let highlights: [String]?
                let suggestion_name: String?
                let suggestion_reason: String?
            }

            let response: DigestResponse = try await SupabaseManager.shared.client.functions
                .invoke(
                    "generate-collection-digest",
                    options: .init(body: DigestRequest(
                        screenshots: screenshotSummaries,
                        type: "weekly_digest"
                    ))
                )

            if let summary = response.summary, !summary.isEmpty {
                digestSummary = summary
            }

            if let hlTexts = response.highlights, !hlTexts.isEmpty {
                digestHighlights = hlTexts.prefix(4).map { text in
                    DemoDataProvider.DigestHighlight(icon: "sparkles", text: text)
                }
            }

            if let sugName = response.suggestion_name, let sugReason = response.suggestion_reason {
                aiSuggestion = DemoDataProvider.AISuggestion(
                    name: sugName,
                    reason: sugReason,
                    categories: [],
                    screenshotIds: []
                )
            }
        } catch {
            // Edge function not deployed yet — local digest is already showing
            print("LLM digest not available: \(error)")
        }
    }

    // MARK: - Accept Suggestion

    func acceptSuggestion(_ suggestion: DemoDataProvider.AISuggestion) {
        let newCollection = ScreenshotCollection(
            id: UUID(),
            userId: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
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
