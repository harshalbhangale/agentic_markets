import Foundation

// MARK: - Action Component (A2UI-inspired dynamic UI)

enum ActionComponent: Identifiable, Decodable {
    case header(HeaderData)
    case text(TextData)
    case checklist(ChecklistData)
    case dataCard(DataCardData)
    case linkButton(LinkButtonData)
    case actionButton(ActionButtonData)
    case tip(TipData)
    case divider
    case comparisonTable(ComparisonTableData)
    case mapLink(MapLinkData)
    // Rich visualization components
    case priceChart(PriceChartData)
    case imageCarousel(ImageCarouselData)
    case progressGauge(ProgressGaugeData)
    case timeline(TimelineData)
    // Input components (two-phase agentic flow)
    case numberInput(NumberInputData)
    case textInput(TextInputData)
    case selectInput(SelectInputData)

    var id: String {
        switch self {
        case .header(let d): return "header-\(d.text.hashValue)"
        case .text(let d): return "text-\(d.text.hashValue)"
        case .checklist(let d): return "checklist-\(d.items.count)-\(d.items.first?.label.hashValue ?? 0)"
        case .dataCard(let d): return "datacard-\(d.title.hashValue)"
        case .linkButton(let d): return "link-\(d.url.hashValue)"
        case .actionButton(let d): return "action-\(d.actionType.hashValue)"
        case .tip(let d): return "tip-\(d.text.hashValue)"
        case .divider: return "divider-\(UUID().uuidString)"
        case .comparisonTable(let d): return "table-\(d.headers.count)-\(d.rows.count)"
        case .mapLink(let d): return "map-\(d.address.hashValue)"
        case .priceChart(let d): return "pricechart-\(d.title.hashValue)"
        case .imageCarousel(let d): return "carousel-\(d.screenshotIds.count)"
        case .progressGauge(let d): return "gauge-\(d.label.hashValue)"
        case .timeline(let d): return "timeline-\(d.items.count)"
        case .numberInput(let d): return "number-\(d.id)"
        case .textInput(let d): return "text-input-\(d.id)"
        case .selectInput(let d): return "select-\(d.id)"
        }
    }

    // MARK: - Associated Data Types

    struct HeaderData: Decodable {
        let text: String
        let icon: String?
    }

    struct TextData: Decodable {
        let text: String
        let style: String?  // "body", "caption", "bold"
    }

    struct ChecklistItem: Decodable, Identifiable {
        let label: String
        let checked: Bool
        let subtitle: String?

        var id: String { label }
    }

    struct ChecklistData: Decodable {
        let items: [ChecklistItem]
    }

    struct DataRow: Decodable, Identifiable {
        let label: String
        let value: String
        let icon: String?

        var id: String { label }
    }

    struct DataCardData: Decodable {
        let title: String
        let rows: [DataRow]
    }

    struct LinkButtonData: Decodable {
        let text: String
        let url: String
        let icon: String?
    }

    struct ActionButtonData: Decodable {
        let text: String
        let actionType: String
        let icon: String?

        enum CodingKeys: String, CodingKey {
            case text, icon
            case actionType = "action_type"
        }
    }

    struct TipData: Decodable {
        let text: String
        let icon: String?
    }

    struct ComparisonTableData: Decodable {
        let headers: [String]
        let rows: [[String]]
    }

    struct MapLinkData: Decodable {
        let address: String
        let label: String?
    }

    // MARK: - Rich Visualization Data Types

    struct PricePoint: Decodable, Identifiable {
        let date: String
        let value: Double
        var id: String { "\(date)-\(value)" }
    }

    struct PriceChartData: Decodable {
        let title: String
        let points: [PricePoint]
        let currency: String?
        let targetPrice: Double?
        enum CodingKeys: String, CodingKey {
            case title, points, currency
            case targetPrice = "target_price"
        }
    }

    struct ImageCarouselData: Decodable {
        let screenshotIds: [String]
        let captions: [String]?
        enum CodingKeys: String, CodingKey {
            case screenshotIds = "screenshot_ids"
            case captions
        }
    }

    struct ProgressGaugeData: Decodable {
        let label: String
        let current: Double
        let target: Double
        let unit: String?
        let subtitle: String?
    }

    struct TimelineItem: Decodable, Identifiable {
        let date: String
        let title: String
        let subtitle: String?
        let icon: String?
        let highlighted: Bool?
        var id: String { "\(date)-\(title)" }
    }

    struct TimelineData: Decodable {
        let items: [TimelineItem]
    }

    // MARK: - Input Data Types

    struct NumberInputData: Decodable {
        let id: String
        let label: String
        let defaultValue: Int
        let min: Int?
        let max: Int?
        let step: Int?

        enum CodingKeys: String, CodingKey {
            case id, label, min, max, step
            case defaultValue = "default_value"
        }
    }

    struct TextInputData: Decodable {
        let id: String
        let label: String
        let placeholder: String?
    }

    struct SelectOption: Decodable, Identifiable {
        let label: String
        let value: String

        var id: String { value }
    }

    struct SelectInputData: Decodable {
        let id: String
        let label: String
        let options: [SelectOption]
        let multiSelect: Bool?

        enum CodingKeys: String, CodingKey {
            case id, label, options
            case multiSelect = "multi_select"
        }
    }

    // MARK: - Decodable

    enum CodingKeys: String, CodingKey {
        case type, text, style, icon, title, items, rows, headers, url, address, label
        case actionType = "action_type"
        case id, placeholder, options
        case defaultValue = "default_value"
        case min, max, step
        case multiSelect = "multi_select"
        // Rich visualization keys
        case points, currency, current, target, unit, subtitle, date, value, highlighted, captions
        case targetPrice = "target_price"
        case screenshotIds = "screenshot_ids"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(String.self, forKey: .type)

        switch type {
        case "header":
            let text = try container.decode(String.self, forKey: .text)
            let icon = try container.decodeIfPresent(String.self, forKey: .icon)
            self = .header(HeaderData(text: text, icon: icon))

        case "text":
            let text = try container.decode(String.self, forKey: .text)
            let style = try container.decodeIfPresent(String.self, forKey: .style)
            self = .text(TextData(text: text, style: style))

        case "checklist":
            let items = try container.decode([ChecklistItem].self, forKey: .items)
            self = .checklist(ChecklistData(items: items))

        case "data_card":
            let title = try container.decode(String.self, forKey: .title)
            let rows = try container.decode([DataRow].self, forKey: .rows)
            self = .dataCard(DataCardData(title: title, rows: rows))

        case "link_button":
            let text = try container.decode(String.self, forKey: .text)
            let url = try container.decode(String.self, forKey: .url)
            let icon = try container.decodeIfPresent(String.self, forKey: .icon)
            self = .linkButton(LinkButtonData(text: text, url: url, icon: icon))

        case "action_button":
            let text = try container.decode(String.self, forKey: .text)
            let actionType = try container.decode(String.self, forKey: .actionType)
            let icon = try container.decodeIfPresent(String.self, forKey: .icon)
            self = .actionButton(ActionButtonData(text: text, actionType: actionType, icon: icon))

        case "tip":
            let text = try container.decode(String.self, forKey: .text)
            let icon = try container.decodeIfPresent(String.self, forKey: .icon)
            self = .tip(TipData(text: text, icon: icon))

        case "divider":
            self = .divider

        case "comparison_table":
            let headers = try container.decode([String].self, forKey: .headers)
            let rows = try container.decode([[String]].self, forKey: .rows)
            self = .comparisonTable(ComparisonTableData(headers: headers, rows: rows))

        case "map_link":
            let address = try container.decode(String.self, forKey: .address)
            let label = try container.decodeIfPresent(String.self, forKey: .label)
            self = .mapLink(MapLinkData(address: address, label: label))

        case "number_input":
            let id = try container.decode(String.self, forKey: .id)
            let label = try container.decode(String.self, forKey: .label)
            let defaultValue = try container.decodeIfPresent(Int.self, forKey: .defaultValue) ?? 1
            let min = try container.decodeIfPresent(Int.self, forKey: .min)
            let max = try container.decodeIfPresent(Int.self, forKey: .max)
            let step = try container.decodeIfPresent(Int.self, forKey: .step)
            self = .numberInput(NumberInputData(id: id, label: label, defaultValue: defaultValue, min: min, max: max, step: step))

        case "text_input":
            let id = try container.decode(String.self, forKey: .id)
            let label = try container.decode(String.self, forKey: .label)
            let placeholder = try container.decodeIfPresent(String.self, forKey: .placeholder)
            self = .textInput(TextInputData(id: id, label: label, placeholder: placeholder))

        case "select_input":
            let id = try container.decode(String.self, forKey: .id)
            let label = try container.decode(String.self, forKey: .label)
            let options = try container.decode([SelectOption].self, forKey: .options)
            let multiSelect = try container.decodeIfPresent(Bool.self, forKey: .multiSelect)
            self = .selectInput(SelectInputData(id: id, label: label, options: options, multiSelect: multiSelect))

        case "price_chart":
            let title = try container.decode(String.self, forKey: .title)
            let points = try container.decode([PricePoint].self, forKey: .points)
            let currency = try container.decodeIfPresent(String.self, forKey: .currency)
            let targetPrice = try container.decodeIfPresent(Double.self, forKey: .targetPrice)
            self = .priceChart(PriceChartData(title: title, points: points, currency: currency, targetPrice: targetPrice))

        case "image_carousel":
            let screenshotIds = try container.decode([String].self, forKey: .screenshotIds)
            let captions = try container.decodeIfPresent([String].self, forKey: .captions)
            self = .imageCarousel(ImageCarouselData(screenshotIds: screenshotIds, captions: captions))

        case "progress_gauge":
            let label = try container.decode(String.self, forKey: .label)
            let current = try container.decode(Double.self, forKey: .current)
            let target = try container.decode(Double.self, forKey: .target)
            let unit = try container.decodeIfPresent(String.self, forKey: .unit)
            let subtitle = try container.decodeIfPresent(String.self, forKey: .subtitle)
            self = .progressGauge(ProgressGaugeData(label: label, current: current, target: target, unit: unit, subtitle: subtitle))

        case "timeline":
            let items = try container.decode([TimelineItem].self, forKey: .items)
            self = .timeline(TimelineData(items: items))

        default:
            // Unknown component types fall back to text
            let text = (try? container.decode(String.self, forKey: .text)) ?? "Unknown component"
            self = .text(TextData(text: text, style: "caption"))
        }
    }
}
