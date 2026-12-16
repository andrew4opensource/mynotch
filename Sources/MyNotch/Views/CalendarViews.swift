import SwiftUI

extension CalendarColor {
    var color: Color { Color(.sRGB, red: red, green: green, blue: blue) }
}

enum CalendarPrivacySettings {
    static func open() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!)
    }
}

struct CalendarWidget: View {
    let store: CalendarStore

    var body: some View {
        switch store.access {
        case .granted:
            VStack(spacing: 6) {
                dateStrip
                agenda
            }
            .padding(.horizontal, 10)
        case .notDetermined:
            message("calendar", "See today's events") {
                Button("Allow Access") {
                    Task { await store.requestAccess() }
                }
            }
        case .denied:
            message("calendar.badge.exclamationmark", "Calendar access is off") {
                Button("System Settings", action: CalendarPrivacySettings.open)
            }
        case .restricted:
            message("calendar.badge.exclamationmark", "Calendar access is restricted") {}
        }
    }

    private var dateStrip: some View {
        HStack(spacing: 2) {
            Text(store.selectedDay, format: .dateTime.month(.abbreviated))
                .font(.system(size: 17, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, alignment: .leading)
            ForEach(Agenda.strip(around: store.selectedDay), id: \.self) { day in
                dayButton(day)
            }
        }
    }

    private func dayButton(_ day: Date) -> some View {
        let isSelected = day == store.selectedDay
        let isToday = day == store.today
        return Button {
            store.select(day)
        } label: {
            VStack(spacing: 1) {
                Text(day, format: .dateTime.weekday(.abbreviated))
                    .font(.system(size: 9, weight: .medium))
                Text(day, format: .dateTime.day())
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
            }
            .foregroundStyle(isSelected ? .white : isToday ? .red : Color(white: 0.5))
            .frame(width: 28, height: 32)
            .background(isSelected ? AnyShapeStyle(isToday ? Color.red : Color(white: 0.28)) : AnyShapeStyle(.clear),
                        in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(day, format: .dateTime.weekday(.wide).month(.wide).day()))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder private var agenda: some View {
        if store.events.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "calendar.badge.checkmark")
                    .font(.system(size: 20))
                    .accessibilityHidden(true)
                Text(store.selectedDay == store.today ? "No events today" : "No events")
                    .font(.system(size: 11))
            }
            .foregroundStyle(Color(white: 0.56))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                VStack(spacing: 5) {
                    ForEach(store.events) { event in
                        row(event)
                    }
                }
            }
            .scrollIndicators(.never)
            .id(store.selectedDay)
        }
    }

    private func row(_ event: CalendarEvent) -> some View {
        HStack(spacing: 6) {
            Capsule()
                .fill(event.color.color)
                .frame(width: 3)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(event.title)
                    .font(.system(size: 11, weight: .semibold))
                Text(event.timeText(on: store.selectedDay))
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
        .help("\(event.title), \(event.timeText(on: store.selectedDay))")
        .accessibilityElement(children: .combine)
    }

    private func message(_ symbol: String, _ text: String, @ViewBuilder action: () -> some View) -> some View {
        VStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 28))
                .accessibilityHidden(true)
            Text(text)
                .font(.system(size: 11))
                .multilineTextAlignment(.center)
            action()
                .controlSize(.small)
        }
        .foregroundStyle(Color(white: 0.56))
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct ClosedMeetingView: View {
    let event: CalendarEvent
    let notchWidth: CGFloat?
    let barHeight: CGFloat

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let minutes = Agenda.minutesLeft(until: event.start, from: context.date)
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    Image(systemName: "calendar.badge.clock")
                        .foregroundStyle(event.color.color)
                        .frame(width: NotchGeometry.wingWidth)
                    if let notchWidth {
                        Color.clear.frame(width: notchWidth)
                    } else {
                        Text("Starting soon")
                            .frame(maxWidth: .infinity)
                    }
                    Text("\(minutes)m")
                        .monospacedDigit()
                        .frame(width: NotchGeometry.wingWidth)
                }
                .frame(height: barHeight)
                HStack(spacing: 6) {
                    Circle()
                        .fill(event.color.color)
                        .frame(width: 6, height: 6)
                    Text(event.title)
                    Text(event.start, format: .dateTime.hour().minute())
                        .foregroundStyle(.secondary)
                        .layoutPriority(1)
                }
                .padding(.horizontal, 16)
                .frame(height: NotchGeometry.meetingRowHeight, alignment: .top)
            }
            .font(.system(size: 11, weight: .semibold))
            .lineLimit(1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(event.title) starts in \(minutes) minutes")
        }
    }
}
