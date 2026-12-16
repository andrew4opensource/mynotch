import Foundation
import Testing
@testable import MyNotch

@MainActor
private final class FakeCalendarSource: CalendarSource {
    var access = CalendarAccess.granted
    var allEvents: [CalendarEvent] = []
    var resets = 0

    func requestAccess() async { access = .granted }
    func reset() { resets += 1 }
    func calendars() -> [CalendarInfo] { [] }

    func events(from start: Date, to end: Date, excluding hidden: Set<String>) -> [CalendarEvent] {
        allEvents.filter { $0.start < end && $0.end > start && !hidden.contains($0.calendarID) }
    }
}

@MainActor
private final class Clock {
    var now: Date
    init(_ now: Date) { self.now = now }
}

private let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}()

private func date(_ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
    utc.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
}

private func event(_ title: String, _ start: Date, _ end: Date, allDay: Bool = false, calendar: String = "work") -> CalendarEvent {
    CalendarEvent(id: title, calendarID: calendar, title: title, start: start, end: end, isAllDay: allDay)
}

struct CalendarTests {
    @Test func dayListsAllDayFirstThenByStartAndIgnoresOtherDays() {
        let events = [
            event("Late", date(7, 15), date(7, 16)),
            event("Early", date(7, 9), date(7, 10)),
            event("Holiday", date(7), date(7, 23, 59), allDay: true),
            event("Overnight", date(6, 23), date(7, 1)),
            event("Ended at midnight", date(6, 22), date(7)),
            event("Tomorrow", date(8), date(8, 1)),
            event("Instant", date(7), date(7)),
        ]
        #expect(Agenda.events(events, on: date(7, 12), calendar: utc).map(\.title)
            == ["Holiday", "Overnight", "Instant", "Early", "Late"])
    }

    @Test func timeTextCoversAllDayAndEventsCrossingMidnight() {
        let locale = Locale(identifier: "en_GB")
        func text(_ event: CalendarEvent) -> String {
            event.timeText(on: date(7), calendar: utc, locale: locale)
        }
        #expect(text(event("a", date(7), date(7, 23, 59), allDay: true)) == "All day")
        #expect(text(event("b", date(6, 9), date(9, 9))) == "All day")
        #expect(text(event("c", date(7, 9), date(7, 10, 30))) == "9:00 – 10:30")
        #expect(text(event("d", date(6, 23), date(7, 1))) == "Until 1:00")
        #expect(text(event("e", date(7, 23), date(8, 1))) == "From 23:00")
        #expect(text(event("f", date(7, 9), date(7, 9))) == "9:00")
    }

    @Test func noticeCoversTheLastFiveMinutesBeforeATimedEvent() {
        let meeting = event("Standup", date(7, 10), date(7, 10, 15))
        let allDay = event("Holiday", date(7, 10), date(7, 23), allDay: true)
        let events = [allDay, meeting]
        #expect(Agenda.startingSoon(events, at: date(7, 9, 54)) == nil)
        #expect(Agenda.startingSoon(events, at: date(7, 9, 55)) == meeting)
        #expect(Agenda.startingSoon(events, at: date(7, 10)) == nil)
        #expect(Agenda.nextNoticeChange(events, after: date(7, 9)) == date(7, 9, 55))
        #expect(Agenda.nextNoticeChange(events, after: date(7, 9, 55)) == date(7, 10))
        #expect(Agenda.nextNoticeChange(events, after: date(7, 10)) == nil)
        #expect(Agenda.minutesLeft(until: date(7, 10), from: date(7, 9, 55)) == 5)
        #expect(Agenda.minutesLeft(until: date(7, 10), from: date(7, 9, 59).addingTimeInterval(50)) == 1)
    }

    @Test func stripPutsTheSelectedDayBetweenItsNeighbours() {
        #expect(Agenda.strip(around: date(1, 13), calendar: utc) == [
            utc.date(from: DateComponents(year: 2026, month: 11, day: 30))!, date(1), date(2),
        ])
    }

    @Test func calendarsAreGroupedByAccountInNameOrder() {
        func info(_ title: String, _ account: String) -> CalendarInfo {
            CalendarInfo(id: title, title: title, account: account, color: .fallback)
        }
        let accounts = CalendarAccount.grouping([info("Work", "iCloud"), info("Team", "Google"), info("Home", "iCloud")])
        #expect(accounts.map(\.name) == ["Google", "iCloud"])
        #expect(accounts.last?.calendars.map(\.title) == ["Home", "Work"])
    }

    @Test func meetingOutranksAgentWorkAndMusicButNotApproval() {
        let meeting = ClosedActivity.meeting(isStartingSoon: true)
        let music = ClosedActivity.music(isPlaying: true)
        #expect(ClosedActivity.shown(among: [music, ClosedActivity.agent(.working), meeting]) == .timeSensitive)
        #expect(ClosedActivity.shown(among: [ClosedActivity.agent(.needsApproval), meeting]) == .agentApproval)
        #expect(ClosedActivity.meeting(isStartingSoon: false) == nil)
    }
}

@MainActor
struct CalendarStoreTests {
    private let source = FakeCalendarSource()
    private let clock = Clock(date(7, 9, 57))
    private let settings: AppSettings

    init() {
        let suite = "CalendarStoreTests-\(UUID().uuidString)"
        settings = AppSettings(defaults: UserDefaults(suiteName: suite)!)
        source.allEvents = [
            event("Standup", date(7, 10), date(7, 10, 15)),
            event("Review", date(8, 14), date(8, 15), calendar: "home"),
        ]
    }

    private func makeStore() -> CalendarStore {
        let store = CalendarStore(settings: settings, source: source, calendar: { utc }, now: { [clock] in clock.now })
        store.refresh()
        return store
    }

    @Test func showsTodayAndTheUpcomingMeeting() {
        let store = makeStore()
        #expect(store.events.map(\.title) == ["Standup"])
        #expect(store.meeting?.title == "Standup")
        store.select(date(8))
        #expect(store.events.map(\.title) == ["Review"])
        store.showToday()
        #expect(store.selectedDay == date(7))
    }

    @Test func hiddenCalendarsAndTheNoticeSettingAreHonoured() {
        let store = makeStore()
        settings.setCalendar("work", shown: false)
        store.refresh()
        #expect(store.events.isEmpty)
        #expect(store.meeting == nil)

        settings.setCalendar("work", shown: true)
        settings.meetingNotice = false
        store.refresh()
        #expect(store.events.count == 1)
        #expect(store.meeting == nil)
    }

    @Test func aNewDayMovesTheSelectionToIt() {
        let store = makeStore()
        clock.now = date(8, 0, 1)
        store.refresh()
        #expect(store.today == date(8))
        #expect(store.selectedDay == date(8))
        #expect(store.events.map(\.title) == ["Review"])
    }

    @Test func nothingIsReadWithoutAccessAndTheStoreIsResetOnceGranted() async {
        source.access = .notDetermined
        let store = makeStore()
        #expect(store.events.isEmpty)
        #expect(store.meeting == nil)

        await store.requestAccess()
        #expect(source.resets == 1)
        #expect(store.events.map(\.title) == ["Standup"])

        source.access = .denied
        store.refresh()
        #expect(store.access == .denied)
        #expect(store.events.isEmpty)
        #expect(store.meeting == nil)
    }
}
