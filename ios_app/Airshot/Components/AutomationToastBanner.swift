import SwiftUI

struct AutomationToastBanner: View {
    let automation: Automation
    let onTap: () -> Void
    let onDismiss: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: AppSpacing.md) {
            Text(iconForType(automation.type))
                .font(.system(size: 24))

            VStack(alignment: .leading, spacing: 2) {
                Text(titleText)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(AppColors.textPrimary)
                Text(bodyText)
                    .font(.system(size: 13))
                    .foregroundColor(AppColors.textSecondary)
                    .lineLimit(1)
            }

            Spacer()

            Button("View") {
                onTap()
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundColor(AppColors.accentPrimary)
        }
        .padding(.horizontal, AppSpacing.lg)
        .padding(.vertical, AppSpacing.md)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(.ultraThinMaterial)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(
                    colorScheme == .dark ? .white.opacity(0.15) : .white.opacity(0.4),
                    lineWidth: 0.5
                )
        )
        .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
        .padding(.horizontal, AppSpacing.lg)
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                withAnimation { onDismiss() }
            }
        }
    }

    private var titleText: String {
        automation.triggerData?["notification_title"]?.stringValue ?? "Automation triggered!"
    }

    private var bodyText: String {
        let name = automation.config?["product_name"]?.stringValue ?? "Item"
        if let newPrice = automation.triggerData?["current_value"]?.stringValue {
            return "\(name) → \(newPrice)"
        }
        return automation.triggerData?["summary"]?.stringValue ?? name
    }

    private func iconForType(_ type: String) -> String {
        switch type {
        case "price_watch": return "💰"
        case "restock": return "🔔"
        case "flight_status": return "✈️"
        default: return "⚡"
        }
    }
}
