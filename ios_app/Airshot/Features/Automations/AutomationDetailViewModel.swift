import Foundation

struct AutomationCheck: Codable, Identifiable {
    let id: UUID
    /// Not returned by GET /v1/automations/{id}/checks; kept optional.
    let automationId: UUID?
    let result: [String: AnyCodable]
    let triggered: Bool
    let checkedAt: Date

    // No explicit CodingKeys: BackendClient's decoder converts snake_case keys (checked_at, ...).
}

struct AutomationChecksResponse: Decodable {
    let checks: [AutomationCheck]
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
            let response = try await BackendClient.shared.send(
                "GET", "/v1/automations/\(automation.id.uuidString)/checks",
                as: AutomationChecksResponse.self
            )
            checks = Array(response.checks.sorted { $0.checkedAt > $1.checkedAt }.prefix(30))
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
            try await BackendClient.shared.sendVoid(
                "PATCH", "/v1/automations/\(automation.id.uuidString)",
                body: AutomationPatch(config: config)
            )
            automation.config = config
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
            try await BackendClient.shared.sendVoid(
                "PATCH", "/v1/automations/\(automation.id.uuidString)",
                body: AutomationPatch(status: newStatus)
            )
            automation.status = newStatus
        } catch {
            errorMessage = "Failed to update status: \(error.localizedDescription)"
        }
        isLoading = false
    }

    func deleteAutomation() async -> Bool {
        isLoading = true
        errorMessage = nil

        do {
            // The backend contract does not list DELETE; this assumes the endpoint exists.
            try await BackendClient.shared.sendVoid(
                "DELETE", "/v1/automations/\(automation.id.uuidString)"
            )
            isLoading = false
            return true
        } catch {
            errorMessage = "Failed to delete automation: \(error.localizedDescription)"
            isLoading = false
            return false
        }
    }
}
