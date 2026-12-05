import SwiftUI
import Charts

struct PriceChartView: View {
    let data: ActionComponent.PriceChartData
    @Environment(\.colorScheme) private var colorScheme

    private var currencySymbol: String {
        switch data.currency?.uppercased() {
        case "USD": return "$"
        case "EUR": return "€"
        case "GBP": return "£"
        default: return data.currency ?? "$"
        }
    }

    private var parsedPoints: [(date: Date, value: Double)] {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return data.points.compactMap { point in
            guard let date = formatter.date(from: point.date) else { return nil }
            return (date: date, value: point.value)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text(data.title)
                .font(AppTypography.caption.weight(.semibold))
                .foregroundColor(AppColors.textSecondary)
                .textCase(.uppercase)

            if parsedPoints.count >= 2 {
                Chart {
                    ForEach(parsedPoints, id: \.date) { point in
                        LineMark(
                            x: .value("Date", point.date),
                            y: .value("Price", point.value)
                        )
                        .foregroundStyle(AppColors.accentPrimary)
                        .interpolationMethod(.catmullRom)

                        AreaMark(
                            x: .value("Date", point.date),
                            y: .value("Price", point.value)
                        )
                        .foregroundStyle(
                            .linearGradient(
                                colors: [AppColors.accentPrimary.opacity(0.2), .clear],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .interpolationMethod(.catmullRom)
                    }

                    if let target = data.targetPrice {
                        RuleMark(y: .value("Target", target))
                            .foregroundStyle(AppColors.success)
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [5, 3]))
                            .annotation(position: .top, alignment: .trailing) {
                                Text("Target \(currencySymbol)\(target, specifier: "%.2f")")
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundColor(AppColors.success)
                            }
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading) { value in
                        AxisValueLabel {
                            if let v = value.as(Double.self) {
                                Text("\(currencySymbol)\(v, specifier: "%.0f")")
                                    .font(.system(size: 10))
                                    .foregroundColor(AppColors.textTertiary)
                            }
                        }
                    }
                }
                .chartXAxis {
                    AxisMarks { value in
                        AxisValueLabel {
                            if let date = value.as(Date.self) {
                                Text(date, format: .dateTime.month(.abbreviated).day())
                                    .font(.system(size: 10))
                                    .foregroundColor(AppColors.textTertiary)
                            }
                        }
                    }
                }
                .frame(height: 180)
            } else {
                Text("Not enough data points for chart")
                    .font(AppTypography.caption)
                    .foregroundColor(AppColors.textTertiary)
                    .frame(height: 60)
            }

            if let latest = parsedPoints.last {
                HStack {
                    Text("Latest:")
                        .font(AppTypography.caption)
                        .foregroundColor(AppColors.textSecondary)
                    Text("\(currencySymbol)\(latest.value, specifier: "%.2f")")
                        .font(AppTypography.body.weight(.semibold))
                        .foregroundColor(AppColors.textPrimary)
                    Spacer()
                    if parsedPoints.count >= 2, let first = parsedPoints.first {
                        let change = latest.value - first.value
                        let isDown = change < 0
                        HStack(spacing: 2) {
                            Image(systemName: isDown ? "arrow.down.right" : "arrow.up.right")
                                .font(.system(size: 10, weight: .bold))
                            Text("\(currencySymbol)\(abs(change), specifier: "%.2f")")
                                .font(AppTypography.caption.weight(.semibold))
                        }
                        .foregroundColor(isDown ? AppColors.success : AppColors.danger)
                    }
                }
            }
        }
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
