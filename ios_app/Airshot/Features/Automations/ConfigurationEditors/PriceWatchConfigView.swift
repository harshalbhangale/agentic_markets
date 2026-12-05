import SwiftUI

struct PriceWatchConfigView: View {
    @Binding var config: [String: AnyCodable]
    @State private var targetType: String
    @State private var targetAmount: String = ""
    @State private var frequency: String
    @State private var notificationsEnabled: Bool

    init(config: Binding<[String: AnyCodable]>) {
        self._config = config

        // Initialize from config
        let target = config.wrappedValue["target"]?.stringValue ?? "any_drop"

        // Determine targetType based on the target string format
        let targetType: String
        if target.hasPrefix("$") {
            targetType = "below"
        } else if target.hasSuffix("%") {
            targetType = "drop_by"
        } else {
            targetType = target  // "any_drop" or other
        }
        _targetType = State(initialValue: targetType)
        _frequency = State(initialValue: config.wrappedValue["check_frequency"]?.stringValue ?? "daily")
        _notificationsEnabled = State(initialValue: config.wrappedValue["notifications"]?.boolValue ?? true)

        // Extract amount if custom target
        if target.hasPrefix("$") {
            _targetAmount = State(initialValue: String(target.dropFirst()))
        } else if target.hasSuffix("%") {
            _targetAmount = State(initialValue: String(target.dropLast()))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            // Target Price Section
            VStack(alignment: .leading, spacing: AppSpacing.sm) {
                Text("Target Price")
                    .font(AppTypography.subheadline.weight(.semibold))
                    .foregroundColor(AppColors.textPrimary)

                VStack(spacing: AppSpacing.xs) {
                    targetOption(type: "any_drop", label: "Any price drop")
                    targetOption(type: "below", label: "Below", hasTextField: true, prefix: "$")
                    targetOption(type: "drop_by", label: "Drop by", hasTextField: true, suffix: "%")
                }
            }

            Divider()
                .background(AppColors.separator)

            // Check Frequency
            VStack(alignment: .leading, spacing: AppSpacing.sm) {
                Text("Check Frequency")
                    .font(AppTypography.subheadline.weight(.semibold))
                    .foregroundColor(AppColors.textPrimary)

                Picker("Frequency", selection: $frequency) {
                    Text("Hourly").tag("hourly")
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
        .onChange(of: targetType) { _, _ in updateConfig() }
        .onChange(of: targetAmount) { _, _ in updateConfig() }
        .onChange(of: frequency) { _, _ in updateConfig() }
        .onChange(of: notificationsEnabled) { _, _ in updateConfig() }
    }

    private func targetOption(type: String, label: String, hasTextField: Bool = false, prefix: String = "", suffix: String = "") -> some View {
        HStack(spacing: AppSpacing.sm) {
            Button(action: { targetType = type }) {
                HStack(spacing: AppSpacing.sm) {
                    Image(systemName: targetType == type ? "largecircle.fill.circle" : "circle")
                        .font(.system(size: 20))
                        .foregroundColor(targetType == type ? AppColors.accentPrimary : AppColors.textTertiary)

                    Text(label)
                        .font(AppTypography.body)
                        .foregroundColor(AppColors.textPrimary)
                }
            }
            .buttonStyle(.plain)

            if hasTextField && targetType == type {
                HStack(spacing: 2) {
                    if !prefix.isEmpty {
                        Text(prefix)
                            .foregroundColor(AppColors.textSecondary)
                    }
                    TextField("Amount", text: $targetAmount)
                        .keyboardType(.decimalPad)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 80)
                    if !suffix.isEmpty {
                        Text(suffix)
                            .foregroundColor(AppColors.textSecondary)
                    }
                }
            }

            Spacer()
        }
        .padding(.vertical, AppSpacing.xs)
    }

    private func updateConfig() {
        // Update target
        var target: String
        switch targetType {
        case "any_drop":
            target = "any_drop"
        case "below":
            target = targetAmount.isEmpty ? "any_drop" : "$\(targetAmount)"
        case "drop_by":
            target = targetAmount.isEmpty ? "any_drop" : "\(targetAmount)%"
        default:
            target = "any_drop"
        }
        config["target"] = .string(target)

        // Update frequency
        config["check_frequency"] = .string(frequency)

        // Update notifications
        config["notifications"] = .bool(notificationsEnabled)
    }
}
