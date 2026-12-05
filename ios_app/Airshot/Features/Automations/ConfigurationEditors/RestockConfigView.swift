import SwiftUI

struct RestockConfigView: View {
    @Binding var config: [String: AnyCodable]
    @State private var frequency: String
    @State private var notificationsEnabled: Bool

    init(config: Binding<[String: AnyCodable]>) {
        self._config = config
        _frequency = State(initialValue: config.wrappedValue["check_frequency"]?.stringValue ?? "daily")
        _notificationsEnabled = State(initialValue: config.wrappedValue["notifications"]?.boolValue ?? true)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            // Check Frequency
            VStack(alignment: .leading, spacing: AppSpacing.sm) {
                Text("Check Frequency")
                    .font(AppTypography.subheadline.weight(.semibold))
                    .foregroundColor(AppColors.textPrimary)

                Picker("Frequency", selection: $frequency) {
                    Text("Every 6 hours").tag("every_6h")
                    Text("Daily").tag("daily")
                    Text("Weekly").tag("weekly")
                }
                .pickerStyle(.segmented)
            }

            Divider()
                .background(AppColors.separator)

            // Notifications
            Toggle(isOn: $notificationsEnabled) {
                Text("Notifications")
                    .font(AppTypography.subheadline.weight(.semibold))
                    .foregroundColor(AppColors.textPrimary)
            }
            .tint(AppColors.accentPrimary)
        }
        .onChange(of: frequency) { _, _ in updateConfig() }
        .onChange(of: notificationsEnabled) { _, _ in updateConfig() }
    }

    private func updateConfig() {
        config["check_frequency"] = .string(frequency)
        config["notifications"] = .bool(notificationsEnabled)
    }
}
