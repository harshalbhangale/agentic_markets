import EventKit
import UserNotifications

@MainActor
final class CalendarService {
    static let shared = CalendarService()
    private let eventStore = EKEventStore()

    enum CalendarError: LocalizedError {
        case accessDenied
        case dateParsingFailed
        case saveFailed(String)
        case reminderInPast

        var errorDescription: String? {
            switch self {
            case .accessDenied:
                return "Calendar access denied. Go to Settings > Airshot to enable."
            case .dateParsingFailed:
                return "Could not parse the flight date and time."
            case .saveFailed(let msg):
                return msg
            case .reminderInPast:
                return "The departure reminder time has already passed."
            }
        }
    }

    // MARK: - Add Flight to Calendar

    func addFlightToCalendar(extractedData: [String: AnyCodable]?) async throws {
        let granted: Bool
        if #available(iOS 17.0, *) {
            granted = try await eventStore.requestFullAccessToEvents()
        } else {
            granted = try await eventStore.requestAccess(to: .event)
        }
        guard granted else { throw CalendarError.accessDenied }

        guard let departureDate = FlightDateParser.parseDeparture(from: extractedData) else {
            throw CalendarError.dateParsingFailed
        }

        let event = EKEvent(eventStore: eventStore)

        let flightNumber = extractedData?["flight_number"]?.stringValue ?? "Unknown"
        let airline = extractedData?["airline"]?.stringValue ?? ""
        event.title = airline.isEmpty ? "Flight \(flightNumber)" : "Flight \(flightNumber) · \(airline)"

        event.startDate = departureDate
        if let arrivalDate = FlightDateParser.parseArrival(from: extractedData) {
            event.endDate = arrivalDate
        } else {
            event.endDate = departureDate.addingTimeInterval(2.5 * 3600)
        }

        event.location = extractedData?["departure"]?.stringValue

        var notes: [String] = []
        if let dep = extractedData?["departure"]?.stringValue,
           let arr = extractedData?["arrival"]?.stringValue {
            notes.append("\(dep) → \(arr)")
        }
        if let passenger = extractedData?["passenger"]?.stringValue { notes.append("Passenger: \(passenger)") }
        if let seat = extractedData?["seat"]?.stringValue { notes.append("Seat: \(seat)") }
        if let cls = extractedData?["class"]?.stringValue { notes.append("Class: \(cls)") }
        if let terminal = extractedData?["terminal"]?.stringValue { notes.append("Terminal: \(terminal)") }
        if let gate = extractedData?["gate"]?.stringValue { notes.append("Gate: \(gate)") }
        if let ref = extractedData?["booking_ref"]?.stringValue { notes.append("Booking Ref: \(ref)") }
        event.notes = notes.joined(separator: "\n")

        event.addAlarm(EKAlarm(relativeOffset: -2 * 3600)) // 2 hours before
        event.calendar = eventStore.defaultCalendarForNewEvents

        do {
            try eventStore.save(event, span: .thisEvent)
        } catch {
            throw CalendarError.saveFailed(error.localizedDescription)
        }
    }

    // MARK: - Schedule Departure Reminder

    func scheduleDepartureReminder(extractedData: [String: AnyCodable]?) async throws {
        guard let departureDate = FlightDateParser.parseDeparture(from: extractedData) else {
            throw CalendarError.dateParsingFailed
        }

        let reminderDate = departureDate.addingTimeInterval(-3 * 3600)
        guard reminderDate > Date() else { throw CalendarError.reminderInPast }

        let flightNumber = extractedData?["flight_number"]?.stringValue ?? "Unknown"
        let departure = extractedData?["departure"]?.stringValue ?? ""
        let arrival = extractedData?["arrival"]?.stringValue ?? ""
        let departureTime = extractedData?["departure_time"]?.stringValue ?? ""

        let content = UNMutableNotificationContent()
        content.title = "Flight \(flightNumber) departing soon"
        content.body = "\(departure) → \(arrival) at \(departureTime)"
        content.sound = .default

        let components = Calendar.current.dateComponents(
            [.year, .month, .day, .hour, .minute],
            from: reminderDate
        )
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)

        let request = UNNotificationRequest(
            identifier: "flight-reminder-\(flightNumber)",
            content: content,
            trigger: trigger
        )

        try await UNUserNotificationCenter.current().add(request)
    }
}

// MARK: - Flight Date Parser

enum FlightDateParser {
    static func parseDeparture(from extractedData: [String: AnyCodable]?) -> Date? {
        guard let dateStr = extractedData?["date"]?.stringValue else { return nil }
        let timeStr = extractedData?["departure_time"]?.stringValue ?? "12:00"
        return parseDateTime(dateString: dateStr, timeString: timeStr)
    }

    static func parseArrival(from extractedData: [String: AnyCodable]?) -> Date? {
        guard let dateStr = extractedData?["date"]?.stringValue,
              let timeStr = extractedData?["arrival_time"]?.stringValue else { return nil }
        return parseDateTime(dateString: dateStr, timeString: timeStr)
    }

    private static func parseDateTime(dateString: String, timeString: String) -> Date? {
        let combined = "\(dateString) \(timeString)"

        let formats = [
            "MMM d, yyyy HH:mm",
            "MMMM d, yyyy HH:mm",
            "MMM dd, yyyy HH:mm",
            "yyyy-MM-dd HH:mm",
            "dd MMM yyyy HH:mm",
            "ddMMM HH:mm",           // "25JUL 10:30" (boarding pass style)
            "MM/dd/yyyy HH:mm",
            "MMM d, yyyy h:mm a",
            "MMMM d, yyyy h:mm a",
        ]

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")

        for format in formats {
            formatter.dateFormat = format
            if let date = formatter.date(from: combined) {
                return date
            }
        }

        // Try boarding pass style without year (e.g. "25JUL 10:30")
        // Assume current or next year
        let currentYear = Calendar.current.component(.year, from: Date())
        let withYear = "\(dateString)\(currentYear) \(timeString)"
        formatter.dateFormat = "ddMMMyyyy HH:mm"
        if let date = formatter.date(from: withYear) {
            return date < Date()
                ? Calendar.current.date(byAdding: .year, value: 1, to: date)
                : date
        }

        return nil
    }
}
