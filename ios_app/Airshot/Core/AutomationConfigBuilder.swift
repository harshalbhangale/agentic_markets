import Foundation

enum AutomationConfigBuilder {

    static func build(
        type: String,
        extractedData: [String: AnyCodable]?,
        screenshot: Screenshot
    ) -> [String: AnyCodable] {
        var config: [String: AnyCodable]
        switch type {
        case "price_watch":
            config = buildPriceWatch(extractedData: extractedData, screenshot: screenshot)
        case "restock":
            config = buildRestock(extractedData: extractedData, screenshot: screenshot)
        case "flight_status":
            config = buildFlightStatus(extractedData: extractedData, screenshot: screenshot)
        default:
            config = buildGeneric(extractedData: extractedData, screenshot: screenshot)
        }
        // Always include the screenshot image path for card thumbnails
        config["image_path"] = .string(screenshot.imagePath)
        return config
    }

    // MARK: - Price Watch

    private static func buildPriceWatch(
        extractedData: [String: AnyCodable]?,
        screenshot: Screenshot
    ) -> [String: AnyCodable] {
        var config: [String: AnyCodable] = [:]

        if let name = extractedData?["product_name"] {
            config["product_name"] = name
        } else if let title = screenshot.title {
            config["product_name"] = .string(title)
        } else {
            config["product_name"] = .string("Unknown Product")
        }

        let priceValue = extractedData?["price"]
            ?? extractedData?["current_price"]
            ?? extractedData?["live_price"]
        config["current_price"] = priceValue ?? .string("Unknown")

        config["target"] = .string("any_drop")

        if let retailer = extractedData?["retailer"] ?? extractedData?["store"] {
            config["retailer"] = retailer
        } else {
            config["retailer"] = .string("Unknown")
        }

        if let url = screenshot.sourceUrl {
            config["url"] = .string(url)
        }

        config["check_frequency"] = .string("daily")

        if let currency = extractedData?["live_currency"] ?? extractedData?["currency"] {
            config["currency"] = currency
        } else {
            config["currency"] = .string("USD")
        }

        return config
    }

    // MARK: - Restock

    private static func buildRestock(
        extractedData: [String: AnyCodable]?,
        screenshot: Screenshot
    ) -> [String: AnyCodable] {
        var config: [String: AnyCodable] = [:]

        if let name = extractedData?["product_name"] {
            config["product_name"] = name
        } else if let title = screenshot.title {
            config["product_name"] = .string(title)
        } else {
            config["product_name"] = .string("Unknown Product")
        }

        config["retailer"] = extractedData?["retailer"] ?? .string("Unknown")

        if let url = screenshot.sourceUrl {
            config["url"] = .string(url)
        }

        config["check_frequency"] = .string("daily")

        return config
    }

    // MARK: - Flight Status

    private static func buildFlightStatus(
        extractedData: [String: AnyCodable]?,
        screenshot: Screenshot
    ) -> [String: AnyCodable] {
        var config: [String: AnyCodable] = [:]

        if let flightNum = extractedData?["flight_number"] {
            let airline = extractedData?["airline"]?.stringValue ?? ""
            let flightStr = flightNum.stringValue ?? ""
            config["product_name"] = .string("Flight \(flightStr) · \(airline)")
        } else if let title = screenshot.title {
            config["product_name"] = .string(title)
        } else {
            config["product_name"] = .string("Unknown Flight")
        }

        config["flight_number"] = extractedData?["flight_number"]
        config["airline"] = extractedData?["airline"]
        config["date"] = extractedData?["date"]
        config["departure"] = extractedData?["departure"]
        config["arrival"] = extractedData?["arrival"]
        config["passenger"] = extractedData?["passenger"]
        config["check_frequency"] = .string("hourly")

        return config
    }

    // MARK: - Generic fallback

    private static func buildGeneric(
        extractedData: [String: AnyCodable]?,
        screenshot: Screenshot
    ) -> [String: AnyCodable] {
        var config: [String: AnyCodable] = [:]
        if let title = screenshot.title {
            config["product_name"] = .string(title)
        } else {
            config["product_name"] = .string("Automation")
        }
        config["check_frequency"] = .string("daily")
        return config
    }
}
