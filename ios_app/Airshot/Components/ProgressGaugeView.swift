import SwiftUI

struct ProgressGaugeView: View {
    let data: ActionComponent.ProgressGaugeData

    private var progress: Double {
        guard data.target != 0 else { return 0 }
        return min(max(data.current / data.target, 0), 1)
    }

    private var unitSymbol: String {
        switch data.unit?.uppercased() {
        case "USD": return "$"
        case "EUR": return "€"
        case "GBP": return "£"
        case "%": return "%"
        default: return data.unit ?? ""
        }
    }

    var body: some View {
        VStack(spacing: AppSpacing.sm) {
            ZStack {
                Circle()
                    .trim(from: 0, to: 0.75)
                    .stroke(AppColors.separator.opacity(0.3), style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(135))

                Circle()
                    .trim(from: 0, to: 0.75 * progress)
                    .stroke(AppColors.accentPrimary, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(135))
                    .animation(.easeInOut(duration: 0.8), value: progress)

                VStack(spacing: 2) {
                    Text("\(unitSymbol)\(data.current, specifier: "%.0f")")
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundColor(AppColors.textPrimary)
                    Text("of \(unitSymbol)\(data.target, specifier: "%.0f")")
                        .font(AppTypography.caption2)
                        .foregroundColor(AppColors.textTertiary)
                }
            }
            .frame(width: 100, height: 100)

            Text(data.label)
                .font(AppTypography.caption.weight(.semibold))
                .foregroundColor(AppColors.textPrimary)

            if let subtitle = data.subtitle {
                Text(subtitle)
                    .font(AppTypography.caption2)
                    .foregroundColor(AppColors.textSecondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(AppSpacing.cardPadding)
        .background(
            RoundedRectangle(cornerRadius: AppSpacing.smallCornerRadius)
                .fill(AppColors.backgroundSecondary)
        )
        .overlay(
            RoundedRectangle(cornerRadius: AppSpacing.smallCornerRadius)
                .stroke(AppColors.separator.opacity(0.35), lineWidth: 0.5)
        )
    }
}
