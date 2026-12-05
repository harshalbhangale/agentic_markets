import Foundation
import Supabase

struct AutomationCheck: Codable, Identifiable {
    let id: UUID
    let automationId: UUID
    let result: [String: AnyCodable]
    let triggered: Bool
    let checkedAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case automationId = "automation_id"
        case result, triggered
        case checkedAt = "checked_at"
    }
}

@MainActor
final class AutomationDetailViewModel: ObservableObject {
    @Published var automation: Automation
    @Published var checks: [AutomationCheck] = []
    @Published var isLoading = false
    @Published var isLoadingChecks = false
    @Published var errorMessage: String?

    init(automation: Automation) {
        self.automation = automation
    }

    func loadChecks() async {
        isLoadingChecks = true
        do {
            let response: [AutomationCheck] = try await SupabaseManager.shared.client
                .from("automation_checks")
                .select()
                .eq("automation_id", value: automation.id)
                .order("checked_at", ascending: false)
                .limit(30)
                .execute()
                .value
            checks = response
        } catch {
            // Non-critical — just show empty timeline
            checks = []
        }
        isLoadingChecks = false
    }

    var priceChartData: ActionComponent.PriceChartData? {
        guard automation.type == "price_watch" else { return nil }
        let points: [ActionComponent.PricePoint] = checks.reversed().compactMap { check in
            guard let valueStr = check.result["current_value"]?.stringValue else { return nil }
            let numStr = valueStr.replacingOccurrences(of: "[^0-9.]", with: "", options: .regularExpression)
            guard let value = Double(numStr) else { return nil }
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd"
            return ActionComponent.PricePoint(date: formatter.string(from: check.checkedAt), value: value)
        }
        guard points.count >= 2 else { return nil }
        let targetStr = automation.config?["target"]?.stringValue ?? ""
        let targetNum = Double(targetStr.replacingOccurrences(of: "[^0-9.]", with: "", options: .regularExpression))
        return ActionComponent.PriceChartData(
            title: "PRICE HISTORY",
            points: points,
            currency: automation.config?["currency"]?.stringValue ?? "USD",
            targetPrice: targetNum
        )
    }

    func updateAutomation(config: [String: AnyCodable]) async -> Bool {
        isLoading = true
        errorMessage = nil

        do {
            try await SupabaseManager.shared.client
                .from("automations")
                .update(["config": config])
                .eq("id", value: automation.id)
                .execute()

            automation = Automation(
                id: automation.id,
                userId: automation.userId,
                screenshotId: automation.screenshotId,
                type: automation.type,
                status: automation.status,
                config: config,
                lastCheckedAt: automation.lastCheckedAt,
                triggeredAt: automation.triggeredAt,
                triggerData: automation.triggerData,
                expiresAt: automation.expiresAt,
                createdAt: automation.createdAt
            )
            isLoading = false
            return true
        } catch {
            errorMessage = "Failed to save changes: \(error.localizedDescription)"
            isLoading = false
            return false
        }
    }

    func toggleStatus() async {
        let newStatus = automation.status == "active" ? "paused" : "active"
        isLoading = true
        errorMessage = nil

        do {
            try await SupabaseManager.shared.client
                .from("automations")
                .update(["status": newStatus])
                .eq("id", value: automation.id)
                .execute()

            automation = Automation(
                id: automation.id,
                userId: automation.userId,
                screenshotId: automation.screenshotId,
                type: automation.type,
                status: newStatus,
                config: automation.config,
                lastCheckedAt: automation.lastCheckedAt,
                triggeredAt: automation.triggeredAt,
                triggerData: automation.triggerData,
                expiresAt: automation.expiresAt,
                createdAt: automation.createdAt
            )
        } catch {
            errorMessage = "Failed to update status: \(error.localizedDescription)"
        }
        isLoading = false
    }

    func deleteAutomation() async -> Bool {
        isLoading = true
        errorMessage = nil

        do {
            try await SupabaseManager.shared.client
                .from("automations")
                .delete()
                .eq("id", value: automation.id)
                .execute()

            isLoading = false
            return true
        } catch {
            errorMessage = "Failed to delete automation: \(error.localizedDescription)"
            isLoading = false
            return false
        }
    }
}
