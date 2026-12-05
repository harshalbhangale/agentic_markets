import Foundation
import UserNotifications

@MainActor
final class AutomationsViewModel: ObservableObject {
    @Published var automations: [Automation] = []
    @Published var isLoading = false
    @Published var latestTrigger: Automation? = nil
    @Published var unreadTriggerCount: Int = 0

    private var previousTriggeredIds: Set<UUID> = []

    /// How often the list is re-fetched while the automations screen is visible.
    private static let pollInterval: UInt64 = 20_000_000_000 // 20 seconds, in nanoseconds

    func loadAutomations() async {
        isLoading = true
        defer { isLoading = false }

        do {
            let response = try await BackendClient.shared.send(
                "GET", "/v1/automations", as: AutomationsResponse.self
            )
            automations = response.automations

            unreadTriggerCount = automations.filter { $0.status == "triggered" }.count
            previousTriggeredIds = Set(automations.filter { $0.status == "triggered" }.map { $0.id })
        } catch {
            print("Error loading automations: \(error)")
        }
    }

    /// Re-fetches the list every `pollInterval` until the calling task is cancelled.
    /// Call from `.task { }` on the view: SwiftUI cancels that task on disappear.
    func pollWhileVisible() async {
        while !Task.isCancelled {
            do {
                try await Task.sleep(nanoseconds: Self.pollInterval)
            } catch {
                break // cancelled
            }
            if Task.isCancelled { break }
            await handleRefresh()
        }
    }

    func clearUnreadCount() {
        unreadTriggerCount = 0
    }

    func toggleAutomation(_ automation: Automation) async {
        let newStatus = automation.status == "active" ? "paused" : "active"
        do {
            try await BackendClient.shared.sendVoid(
                "PATCH", "/v1/automations/\(automation.id.uuidString)",
                body: AutomationPatch(status: newStatus)
            )
            if let idx = automations.firstIndex(where: { $0.id == automation.id }) {
                automations[idx].status = newStatus
            }
        } catch {
            print("Error toggling automation: \(error)")
        }
    }

    func dismissAutomation(_ automation: Automation) async {
        do {
            try await BackendClient.shared.sendVoid(
                "PATCH", "/v1/automations/\(automation.id.uuidString)",
                body: AutomationPatch(status: "completed")
            )
            if let idx = automations.firstIndex(where: { $0.id == automation.id }) {
                automations[idx].status = "completed"
            }
        } catch {
            print("Error dismissing automation: \(error)")
        }
    }

    func checkForDuplicate(type: String, screenshotId: UUID) -> Automation? {
        return automations.first { automation in
            automation.type == type
            && automation.screenshotId == screenshotId
            && automation.status != "completed"
        }
    }

    // MARK: - Trigger Detection

    /// Reloads the list and posts a notification for any automation that newly reached "triggered".
    private func handleRefresh() async {
        // Capture previous triggered IDs before reload
        let oldTriggeredIds = previousTriggeredIds

        await loadAutomations()

        // Find newly triggered automations by comparing sets
        let currentTriggeredIds = Set(automations.filter { $0.status == "triggered" }.map { $0.id })
        let newlyTriggered = currentTriggeredIds.subtracting(oldTriggeredIds)

        if let firstNewId = newlyTriggered.first,
           let triggeredAutomation = automations.first(where: { $0.id == firstNewId }) {
            latestTrigger = triggeredAutomation
            unreadTriggerCount = currentTriggeredIds.count
            await postLocalNotification(for: triggeredAutomation)
        }
    }

    private func postLocalNotification(for automation: Automation) async {
        let content = UNMutableNotificationContent()

        let title = automation.triggerData?["notification_title"]?.stringValue
            ?? notificationTitle(for: automation)
        let body = automation.triggerData?["notification_body"]?.stringValue
            ?? notificationBody(for: automation)

        content.title = title
        content.body = body
        content.sound = .default
        content.userInfo = ["automation_id": automation.id.uuidString]

        let request = UNNotificationRequest(
            identifier: automation.id.uuidString,
            content: content,
            trigger: nil
        )

        do {
            try await UNUserNotificationCenter.current().add(request)
        } catch {
            print("Failed to post local notification: \(error)")
        }
    }

    private func notificationTitle(for automation: Automation) -> String {
        switch automation.type {
        case "price_watch": return "Price dropped!"
        case "restock": return "Back in stock!"
        case "flight_status": return "Flight update!"
        default: return "Automation triggered!"
        }
    }

    private func notificationBody(for automation: Automation) -> String {
        let name = automation.config?["product_name"]?.stringValue ?? "Item"
        if let newPrice = automation.triggerData?["current_value"]?.stringValue {
            return "\(name) → \(newPrice)"
        }
        return automation.triggerData?["summary"]?.stringValue ?? "\(name) has an update"
    }
}
