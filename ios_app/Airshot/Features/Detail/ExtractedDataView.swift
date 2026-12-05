import SwiftUI

struct ExtractedDataView: View {
    let data: [String: AnyCodable]

    private let hiddenKeys: Set<String> = ["raw_text", "ocr_text", "debug", "confidence", "embedding", "url"]

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            ForEach(displayKeys, id: \.self) { key in
                HStack(alignment: .top, spacing: AppSpacing.sm) {
                    Image(systemName: iconForKey(key))
                        .font(.system(size: 12))
                        .foregroundColor(AppColors.accentPrimary)
                        .frame(width: 16, alignment: .center)
                        .padding(.top, 2)

                    Text(formatKey(key))
                        .font(AppTypography.caption)
                        .foregroundColor(AppColors.textSecondary)
                        .frame(width: 80, alignment: .leading)

                    formattedValueView(key: key, value: data[key])
                    Spacer()
                }
            }
        }
        .padding(AppSpacing.cardPadding)
        .background(
            RoundedRectangle(cornerRadius: AppSpacing.smallCornerRadius)
                .fill(.ultraThinMaterial)
        )
        .overlay(
            RoundedRectangle(cornerRadius: AppSpacing.smallCornerRadius)
                .stroke(.white.opacity(0.1), lineWidth: 0.5)
        )
    }

    @ViewBuilder
    private func formattedValueView(key: String, value: AnyCodable?) -> some View {
        let text = formatValue(key: key, value: value)

        if key.contains("price") || key == "cost" || key == "total" {
            Text(text)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundColor(AppColors.textPrimary)
        } else if key == "in_stock" {
            if case .bool(let b) = value {
                HStack(spacing: 4) {
                    Circle()
                        .fill(b ? AppColors.success : AppColors.danger)
                        .frame(width: 6, height: 6)
                    Text(b ? "In Stock" : "Out of Stock")
                        .font(AppTypography.body)
                        .foregroundColor(b ? AppColors.success : AppColors.danger)
                }
            } else {
                Text(text)
                    .font(AppTypography.body)
                    .foregroundColor(AppColors.textPrimary)
            }
        } else {
            Text(text)
                .font(AppTypography.body)
                .foregroundColor(AppColors.textPrimary)
        }
    }

    private var displayKeys: [String] {
        data.keys
            .filter { !hiddenKeys.contains($0) }
            .sorted { priorityOrder($0) < priorityOrder($1) }
    }

    private func priorityOrder(_ key: String) -> Int {
        let order = ["name", "title", "brand", "retailer", "price", "original_price", "discount",
                     "color", "size", "features", "in_stock",
                     "airline", "flight_number", "departure", "arrival", "date", "departure_time",
                     "arrival_time", "passenger", "seat", "class", "booking_ref", "terminal",
                     "time", "author", "publication", "reading_time", "topic",
                     "cuisine", "ingredients", "servings", "prep_time", "cook_time", "difficulty",
                     "event_name", "venue", "address", "tickets",
                     "store", "total", "items", "payment", "tax", "location"]
        if let idx = order.firstIndex(of: key) { return idx }
        return 100
    }

    private func iconForKey(_ key: String) -> String {
        switch key {
        case "price", "total", "cost", "original_price": return "dollarsign.circle"
        case "retailer", "store": return "building.2"
        case "brand": return "tag"
        case "color": return "paintpalette"
        case "size": return "ruler"
        case "features": return "star"
        case "in_stock": return "shippingbox"
        case "airline": return "airplane"
        case "flight_number": return "number"
        case "departure": return "arrow.up.right"
        case "arrival": return "arrow.down.left"
        case "date": return "calendar"
        case "departure_time", "arrival_time", "time": return "clock"
        case "passenger": return "person"
        case "seat": return "chair"
        case "class": return "star.circle"
        case "booking_ref": return "ticket"
        case "terminal": return "door.left.hand.open"
        case "author": return "pencil"
        case "publication": return "newspaper"
        case "reading_time": return "clock"
        case "topic": return "text.magnifyingglass"
        case "cuisine": return "globe"
        case "ingredients": return "carrot"
        case "servings": return "person.2"
        case "prep_time", "cook_time": return "timer"
        case "difficulty": return "gauge.medium"
        case "event_name": return "star.fill"
        case "venue": return "mappin"
        case "address": return "map"
        case "tickets": return "ticket"
        case "items": return "list.bullet"
        case "payment": return "creditcard"
        case "tax": return "percent"
        case "discount": return "arrow.down.circle"
        default: return "info.circle"
        }
    }

    private func formatKey(_ key: String) -> String {
        let mapped: [String: String] = [
            "price": "Price",
            "original_price": "Was",
            "cook_time": "Cook Time",
            "prep_time": "Prep Time",
            "source_url": "Link",
            "departure": "From",
            "arrival": "To",
            "flight_number": "Flight",
            "departure_time": "Departs",
            "arrival_time": "Arrives",
            "booking_ref": "Booking",
            "reading_time": "Read Time",
            "event_name": "Event",
            "in_stock": "Availability",
        ]
        return mapped[key] ?? key.replacingOccurrences(of: "_", with: " ").capitalized
    }

    private func formatValue(key: String, value: AnyCodable?) -> String {
        guard let value else { return "\u{2014}" }

        if key.contains("price") || key == "cost" || key == "total" {
            if case .double(let d) = value { return formatCurrency(d) }
            if case .int(let i) = value { return formatCurrency(Double(i)) }
            if case .string(let s) = value { return s }
        }

        if key.contains("date") || key == "departure_date" || key == "arrival_date" {
            if case .string(let s) = value { return formatDateString(s) }
        }

        if key == "discount" {
            if case .double(let d) = value { return "\(Int(d))% off" }
            if case .int(let i) = value { return "\(i)% off" }
        }

        if case .array(let arr) = value {
            let items = arr.compactMap { item -> String? in
                if case .string(let s) = item { return s }
                return nil
            }
            if !items.isEmpty { return items.joined(separator: ", ") }
        }

        switch value {
        case .string(let s): return s
        case .double(let d):
            if d == d.rounded() { return "\(Int(d))" }
            return String(format: "%.2f", d)
        case .int(let i): return "\(i)"
        case .bool(let b): return b ? "Yes" : "No"
        default: return "\u{2014}"
        }
    }

    private func formatCurrency(_ amount: Double) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = "USD"
        return formatter.string(from: NSNumber(value: amount)) ?? "$\(String(format: "%.2f", amount))"
    }

    private func formatDateString(_ str: String) -> String {
        let isoFormatter = ISO8601DateFormatter()
        isoFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = isoFormatter.date(from: str) {
            return date.formatted(date: .abbreviated, time: .omitted)
        }
        isoFormatter.formatOptions = [.withInternetDateTime]
        if let date = isoFormatter.date(from: str) {
            return date.formatted(date: .abbreviated, time: .omitted)
        }
        let formats = ["yyyy-MM-dd", "MM/dd/yyyy", "dd/MM/yyyy"]
        let parser = DateFormatter()
        for fmt in formats {
            parser.dateFormat = fmt
            if let date = parser.date(from: str) {
                return date.formatted(date: .abbreviated, time: .omitted)
            }
        }
        return str
    }
}
