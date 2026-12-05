import Foundation

struct Automation: Codable, Identifiable {
    let id: UUID
    /// Privy user id (string), not a UUID.
    let userId: String?
    let screenshotId: UUID?
    let type: String
    var status: String
    var config: [String: AnyCodable]?
    let lastCheckedAt: Date?
    let triggeredAt: Date?
    let triggerData: [String: AnyCodable]?
    let expiresAt: Date?
    let createdAt: Date
    /// Returned by GET /v1/automations.
    var screenshotTitle: String? = nil
    /// Returned by GET /v1/automations.
    var screenshotCategory: String? = nil

    // No explicit CodingKeys: BackendClient's decoder uses .convertFromSnakeCase,
    // which already maps snake_case JSON keys (user_id, screenshot_id, ...) to these property names.
}

/// Body for PATCH /v1/automations/{id}. Nil fields are omitted from the JSON.
struct AutomationPatch: Encodable {
    var status: String? = nil
    var config: [String: AnyCodable]? = nil
}

/// Response of GET /v1/automations.
struct AutomationsResponse: Decodable {
    let automations: [Automation]
}
