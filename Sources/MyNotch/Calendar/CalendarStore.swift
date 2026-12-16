import AppKit
import EventKit
import Observation

@MainActor
@Observable
final class CalendarStore {
    private(set) var access: CalendarAccess
    private(set) var calendars: [CalendarInfo] = []
    private(set) var events: [CalendarEvent] = []
    private(set) var meeting: CalendarEvent?
    private(set) var today: Date
    private(set) var selectedDay: Date

    @ObservationIgnored private let source: CalendarSource
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let calendar: () -> Calendar
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var upcoming: [CalendarEvent] = []
    @ObservationIgnored private var noticeTask: Task<Void, Never>?
    @ObservationIgnored private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    init(
        settings: AppSettings,
        source: CalendarSource = EventKitSource(),
        calendar: @escaping () -> Calendar = { .autoupdatingCurrent },
        now: @escaping () -> Date = { .now }
    ) {
        self.settings = settings
        self.source = source
        self.calendar = calendar
        self.now = now
        access = source.access
        today = calendar().startOfDay(for: now())
        selectedDay = calendar().startOfDay(for: now())
    }

    func start() {
        let center = NotificationCenter.default
        let names: [Notification.Name] = [
            .EKEventStoreChanged, .NSCalendarDayChanged, .NSSystemClockDidChange, .NSSystemTimeZoneDidChange,
        ]
        observers = names.map { (center, observe($0, in: center)) }
        let workspace = NSWorkspace.shared.notificationCenter
        observers.append((workspace, observe(NSWorkspace.didWakeNotification, in: workspace)))
        refresh()
    }

    func stop() {
        observers.forEach { center, token in center.removeObserver(token) }
        observers = []
        noticeTask?.cancel()
    }

    func requestAccess() async {
        // A menu bar app is not active on its own, and the system prompt can open behind other windows.
        NSApp?.activate()
        await source.requestAccess()
        refresh()
    }

    func select(_ day: Date) {
        selectedDay = calendar().startOfDay(for: day)
        loadSelectedDay()
    }

    func showToday() {
        refresh()
        select(today)
    }

    func refresh() {
        let latest = source.access
        // A store that was read before access was granted stays empty until it is reset.
        if latest == .granted, access != .granted { source.reset() }
        access = latest

        let currentDay = calendar().startOfDay(for: now())
        if currentDay != today {
            today = currentDay
            selectedDay = currentDay
        }

        calendars = access == .granted ? source.calendars() : []
        loadSelectedDay()
        loadUpcoming()
    }

    private func loadSelectedDay() {
        guard access == .granted, let end = calendar().date(byAdding: .day, value: 1, to: selectedDay) else {
            events = []
            return
        }
        let found = source.events(from: selectedDay, to: end, excluding: settings.hiddenCalendarIDs)
        events = Agenda.events(found, on: selectedDay, calendar: calendar())
    }

    private func loadUpcoming() {
        let moment = now()
        upcoming = access == .granted && settings.meetingNotice
            ? source.events(from: moment, to: moment.addingTimeInterval(24 * 3600), excluding: settings.hiddenCalendarIDs)
            : []
        updateNotice()
    }

    private func updateNotice() {
        noticeTask?.cancel()
        let moment = now()
        let soon = Agenda.startingSoon(upcoming, at: moment)
        if meeting != soon { meeting = soon }
        guard access == .granted, settings.meetingNotice else { return }

        // The cap reloads the 24 hour window long before it runs out.
        let wait = min(Agenda.nextNoticeChange(upcoming, after: moment)?.timeIntervalSince(moment) ?? 3600, 3600)
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait + 0.2))
            guard !Task.isCancelled else { return }
            self?.loadUpcoming()
        }
    }

    private func observe(_ name: Notification.Name, in center: NotificationCenter) -> NSObjectProtocol {
        center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }
}
