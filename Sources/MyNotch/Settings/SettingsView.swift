import AppKit
import SwiftUI

struct SettingsView: View {
    private enum Page: String, CaseIterable, Identifiable {
        case general, style, features, player, calendar, bookmarks, notes, timer, mirror, tray, clipboard, teleprompter, voice, record, agents, shortcuts

        var id: String { rawValue }

        var symbol: String {
            switch self {
            case .general: "gearshape"
            case .style: "paintbrush"
            case .features: "slider.horizontal.3"
            case .player: "play.circle"
            case .calendar: "calendar"
            case .bookmarks: "bookmark"
            case .notes: "note.text"
            case .timer: "timer"
            case .mirror: "web.camera"
            case .tray: "tray"
            case .clipboard: "list.clipboard"
            case .teleprompter: "text.aligncenter"
            case .voice: "mic"
            case .record: "record.circle"
            case .agents: "sparkles"
            case .shortcuts: "keyboard"
            }
        }
    }

    let settings: AppSettings
    let calendar: CalendarStore
    let tray: TrayStore
    let widgets: WidgetStores
    @State private var page: Page = .general
    @State private var screens = NSScreen.screens

    var body: some View {
        NavigationSplitView {
            List(Page.allCases, selection: $page) { page in
                Label(page.rawValue.capitalized, systemImage: page.symbol)
                    .tag(page)
            }
            .navigationSplitViewColumnWidth(180)
        } detail: {
            Form {
                switch page {
                case .general: general
                case .style: style
                case .features: FeaturesSettingsView(settings: settings)
                case .player: PlayerSettingsView(settings: settings)
                case .calendar: CalendarSettingsView(settings: settings, store: calendar)
                case .bookmarks: BookmarkSettingsView(store: widgets.bookmarks)
                case .notes: NotesSettingsView(settings: settings, store: widgets.notes)
                case .timer: TimerSettingsView(settings: settings)
                case .mirror: MirrorSettingsView(settings: settings, mirror: widgets.mirror)
                case .clipboard: ClipboardSettingsView(settings: settings, store: widgets.clipboard)
                case .tray: TraySettingsView(settings: settings, store: tray)
                case .teleprompter: TeleprompterSettingsView(settings: settings)
                case .voice: VoiceSettingsView(settings: settings, store: widgets.voice)
                case .record: RecordSettingsView(settings: settings, store: widgets.record)
                case .agents: agents
                case .shortcuts: shortcuts
                }
            }
            .formStyle(.grouped)
            .navigationTitle(page.rawValue.capitalized)
        }
        .frame(minWidth: 620, minHeight: 400)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            screens = NSScreen.screens
        }
    }

    @ViewBuilder private var general: some View {
        @Bindable var settings = settings
        Section("System features") {
            Toggle("Launch at Login", isOn: Binding(
                get: { settings.launchAtLogin },
                set: { settings.setLaunchAtLogin($0) }
            ))
            if let error = settings.launchAtLoginError {
                Text(error).foregroundStyle(.red)
            }
        }
        Section("Notch behavior") {
            Toggle("Enable haptics", isOn: $settings.hapticsEnabled)
            Toggle("Open notch on hover", isOn: $settings.openOnHover)
            if settings.openOnHover {
                Slider(value: $settings.hoverDelay, in: AppSettings.hoverDelayRange, step: 0.1) {
                    Text("Minimum hover duration: \(settings.hoverDelay, format: .number.precision(.fractionLength(1)))s")
                }
            } else {
                Text("Click the notch to open it.").foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var style: some View {
        @Bindable var settings = settings
        Section("Displays") {
            Toggle("Show on all displays", isOn: $settings.showOnAllDisplays)
            if !settings.showOnAllDisplays {
                Picker("Display", selection: $settings.preferredDisplayID) {
                    Text("Automatic").tag(String?.none)
                    ForEach(screens, id: \.stableID) { screen in
                        Text(screen.localizedName).tag(String?.some(screen.stableID))
                    }
                    if let id = settings.preferredDisplayID, !screens.contains(where: { $0.stableID == id }) {
                        Text("Disconnected display").tag(String?.some(id))
                    }
                }
            }
        }
    }

    @ViewBuilder private var agents: some View {
        @Bindable var settings = settings
        Section {
            Text("Installing keeps your other hooks and saves a backup next to the file. Restart running sessions to pick up the change.")
                .foregroundStyle(.secondary)
            if let error = settings.agentServerError {
                Text(error).foregroundStyle(.red)
            }
        }
        .onAppear { settings.refreshHookStatus() }
        ForEach(AgentIntegration.allCases) { integration in
            let isConnected = settings.connectedAgents.contains(integration)
            Section {
                LabeledContent("~/\(integration.configPath)") {
                    Button(isConnected ? "Remove" : "Install") {
                        settings.setConnected(!isConnected, integration)
                    }
                    .accessibilityLabel("\(isConnected ? "Remove" : "Install") \(integration.name)")
                }
                if let note = integration.setupNote {
                    Text(note).foregroundStyle(.secondary)
                }
                if let error = settings.hookErrors[integration] {
                    Text(error).foregroundStyle(.red)
                }
            } header: {
                HStack(spacing: 6) {
                    AgentIcon(agent: integration.name, size: 18)
                    Text(integration.name)
                }
            }
        }
        Section("Approvals") {
            Toggle("Show approval cards", isOn: $settings.approvalCardsEnabled)
            Text("mynotch never approves anything on its own. An unanswered request is left to the agent's own prompt.")
                .foregroundStyle(.secondary)
        }
    }

    private var shortcuts: some View {
        Section("Global shortcuts") {
            LabeledContent("Open or close the notch") { ShortcutLabel(hotKey: HotKeyCenter.toggle) }
            LabeledContent("Start or stop a voice note") { ShortcutLabel(hotKey: HotKeyCenter.record) }
            LabeledContent("Open the screen recorder, or stop recording") { ShortcutLabel(hotKey: HotKeyCenter.screenRecord) }
            LabeledContent("Allow once, while a card is shown") { ShortcutLabel(hotKey: HotKeyCenter.allow) }
            LabeledContent("Deny, while a card is shown") { ShortcutLabel(hotKey: HotKeyCenter.deny) }
        }
    }
}
