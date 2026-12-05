import Foundation

struct ChatMessage: Codable, Identifiable {
    let id: UUID
    let conversationId: UUID
    let role: String
    let content: String
    let referencedScreenshots: [UUID]?
    let actions: [ChatAction]?
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case conversationId = "conversation_id"
        case role, content
        case referencedScreenshots = "referenced_screenshots"
        case actions
        case createdAt = "created_at"
    }
}

struct ChatAction: Codable {
    let type: String
    let label: String
    let screenshotId: UUID?

    enum CodingKeys: String, CodingKey {
        case type, label
        case screenshotId = "screenshot_id"
    }
}
