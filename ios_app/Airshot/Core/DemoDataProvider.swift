import Foundation

final class DemoDataProvider {
    static let shared = DemoDataProvider()
    
    private let demoUserId = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    
    // MARK: - Screenshots
    
    lazy var screenshots: [Screenshot] = {
        let now = Date()
        let cal = Calendar.current
        
        return [
            // Processing card (newest - at top)
            Screenshot(
                id: UUID(uuidString: "10000000-0000-0000-0000-000000000010")!,
                userId: demoUserId,
                imagePath: "demo://processing",
                sourceApp: "Safari",
                capturedAt: now,
                processedAt: nil,
                status: "processing",
                category: nil,
                title: nil,
                summary: nil,
                extractedData: nil,
                sourceUrl: nil,
                createdAt: now
            ),
            
            // Nike Air Max 90
            Screenshot(
                id: UUID(uuidString: "10000000-0000-0000-0000-000000000001")!,
                userId: demoUserId,
                imagePath: "demo://product-1",
                sourceApp: "Safari",
                capturedAt: cal.date(byAdding: .minute, value: -12, to: now),
                processedAt: cal.date(byAdding: .minute, value: -11, to: now),
                status: "done",
                category: "product",
                title: "Nike Air Max 90",
                summary: "Classic sneaker in White/Black colorway available on Nike.com",
                extractedData: [
                    "price": .string("$129.99"),
                    "retailer": .string("Nike.com"),
                    "color": .string("White/Black"),
                    "size": .string("Available: 8-13"),
                    "url": .string("https://nike.com/air-max-90"),
                    "brand": .string("Nike"),
                    "in_stock": .bool(true)
                ],
                sourceUrl: "https://nike.com/air-max-90",
                createdAt: cal.date(byAdding: .minute, value: -12, to: now)!
            ),
            
            // AirPods Pro 2
            Screenshot(
                id: UUID(uuidString: "10000000-0000-0000-0000-000000000002")!,
                userId: demoUserId,
                imagePath: "demo://product-2",
                sourceApp: "Safari",
                capturedAt: cal.date(byAdding: .hour, value: -3, to: now),
                processedAt: cal.date(byAdding: .hour, value: -3, to: now),
                status: "done",
                category: "product",
                title: "Apple AirPods Pro 2",
                summary: "Wireless earbuds with Active Noise Cancellation and USB-C charging",
                extractedData: [
                    "price": .string("$249.00"),
                    "retailer": .string("Apple Store"),
                    "color": .string("White"),
                    "features": .string("ANC, Spatial Audio, USB-C"),
                    "url": .string("https://apple.com/airpods-pro"),
                    "brand": .string("Apple")
                ],
                sourceUrl: "https://apple.com/airpods-pro",
                createdAt: cal.date(byAdding: .hour, value: -3, to: now)!
            ),
            
            // Lufthansa Flight
            Screenshot(
                id: UUID(uuidString: "10000000-0000-0000-0000-000000000003")!,
                userId: demoUserId,
                imagePath: "demo://flight",
                sourceApp: "Mail",
                capturedAt: cal.date(byAdding: .hour, value: -5, to: now),
                processedAt: cal.date(byAdding: .hour, value: -5, to: now),
                status: "done",
                category: "flight",
                title: "Flight LH441 · Lufthansa",
                summary: "London Heathrow → Munich · Feb 28, 2026 · Departing 14:30",
                extractedData: [
                    "airline": .string("Lufthansa"),
                    "flight_number": .string("LH441"),
                    "departure": .string("London Heathrow (LHR)"),
                    "arrival": .string("Munich (MUC)"),
                    "date": .string("Feb 28, 2026"),
                    "departure_time": .string("14:30"),
                    "arrival_time": .string("17:15"),
                    "passenger": .string("Sarah Mitchell"),
                    "seat": .string("14A"),
                    "class": .string("Economy"),
                    "booking_ref": .string("XKCD42"),
                    "terminal": .string("Terminal 2")
                ],
                sourceUrl: nil,
                createdAt: cal.date(byAdding: .hour, value: -5, to: now)!
            ),
            
            // React Server Components article
            Screenshot(
                id: UUID(uuidString: "10000000-0000-0000-0000-000000000004")!,
                userId: demoUserId,
                imagePath: "demo://article-1",
                sourceApp: "Safari",
                capturedAt: cal.date(byAdding: .day, value: -1, to: now),
                processedAt: cal.date(byAdding: .day, value: -1, to: now),
                status: "done",
                category: "article",
                title: "React Server Components: A Complete Guide",
                summary: "Deep dive into RSC architecture, streaming, and when to use server vs client components",
                extractedData: [
                    "publication": .string("Medium"),
                    "author": .string("Dan Abramov"),
                    "topic": .string("React, Server Components"),
                    "reading_time": .string("12 min read"),
                    "url": .string("https://medium.com/@dan_abramov/rsc-guide")
                ],
                sourceUrl: "https://medium.com/@dan_abramov/rsc-guide",
                createdAt: cal.date(byAdding: .day, value: -1, to: now)!
            ),
            
            // TypeScript 5.0 article
            Screenshot(
                id: UUID(uuidString: "10000000-0000-0000-0000-000000000005")!,
                userId: demoUserId,
                imagePath: "demo://article-2",
                sourceApp: "Safari",
                capturedAt: cal.date(byAdding: .day, value: -2, to: now),
                processedAt: cal.date(byAdding: .day, value: -2, to: now),
                status: "done",
                category: "article",
                title: "What's New in TypeScript 5.0",
                summary: "Decorators, const type parameters, and all the new features in TS 5.0",
                extractedData: [
                    "publication": .string("dev.to"),
                    "author": .string("Matt Pocock"),
                    "topic": .string("TypeScript"),
                    "reading_time": .string("8 min read"),
                    "url": .string("https://dev.to/mattpocockuk/typescript-5")
                ],
                sourceUrl: "https://dev.to/mattpocockuk/typescript-5",
                createdAt: cal.date(byAdding: .day, value: -2, to: now)!
            ),
            
            // Advanced React Patterns
            Screenshot(
                id: UUID(uuidString: "10000000-0000-0000-0000-000000000006")!,
                userId: demoUserId,
                imagePath: "demo://article-3",
                sourceApp: "Chrome",
                capturedAt: cal.date(byAdding: .day, value: -3, to: now),
                processedAt: cal.date(byAdding: .day, value: -3, to: now),
                status: "done",
                category: "article",
                title: "Advanced React Patterns 2026",
                summary: "Compound components, render props, and custom hooks patterns for scalable apps",
                extractedData: [
                    "publication": .string("kentcdodds.com"),
                    "author": .string("Kent C. Dodds"),
                    "topic": .string("React, Design Patterns"),
                    "reading_time": .string("15 min read"),
                    "url": .string("https://kentcdodds.com/blog/advanced-react-patterns")
                ],
                sourceUrl: "https://kentcdodds.com/blog/advanced-react-patterns",
                createdAt: cal.date(byAdding: .day, value: -3, to: now)!
            ),
            
            // Pasta Carbonara recipe
            Screenshot(
                id: UUID(uuidString: "10000000-0000-0000-0000-000000000007")!,
                userId: demoUserId,
                imagePath: "demo://recipe",
                sourceApp: "Instagram",
                capturedAt: cal.date(byAdding: .day, value: -2, to: now),
                processedAt: cal.date(byAdding: .day, value: -2, to: now),
                status: "done",
                category: "recipe",
                title: "Classic Pasta Carbonara",
                summary: "Traditional Italian carbonara with guanciale, egg yolks, and pecorino romano",
                extractedData: [
                    "cuisine": .string("Italian"),
                    "prep_time": .string("10 min"),
                    "cook_time": .string("20 min"),
                    "servings": .string("4"),
                    "ingredients": .string("Spaghetti, Guanciale, Egg yolks, Pecorino Romano, Black pepper"),
                    "difficulty": .string("Medium")
                ],
                sourceUrl: nil,
                createdAt: cal.date(byAdding: .day, value: -2, to: now)!
            ),
            
            // Coldplay Concert
            Screenshot(
                id: UUID(uuidString: "10000000-0000-0000-0000-000000000008")!,
                userId: demoUserId,
                imagePath: "demo://event",
                sourceApp: "Safari",
                capturedAt: cal.date(byAdding: .day, value: -4, to: now),
                processedAt: cal.date(byAdding: .day, value: -4, to: now),
                status: "done",
                category: "event",
                title: "Coldplay — Music of the Spheres",
                summary: "Live concert at The O2 Arena, London · March 15, 2026 · 7:30 PM",
                extractedData: [
                    "event_name": .string("Coldplay — Music of the Spheres World Tour"),
                    "venue": .string("The O2 Arena"),
                    "address": .string("Peninsula Square, London SE10 0DX"),
                    "date": .string("March 15, 2026"),
                    "time": .string("7:30 PM"),
                    "price": .string("£95.00"),
                    "tickets": .string("2x Standing")
                ],
                sourceUrl: "https://theo2.co.uk/events/coldplay",
                createdAt: cal.date(byAdding: .day, value: -4, to: now)!
            ),
            
            // Starbucks receipt
            Screenshot(
                id: UUID(uuidString: "10000000-0000-0000-0000-000000000009")!,
                userId: demoUserId,
                imagePath: "demo://receipt",
                sourceApp: "Photos",
                capturedAt: cal.date(byAdding: .day, value: -1, to: now),
                processedAt: cal.date(byAdding: .day, value: -1, to: now),
                status: "done",
                category: "receipt",
                title: "Starbucks Receipt",
                summary: "Oat milk latte and blueberry muffin · £12.45",
                extractedData: [
                    "store": .string("Starbucks — King's Cross"),
                    "total": .string("£12.45"),
                    "items": .string("Oat Milk Latte (£5.25), Blueberry Muffin (£3.50), Flat White (£3.70)"),
                    "date": .string("Today"),
                    "payment": .string("Apple Pay"),
                    "tax": .string("£2.08 VAT included")
                ],
                sourceUrl: nil,
                createdAt: cal.date(byAdding: .day, value: -1, to: now)!
            ),
        ]
    }()
    
    // MARK: - Collections
    
    lazy var collections: [ScreenshotCollection] = {
        [
            ScreenshotCollection(
                id: UUID(), userId: demoUserId,
                name: "Shopping List", type: "smart", category: "product",
                icon: "🛍️", createdAt: Date(), itemCount: 2
            ),
            ScreenshotCollection(
                id: UUID(), userId: demoUserId,
                name: "Tech News", type: "smart", category: "article",
                icon: "📰", createdAt: Date(), itemCount: 3
            ),
            ScreenshotCollection(
                id: UUID(), userId: demoUserId,
                name: "Travel", type: "smart", category: "flight",
                icon: "✈️", createdAt: Date(), itemCount: 1
            ),
            ScreenshotCollection(
                id: UUID(), userId: demoUserId,
                name: "Recipes", type: "smart", category: "recipe",
                icon: "🍝", createdAt: Date(), itemCount: 1
            ),
            ScreenshotCollection(
                id: UUID(), userId: demoUserId,
                name: "Events", type: "smart", category: "event",
                icon: "🎶", createdAt: Date(), itemCount: 1
            ),
            ScreenshotCollection(
                id: UUID(), userId: demoUserId,
                name: "Receipts", type: "smart", category: "receipt",
                icon: "🧾", createdAt: Date(), itemCount: 1
            ),
        ]
    }()

    func thumbnailPaths(for category: String) -> [String] {
        switch category {
        case "product": return ["demo://product-1", "demo://product-2"]
        case "article": return ["demo://article-1", "demo://article-2", "demo://article-3"]
        case "flight": return ["demo://flight"]
        case "recipe": return ["demo://recipe"]
        case "event": return ["demo://event"]
        case "receipt": return ["demo://receipt"]
        default: return []
        }
    }
    
    // MARK: - Automations
    
    lazy var automations: [Automation] = {
        let now = Date()
        let cal = Calendar.current

        return [
            // Price Drop Alert — active, checking daily
            Automation(
                id: UUID(), userId: demoUserId,
                screenshotId: UUID(uuidString: "10000000-0000-0000-0000-000000000001")!,
                type: "price_watch",
                status: "active",
                config: [
                    "product_name": .string("Nike Air Max 90"),
                    "current_price": .string("$129.99"),
                    "target": .string("Any drop"),
                    "retailer": .string("Nike.com"),
                    "check_frequency": .string("daily"),
                    "url": .string("https://nike.com/air-max-90")
                ],
                lastCheckedAt: cal.date(byAdding: .hour, value: -2, to: now),
                triggeredAt: nil,
                triggerData: nil,
                expiresAt: nil,
                createdAt: cal.date(byAdding: .minute, value: -10, to: now)!
            ),
            // Flight Status — active, checking hourly
            Automation(
                id: UUID(), userId: demoUserId,
                screenshotId: UUID(uuidString: "10000000-0000-0000-0000-000000000003")!,
                type: "flight_status",
                status: "active",
                config: [
                    "product_name": .string("Flight LH441 · Lufthansa"),
                    "reminder_type": .string("Flight status"),
                    "date": .string("Feb 28, 2026 at 14:30"),
                    "passenger": .string("Sarah Mitchell"),
                    "check_frequency": .string("hourly")
                ],
                lastCheckedAt: cal.date(byAdding: .minute, value: -45, to: now),
                triggeredAt: nil,
                triggerData: nil,
                expiresAt: nil,
                createdAt: cal.date(byAdding: .hour, value: -4, to: now)!
            ),
            // Recipe Saved — completed
            Automation(
                id: UUID(), userId: demoUserId,
                screenshotId: UUID(uuidString: "10000000-0000-0000-0000-000000000007")!,
                type: "save_note",
                status: "completed",
                config: [
                    "product_name": .string("Classic Pasta Carbonara"),
                    "destination": .string("Apple Notes"),
                    "note_title": .string("Saved Recipe")
                ],
                lastCheckedAt: cal.date(byAdding: .hour, value: -3, to: now),
                triggeredAt: cal.date(byAdding: .hour, value: -3, to: now),
                triggerData: nil,
                expiresAt: nil,
                createdAt: cal.date(byAdding: .day, value: -2, to: now)!
            ),
            // AirPods price drop — triggered
            Automation(
                id: UUID(), userId: demoUserId,
                screenshotId: UUID(uuidString: "10000000-0000-0000-0000-000000000002")!,
                type: "price_watch",
                status: "triggered",
                config: [
                    "product_name": .string("Apple AirPods Pro 2"),
                    "current_price": .string("$219.00"),
                    "original_price": .string("$249.00"),
                    "target": .string("Any drop"),
                    "retailer": .string("Apple Store")
                ],
                lastCheckedAt: cal.date(byAdding: .minute, value: -30, to: now),
                triggeredAt: cal.date(byAdding: .minute, value: -30, to: now),
                triggerData: [
                    "new_price": .string("$219.00"),
                    "drop_amount": .string("$30.00"),
                    "drop_percent": .string("12%")
                ],
                expiresAt: nil,
                createdAt: cal.date(byAdding: .day, value: -2, to: now)!
            ),
        ]
    }()
    
    // MARK: - Demo Chat Responses
    
    func demoResponse(for message: String) -> String {
        let lower = message.lowercased()
        
        if lower.contains("product") || lower.contains("saved") || lower.contains("shopping") {
            return """
            You have **2 products** saved recently:

            📱 **Apple AirPods Pro 2** — $249.00 from Apple Store
            _Saved 3 hours ago · Price watch active_

            👟 **Nike Air Max 90** — $129.99 from Nike.com
            _Saved 12 minutes ago · Price watch active_

            💡 The AirPods Pro 2 just dropped to **$219.00** (12% off). Would you like me to open the link?
            """
        }
        
        if lower.contains("travel") || lower.contains("flight") || lower.contains("trip") {
            return """
            I found **1 upcoming flight**:

            ✈️ **Lufthansa LH441** — London → Munich
            📅 Feb 28, 2026 · Departing 14:30 from Terminal 2
            💺 Seat 14A · Booking ref: XKCD42

            ⚠️ This flight is booked for **Sarah Mitchell** (found in your contacts). Would you like to send her the details on WhatsApp?
            """
        }
        
        if lower.contains("article") || lower.contains("react") || lower.contains("typescript") || lower.contains("read") {
            return """
            You've saved **3 articles** about React & TypeScript this week:

            📄 **React Server Components: A Complete Guide** — Dan Abramov, Medium (12 min)
            📄 **What's New in TypeScript 5.0** — Matt Pocock, dev.to (8 min)
            📄 **Advanced React Patterns 2026** — Kent C. Dodds (15 min)

            **Key themes across your articles:**
            1. Server-first rendering is becoming the default in React
            2. TypeScript 5.0's decorator support changes component patterns
            3. Compound components remain the recommended pattern for complex UIs

            Would you like a detailed summary of any of these?
            """
        }
        
        if lower.contains("recipe") || lower.contains("cook") || lower.contains("food") {
            return """
            🍝 You saved a recipe for **Classic Pasta Carbonara**:

            • **Prep:** 10 min · **Cook:** 20 min · **Serves:** 4
            • **Ingredients:** Spaghetti, Guanciale, Egg yolks, Pecorino Romano, Black pepper

            Would you like me to generate a shopping list?
            """
        }
        
        if lower.contains("summarize") || lower.contains("summary") || lower.contains("week") {
            return """
            📊 **Your week in screenshots:**

            • **3 articles** about React/TypeScript — you're deep in frontend research
            • **2 products** tracked — Nike Air Max 90 ($129.99) and AirPods Pro 2 (now $219!)
            • **1 flight** — LH441 to Munich on Feb 28 for Sarah Mitchell
            • **1 recipe** — Pasta Carbonara from Instagram
            • **1 event** — Coldplay at The O2 on March 15

            🔥 **Price alert:** AirPods Pro 2 dropped $30 to $219. Want to grab them?
            """
        }

        if lower.contains("rsc") || lower.contains("migrate") || lower.contains("server component") {
            return """
            Based on your saved articles, here's my take on migrating to RSC:

            **Yes, if:** You're starting a new project or have a Next.js app ready for the App Router. Dan Abramov's guide (which you saved) makes a strong case for streaming and selective hydration.

            **Wait, if:** Your app heavily relies on client-side state. Kent C. Dodds' article notes that compound component patterns need rethinking with RSC boundaries.

            **Key insight from your articles:** TypeScript 5.0's const type parameters (from Matt Pocock's piece) actually pair well with RSC's data-fetching patterns for type-safe server props.

            Would you like me to create a migration checklist based on these articles?
            """
        }
        
        return """
        I looked through your **10 recent screenshots** and here's what I found:

        • 🛍️ 2 products being tracked
        • ✈️ 1 upcoming flight (Feb 28)
        • 📰 3 tech articles
        • 🍝 1 recipe
        • 🎶 1 concert (Mar 15)
        • 🧾 1 receipt

        What would you like to know more about?
        """
    }
    
    // MARK: - Sample Chat
    
    var sampleMessages: [LocalChatMessage] {
        [
            LocalChatMessage(role: "user", content: "What products have I saved?"),
            LocalChatMessage(role: "assistant", content: demoResponse(for: "What products have I saved?")),
        ]
    }
    
    // MARK: - Helpers
    
    func screenshot(for id: UUID) -> Screenshot? {
        screenshots.first { $0.id == id }
    }
    
    func screenshotTitle(for screenshotId: UUID) -> String {
        screenshot(for: screenshotId)?.title ?? "Unknown"
    }

    // MARK: - Collections Helpers

    func screenshotsForCategory(_ category: String) -> [Screenshot] {
        screenshots.filter { $0.category?.lowercased() == category.lowercased() && $0.status == "done" }
    }

    /// Weekly delta: how many screenshots were added in the last 7 days for a category
    func weeklyDelta(for category: String) -> Int {
        let weekAgo = Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? Date()
        return screenshotsForCategory(category).filter { ($0.createdAt ?? Date.distantPast) > weekAgo }.count
    }

    // MARK: - Weekly Digest

    struct DigestHighlight {
        let icon: String
        let text: String
    }

    var demoDigest: (summary: String, highlights: [DigestHighlight]) {
        let total = screenshots.filter { $0.status == "done" }.count
        let categories = Set(screenshots.compactMap { $0.category }).count
        let summary = "You captured \(total) screenshots this week across \(categories) categories."
        let highlights = [
            DigestHighlight(icon: "chart.line.downtrend.xyaxis", text: "AirPods Pro 2 dropped to $219 (12% off)"),
            DigestHighlight(icon: "doc.text", text: "3 articles about React & TypeScript"),
            DigestHighlight(icon: "airplane", text: "Upcoming flight to Munich in 14 days"),
        ]
        return (summary, highlights)
    }

    // MARK: - AI Suggestion

    struct AISuggestion: Identifiable {
        let id = UUID()
        let name: String
        let reason: String
        let categories: [String]
        let screenshotIds: [UUID]
    }

    var demoSuggestion: AISuggestion {
        AISuggestion(
            name: "Munich Trip Planning",
            reason: "Combines your flight booking, event tickets, and a recipe you saved — looks like you're planning a trip",
            categories: ["flight", "event", "recipe"],
            screenshotIds: [
                UUID(uuidString: "10000000-0000-0000-0000-000000000003")!,
                UUID(uuidString: "10000000-0000-0000-0000-000000000008")!,
                UUID(uuidString: "10000000-0000-0000-0000-000000000007")!,
            ]
        )
    }

    // MARK: - Collection Insights

    struct CollectionInsight: Identifiable {
        let id = UUID()
        let icon: String
        let title: String
        let value: String
    }

    func insightsForCategory(_ category: String) -> [CollectionInsight] {
        let items = screenshotsForCategory(category)
        switch category {
        case "product":
            let prices = items.compactMap { $0.extractedData?["price"]?.stringValue }
            let total = prices.compactMap { str -> Double? in
                let cleaned = str.components(separatedBy: CharacterSet(charactersIn: "0123456789.").inverted).joined()
                return Double(cleaned)
            }.reduce(0, +)
            return [
                CollectionInsight(icon: "tag", title: "Total Tracked", value: String(format: "$%.2f", total)),
                CollectionInsight(icon: "chart.line.downtrend.xyaxis", title: "Price Drops", value: "1 product dropped"),
            ]
        case "article":
            let times = items.compactMap { $0.extractedData?["reading_time"]?.stringValue }
            let totalMin = times.compactMap { str -> Int? in
                let cleaned = str.components(separatedBy: CharacterSet.decimalDigits.inverted).joined()
                return Int(cleaned)
            }.reduce(0, +)
            let topics = items.compactMap { $0.extractedData?["topic"]?.stringValue }.joined(separator: ", ")
            return [
                CollectionInsight(icon: "clock", title: "Reading Time", value: "\(totalMin) min total"),
                CollectionInsight(icon: "text.magnifyingglass", title: "Topics", value: topics.isEmpty ? "Various" : String(topics.prefix(40))),
            ]
        case "flight":
            if let flight = items.first {
                let date = flight.extractedData?["date"]?.stringValue ?? "Soon"
                return [
                    CollectionInsight(icon: "airplane.departure", title: "Next Trip", value: date),
                ]
            }
            return []
        case "receipt":
            let totals = items.compactMap { $0.extractedData?["total"]?.stringValue }
            return [
                CollectionInsight(icon: "sterlingsign.circle", title: "Spending", value: totals.first ?? "—"),
            ]
        default:
            return [
                CollectionInsight(icon: "sparkles", title: "Activity", value: "\(items.count) items saved"),
            ]
        }
    }
}
