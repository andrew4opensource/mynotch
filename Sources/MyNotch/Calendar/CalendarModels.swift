import Foundation

enum CalendarAccess: Sendable {
    case notDetermined, granted, denied, restricted
}

struct CalendarColor: Hashable, Sendable {
    var red: Double
    var green: Double
    var blue: Double

    static let fallback = CalendarColor(red: 0.55, green: 0.55, blue: 0.55)
}

struct CalendarInfo: Identifiable, Equatable, Sendable {
    var id: String
    var title: String
    var account: String
    var color: CalendarColor
}

struct CalendarEvent: Identifiable, Equatable, Sendable {
    var id: String
    var calendarID: String
    var title: String
    var start: Date
    var end: Date
    var isAllDay = false
    var color = CalendarColor.fallback

    func timeText(on day: Date, calendar: Calendar = .current, locale: Locale = .current) -> String {
        let dayStart = calendar.startOfDay(for: day)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart
        if isAllDay || (start <= dayStart && end >= dayEnd) { return "All day" }

        var style = Date.FormatStyle(date: .omitted, time: .shortened)
        style.locale = locale
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        if start < dayStart { return "Until \(end.formatted(style))" }
        if end > dayEnd { return "From \(start.formatted(style))" }
        if end <= start { return start.formatted(style) }
        return "\(start.formatted(style)) – \(end.formatted(style))"
    }
}

struct CalendarAccount: Identifiable, Equatable {
    var name: String
    var calendars: [CalendarInfo]

    var id: String { name }

    static func grouping(_ calendars: [CalendarInfo]) -> [CalendarAccount] {
        Dictionary(grouping: calendars, by: \.account)
            .map { name, calendars in
                CalendarAccount(name: name, calendars: calendars.sorted {
                    $0.title.localizedStandardCompare($1.title) == .orderedAscending
                })
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

enum Agenda {
    static let meetingNotice: TimeInterval = 5 * 60

    static func events(_ events: [CalendarEvent], on day: Date, calendar: Calendar = .current) -> [CalendarEvent] {
        let dayStart = calendar.startOfDay(for: day)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart
        return events
            .filter { $0.start < dayEnd && ($0.end > dayStart || $0.start >= dayStart) }
            .sorted { first, second in
                if first.isAllDay != second.isAllDay { return first.isAllDay }
                if first.start != second.start { return first.start < second.start }
                return first.title.localizedStandardCompare(second.title) == .orderedAscending
            }
    }

    static func startingSoon(_ events: [CalendarEvent], at now: Date) -> CalendarEvent? {
        events
            .filter { !$0.isAllDay && $0.start > now && $0.start.timeIntervalSince(now) <= meetingNotice }
            .min { ($0.start, $0.title) < ($1.start, $1.title) }
    }

    static func nextNoticeChange(_ events: [CalendarEvent], after now: Date) -> Date? {
        events
            .filter { !$0.isAllDay }
            .flatMap { [$0.start.addingTimeInterval(-meetingNotice), $0.start] }
            .filter { $0 > now }
            .min()
    }

    static func minutesLeft(until start: Date, from now: Date) -> Int {
        max(1, Int((start.timeIntervalSince(now) / 60).rounded(.up)))
    }

    static func strip(around day: Date, calendar: Calendar = .current) -> [Date] {
        let middle = calendar.startOfDay(for: day)
        return (-1...1).compactMap { calendar.date(byAdding: .day, value: $0, to: middle) }
    }
}
