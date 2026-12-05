import Foundation
import Supabase
import UserNotifications

@MainActor
final class AutomationsViewModel: ObservableObject {
    @Published var automations: [Automation] = []
    @Published var isLoading = false
    @Published var latestTrigger: Automation? = nil
    @Published var unreadTriggerCount: Int = 0

    private var realtimeChannel: RealtimeChannelV2?
    private var previousTriggeredIds: Set<UUID> = []

    func loadAutomations() async {
        isLoading = true

        do {
            let userId = try await SupabaseManager.shared.client.auth.session.user.id
            automations = try await SupabaseManager.shared.client
                .from("automations")
                .select()
                .eq("user_id", value: userId)
                .order("created_at", ascending: false)
                .execute()
                .value

            unreadTriggerCount = automations.filter { $0.status == "triggered" }.count
            previousTriggeredIds = Set(automations.filter { $0.status == "triggered" }.map { $0.id })
        } catch {
            print("Error loading automations: \(error)")
        }
        isLoading = false
    }

    func subscribeToChanges() async {
        do {
            let userId = try await SupabaseManager.shared.client.auth.session.user.id

            let channel = SupabaseManager.shared.client.realtimeV2.channel("automation-triggers")
            let updates = channel.postgresChange(
                UpdateAction.self,
                schema: "public",
                table: "automations",
                filter: "user_id=eq.\(userId)"
            )

            await channel.subscribe()
            self.realtimeChannel = channel

            for await _ in updates {
                await handleRealtimeUpdate()
            }
        } catch {
            print("Realtime subscription error: \(error)")
        }
    }

    func unsubscribe() async {
        if let channel = realtimeChannel {
            await SupabaseManager.shared.client.realtimeV2.removeChannel(channel)
            realtimeChannel = nil
        }
    }

    func clearUnreadCount() {
        unreadTriggerCount = 0
    }

    func toggleAutomation(_ automation: Automation) async {
        let newStatus = automation.status == "active" ? "paused" : "active"
        do {
            try await SupabaseManager.shared.client
                .from("automations")
                .update(["status": newStatus])
                .eq("id", value: automation.id)
                .execute()
            if let idx = automations.firstIndex(where: { $0.id == automation.id }) {
                automations[idx].status = newStatus
            }
        } catch {
            print("Error toggling automation: \(error)")
        }
    }

    func dismissAutomation(_ automation: Automation) async {
        do {
            try await SupabaseManager.shared.client
                .from("automations")
                .update(["status": "completed"])
                .eq("id", value: automation.id)
                .execute()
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

    // MARK: - Realtime Handling

    private func handleRealtimeUpdate() async {
        // Capture previous triggered IDs before reload
        let oldTriggeredIds = previousTriggeredIds

        // Reload automations to get updated data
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
