import AppKit
@preconcurrency import EventKit

@MainActor
protocol CalendarSource: AnyObject {
    var access: CalendarAccess { get }
    func requestAccess() async
    func reset()
    func calendars() -> [CalendarInfo]
    func events(from start: Date, to end: Date, excluding hidden: Set<String>) -> [CalendarEvent]
}

@MainActor
final class EventKitSource: CalendarSource {
    private let store = EKEventStore()

    var access: CalendarAccess {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .notDetermined: .notDetermined
        case .fullAccess: .granted
        case .restricted: .restricted
        default: .denied
        }
    }

    func requestAccess() async {
        do {
            _ = try await store.requestFullAccessToEvents()
        } catch {
            NSLog("mynotch could not request calendar access: \(error)")
        }
    }

    func reset() {
        store.reset()
    }

    func calendars() -> [CalendarInfo] {
        store.calendars(for: .event).map { calendar in
            CalendarInfo(
                id: calendar.calendarIdentifier,
                title: calendar.title,
                account: calendar.source?.title ?? "Other",
                color: Self.color(calendar)
            )
        }
    }

    func events(from start: Date, to end: Date, excluding hidden: Set<String>) -> [CalendarEvent] {
        let shown = store.calendars(for: .event).filter { !hidden.contains($0.calendarIdentifier) }
        // EventKit reads an empty calendar list as "every calendar".
        guard !shown.isEmpty else { return [] }
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: shown)
        return store.events(matching: predicate).compactMap { event in
            guard let calendar = event.calendar, event.status != .canceled, !Self.isDeclined(event) else { return nil }
            return CalendarEvent(
                id: "\(event.calendarItemIdentifier)@\(event.startDate.timeIntervalSinceReferenceDate)",
                calendarID: calendar.calendarIdentifier,
                title: event.title?.isEmpty == false ? event.title : "No title",
                start: event.startDate,
                end: event.endDate,
                isAllDay: event.isAllDay,
                color: Self.color(calendar)
            )
        }
    }

    private static func isDeclined(_ event: EKEvent) -> Bool {
        event.attendees?.contains { $0.isCurrentUser && $0.participantStatus == .declined } ?? false
    }

    private static func color(_ calendar: EKCalendar) -> CalendarColor {
        guard let color = calendar.color?.usingColorSpace(.sRGB) else { return .fallback }
        return CalendarColor(red: color.redComponent, green: color.greenComponent, blue: color.blueComponent)
    }
}
