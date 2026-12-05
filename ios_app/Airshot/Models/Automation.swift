import Foundation

struct Automation: Codable, Identifiable {
    let id: UUID
    let userId: UUID
    let screenshotId: UUID
    let type: String
    var status: String
    let config: [String: AnyCodable]?
    let lastCheckedAt: Date?
    let triggeredAt: Date?
    let triggerData: [String: AnyCodable]?
    let expiresAt: Date?
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case userId = "user_id"
        case screenshotId = "screenshot_id"
        case type, status, config
        case lastCheckedAt = "last_checked_at"
        case triggeredAt = "triggered_at"
        case triggerData = "trigger_data"
        case expiresAt = "expires_at"
        case createdAt = "created_at"
    }
}
