import SwiftUI

struct CalendarSettingsView: View {
    let settings: AppSettings
    let store: CalendarStore

    var body: some View {
        @Bindable var settings = settings
        Section("Permission") {
            LabeledContent {
                status
            } label: {
                HStack(spacing: 8) {
                    ProductIcon(bundleID: InstalledAppIcon.calendar, fallback: "calendar", size: 20)
                    Text("Calendars")
                }
            }
            Text("Events are read on this Mac to show them in the notch. mynotch never changes or sends them.")
                .foregroundStyle(.secondary)
        }
        // Access can change in System Settings, which sends no notification.
        .task {
            while !Task.isCancelled {
                store.refresh()
                try? await Task.sleep(for: .seconds(2))
            }
        }
        if store.access == .granted {
            Section("Closed notch") {
                Toggle("Show meetings starting within 5 minutes", isOn: $settings.meetingNotice)
            }
            if store.calendars.isEmpty {
                Section("Calendars") {
                    Text("No calendars. Add an account in the Calendar app.")
                        .foregroundStyle(.secondary)
                }
            }
            ForEach(CalendarAccount.grouping(store.calendars)) { account in
                Section(account.name) {
                    ForEach(account.calendars) { calendar in
                        toggle(calendar)
                    }
                }
            }
        }
    }

    @ViewBuilder private var status: some View {
        switch store.access {
        case .granted:
            Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .notDetermined:
            Button("Allow…") {
                Task { await store.requestAccess() }
            }
        case .denied:
            Label("Denied", systemImage: "xmark.circle.fill").foregroundStyle(.red)
            Button("Open System Settings", action: CalendarPrivacySettings.open)
        case .restricted:
            Label("Restricted by this Mac", systemImage: "lock.fill").foregroundStyle(.secondary)
        }
    }

    private func toggle(_ calendar: CalendarInfo) -> some View {
        Toggle(isOn: Binding(
            get: { !settings.hiddenCalendarIDs.contains(calendar.id) },
            set: { settings.setCalendar(calendar.id, shown: $0) }
        )) {
            HStack(spacing: 8) {
                Circle()
                    .fill(calendar.color.color)
                    .frame(width: 10, height: 10)
                    .accessibilityHidden(true)
                Text(calendar.title)
            }
        }
    }
}
