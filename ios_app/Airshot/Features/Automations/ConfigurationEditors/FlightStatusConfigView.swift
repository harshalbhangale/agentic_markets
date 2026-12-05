import SwiftUI

struct FlightStatusConfigView: View {
    @Binding var config: [String: AnyCodable]
    @State private var frequency: String

    init(config: Binding<[String: AnyCodable]>) {
        self._config = config
        _frequency = State(initialValue: config.wrappedValue["check_frequency"]?.stringValue ?? "hourly")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            // Check Frequency
            VStack(alignment: .leading, spacing: AppSpacing.sm) {
                Text("Check Frequency")
                    .font(AppTypography.subheadline.weight(.semibold))
                    .foregroundColor(AppColors.textPrimary)

                Picker("Frequency", selection: $frequency) {
                    Text("Hourly").tag("hourly")
                    Text("Every 6 hours").tag("every_6h")
                    Text("Daily").tag("daily")
                }
                .pickerStyle(.segmented)
            }
        }
        .onChange(of: frequency) { _, _ in updateConfig() }
    }

    private func updateConfig() {
        config["check_frequency"] = .string(frequency)
    }
}
