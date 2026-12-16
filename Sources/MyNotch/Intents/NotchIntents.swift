import AppIntents
import Foundation

enum NotchTabOption: String, AppEnum {
    case home, tray, agents, clipboard, teleprompter, voice, record

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Notch Tab"

    static let caseDisplayRepresentations: [NotchTabOption: DisplayRepresentation] = [
        .home: DisplayRepresentation(title: "Home", image: .init(systemName: NotchTab.home.symbol)),
        .tray: DisplayRepresentation(title: "Tray", image: .init(systemName: NotchTab.tray.symbol)),
        .agents: DisplayRepresentation(title: "Agents", image: .init(systemName: NotchTab.agents.symbol)),
        .clipboard: DisplayRepresentation(title: "Clipboard", image: .init(systemName: NotchTab.clipboard.symbol)),
        .teleprompter: DisplayRepresentation(title: "Teleprompter", image: .init(systemName: NotchTab.teleprompter.symbol)),
        .voice: DisplayRepresentation(title: "Voice", image: .init(systemName: NotchTab.voice.symbol)),
        .record: DisplayRepresentation(title: "Record", image: .init(systemName: NotchTab.record.symbol)),
    ]

    var tab: NotchTab { NotchTab(rawValue: rawValue) ?? .home }
}

struct ToggleNotchIntent: AppIntent {
    static let title: LocalizedStringResource = "Toggle Notch"
    static let description = IntentDescription("Opens the notch, or closes it if it is open.")

    @MainActor
    func perform() async throws -> some IntentResult {
        try await IntentActions.resolve().coordinator.toggleFromShortcut()
        return .result()
    }
}

struct OpenNotchTabIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Notch Tab"
    static let description = IntentDescription("Opens the notch on the tab you choose.")

    @Parameter(title: "Tab")
    var tab: NotchTabOption

    static var parameterSummary: some ParameterSummary {
        Summary("Open \(\.$tab) in the notch")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        try await IntentActions.resolve().coordinator.show(tab: tab.tab)
        return .result()
    }
}

struct OpenSettingsIntent: AppIntent {
    static let title: LocalizedStringResource = "Open mynotch Settings"
    static let description = IntentDescription("Opens the mynotch settings window.")

    @MainActor
    func perform() async throws -> some IntentResult {
        try await IntentActions.resolve().openSettings()
        return .result()
    }
}

struct PlayPauseIntent: AppIntent {
    static let title: LocalizedStringResource = "Play or Pause Music"
    static let description = IntentDescription("Plays or pauses whatever is playing in the notch player.")

    @MainActor
    func perform() async throws -> some IntentResult {
        try await IntentActions.resolve().music.send(.togglePlayPause)
        return .result()
    }
}

struct NextTrackIntent: AppIntent {
    static let title: LocalizedStringResource = "Next Track"
    static let description = IntentDescription("Skips to the next track in the notch player.")

    @MainActor
    func perform() async throws -> some IntentResult {
        try await IntentActions.resolve().music.send(.next)
        return .result()
    }
}

struct PreviousTrackIntent: AppIntent {
    static let title: LocalizedStringResource = "Previous Track"
    static let description = IntentDescription("Goes back to the previous track in the notch player.")

    @MainActor
    func perform() async throws -> some IntentResult {
        try await IntentActions.resolve().music.send(.previous)
        return .result()
    }
}

struct ToggleTimerIntent: AppIntent {
    static let title: LocalizedStringResource = "Start or Pause Timer"
    static let description = IntentDescription("Starts the Pomodoro timer, or pauses it if it is running.")

    @MainActor
    func perform() async throws -> some IntentResult {
        try await IntentActions.resolve().widgets.timer.toggle()
        return .result()
    }
}

struct SkipTimerIntent: AppIntent {
    static let title: LocalizedStringResource = "Skip Timer Phase"
    static let description = IntentDescription("Moves the Pomodoro timer on to its next phase.")

    @MainActor
    func perform() async throws -> some IntentResult {
        try await IntentActions.resolve().widgets.timer.skip()
        return .result()
    }
}

struct ResetTimerIntent: AppIntent {
    static let title: LocalizedStringResource = "Reset Timer"
    static let description = IntentDescription("Resets the Pomodoro timer.")

    @MainActor
    func perform() async throws -> some IntentResult {
        try await IntentActions.resolve().widgets.timer.reset()
        return .result()
    }
}

struct ToggleVoiceRecordingIntent: AppIntent {
    static let title: LocalizedStringResource = "Start or Stop Voice Note"
    static let description = IntentDescription("Starts recording a voice note, or stops and transcribes the one in progress.")

    @MainActor
    func perform() async throws -> some IntentResult {
        try await IntentActions.resolve().widgets.voice.toggleRecording()
        return .result()
    }
}

struct OpenRecorderIntent: AppIntent {
    static let title: LocalizedStringResource = "Record Screen"
    static let description = IntentDescription("Opens the screen recorder.")

    @MainActor
    func perform() async throws -> some IntentResult {
        let actions = try await IntentActions.resolve()
        actions.coordinator.closeAll()
        await actions.widgets.record.open()
        return .result()
    }
}

struct AppendToNotesIntent: AppIntent {
    static let title: LocalizedStringResource = "Add to Notes"
    static let description = IntentDescription("Adds text to the end of the notch scratchpad.")

    @Parameter(title: "Text")
    var text: String

    static var parameterSummary: some ParameterSummary {
        Summary("Add \(\.$text) to notch notes")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let notes = try await IntentActions.resolve().widgets.notes
        if notes.text.isEmpty || notes.text.hasSuffix("\n") {
            notes.text += text
        } else {
            notes.text += "\n" + text
        }
        return .result()
    }
}

struct AddToTrayIntent: AppIntent {
    static let title: LocalizedStringResource = "Add to Tray"
    static let description = IntentDescription("Keeps files in the notch tray so they can be dragged out or sent with AirDrop.")

    @Parameter(title: "Files", supportedContentTypes: [.item])
    var files: [IntentFile]

    static var parameterSummary: some ParameterSummary {
        Summary("Add \(\.$files) to the notch tray")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let urls = files.compactMap(\.fileURL)
        try await IntentActions.resolve().tray.add(urls)
        return .result()
    }
}

struct AddBookmarkIntent: AppIntent {
    static let title: LocalizedStringResource = "Add Bookmark"
    static let description = IntentDescription("Adds a link to the Bookmarks widget.")

    @Parameter(title: "Link")
    var link: URL

    static var parameterSummary: some ParameterSummary {
        Summary("Add \(\.$link) to notch bookmarks")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        try await IntentActions.resolve().widgets.bookmarks.add([link])
        return .result()
    }
}

struct MyNotchShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ToggleNotchIntent(),
            phrases: ["Toggle the notch in \(.applicationName)", "Open \(.applicationName)"],
            shortTitle: "Toggle Notch",
            systemImageName: "rectangle.topthird.inset.filled"
        )
        AppShortcut(
            intent: OpenNotchTabIntent(),
            phrases: ["Open \(\.$tab) in \(.applicationName)"],
            shortTitle: "Open Notch Tab",
            systemImageName: "rectangle.on.rectangle"
        )
        AppShortcut(
            intent: PlayPauseIntent(),
            phrases: ["Play or pause music in \(.applicationName)"],
            shortTitle: "Play or Pause",
            systemImageName: "playpause.fill"
        )
        AppShortcut(
            intent: NextTrackIntent(),
            phrases: ["Next track in \(.applicationName)"],
            shortTitle: "Next Track",
            systemImageName: "forward.fill"
        )
        AppShortcut(
            intent: PreviousTrackIntent(),
            phrases: ["Previous track in \(.applicationName)"],
            shortTitle: "Previous Track",
            systemImageName: "backward.fill"
        )
        AppShortcut(
            intent: ToggleTimerIntent(),
            phrases: ["Start or pause the timer in \(.applicationName)"],
            shortTitle: "Start or Pause Timer",
            systemImageName: "timer"
        )
        AppShortcut(
            intent: ToggleVoiceRecordingIntent(),
            phrases: ["Record a voice note in \(.applicationName)"],
            shortTitle: "Voice Note",
            systemImageName: "mic.fill"
        )
        AppShortcut(
            intent: OpenRecorderIntent(),
            phrases: ["Record my screen with \(.applicationName)"],
            shortTitle: "Record Screen",
            systemImageName: "record.circle"
        )
        AppShortcut(
            intent: AppendToNotesIntent(),
            phrases: ["Add a note in \(.applicationName)"],
            shortTitle: "Add to Notes",
            systemImageName: "note.text.badge.plus"
        )
        AppShortcut(
            intent: OpenSettingsIntent(),
            phrases: ["Open \(.applicationName) settings"],
            shortTitle: "Settings",
            systemImageName: "gearshape"
        )
    }
}
