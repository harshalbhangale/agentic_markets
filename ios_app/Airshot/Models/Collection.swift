import Foundation

struct ScreenshotCollection: Codable, Identifiable, Hashable {
    let id: UUID
    let userId: String?
    let name: String
    let type: String
    let category: String?
    let icon: String?
    let createdAt: Date
    var itemCount: Int?

}
