import Foundation

struct ScreenshotCollection: Codable, Identifiable, Hashable {
    let id: UUID
    let userId: UUID
    let name: String
    let type: String
    let category: String?
    let icon: String?
    let createdAt: Date
    var itemCount: Int?

    enum CodingKeys: String, CodingKey {
        case id
        case userId = "user_id"
        case name, type, category, icon
        case createdAt = "created_at"
        case itemCount = "item_count"
    }
}
