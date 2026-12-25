import Foundation
import Observation
import ServiceManagement

@MainActor
@Observable
final class AppSettings {
    private enum Key {
        static let openOnHover = "openOnHover"
        static let hoverDelay = "hoverDelay"
        static let haptics = "hapticsEnabled"
        static let allDisplays = "showOnAllDisplays"
        static let display = "preferredDisplayID"
        static let approvalCards = "approvalCardsEnabled"
        static let universalNowPlaying = "universalNowPlaying"
        static let musicActivity = "musicActivityEnabled"
        static let lyricsLookup = "lyricsLookupEnabled"
        static let closedLyrics = "closedLyricsEnabled"
        static let audioWave = "audioWaveEnabled"
        static let hiddenCalendars = "hiddenCalendarIDs"
        static let meetingNotice = "meetingNoticeEnabled"
        static let hideTeleprompter = "hideTeleprompterFromCapture"
        static let openTrayOnDrag = "openTrayOnDrag"
        static let removeAfterDragOut = "removeTrayItemsAfterDragOut"
        static let clipboard = "clipboardHistoryEnabled"
        static let excludedApps = "clipboardExcludedApps"
        static let focusMinutes = "timerFocusMinutes"
        static let shortBreakMinutes = "timerShortBreakMinutes"
        static let longBreakMinutes = "timerLongBreakMinutes"
        static let sessionsPerCycle = "timerSessionsPerCycle"
        static let timerNotice = "timerNoticeEnabled"
        static let timerSound = "timerSoundEnabled"
        static let notesTextSize = "notesTextSize"
        static let mirrorShape = "mirrorShape"
        static let mirrorCamera = "mirrorCameraID"
        static let mirrorAutoCenter = "mirrorAutoCenterEnabled"
        static let voiceLanguage = "voiceLanguage"
        static let voiceAutoCopy = "voiceAutoCopy"
        static let recordEngine = "recordTranscriptionEngine"
        static let recordAutoTranscribe = "recordAutoTranscribe"
        static let disabledHomeWidgets = "disabledHomeWidgets"
        static let disabledTabs = "disabledNotchTabs"
        static let disabledGames = "disabledGames"
    }

    static let hoverDelayRange: ClosedRange<Double> = 0...1
    static let timerMinuteRange = 1...180
    static let sessionRange = 1...12

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored var onDisplaySettingsChange: () -> Void = {}

    var openOnHover: Bool {
        didSet { defaults.set(openOnHover, forKey: Key.openOnHover) }
    }

    var hoverDelay: Double {
        didSet { defaults.set(hoverDelay, forKey: Key.hoverDelay) }
    }

    var hapticsEnabled: Bool {
        didSet { defaults.set(hapticsEnabled, forKey: Key.haptics) }
    }

    var showOnAllDisplays: Bool {
        didSet {
            defaults.set(showOnAllDisplays, forKey: Key.allDisplays)
            onDisplaySettingsChange()
        }
    }

    var preferredDisplayID: String? {
        didSet {
            defaults.set(preferredDisplayID, forKey: Key.display)
            onDisplaySettingsChange()
        }
    }

    var approvalCardsEnabled: Bool {
        didSet { defaults.set(approvalCardsEnabled, forKey: Key.approvalCards) }
    }

    @ObservationIgnored var onMusicSettingsChange: () -> Void = {}

    var universalNowPlaying: Bool {
        didSet {
            defaults.set(universalNowPlaying, forKey: Key.universalNowPlaying)
            onMusicSettingsChange()
        }
    }

    var musicActivity: Bool {
        didSet { defaults.set(musicActivity, forKey: Key.musicActivity) }
    }

    var lyricsLookup: Bool {
        didSet {
            defaults.set(lyricsLookup, forKey: Key.lyricsLookup)
            onMusicSettingsChange()
        }
    }

    var closedLyrics: Bool {
        didSet { defaults.set(closedLyrics, forKey: Key.closedLyrics) }
    }

    var audioWave: Bool {
        didSet { defaults.set(audioWave, forKey: Key.audioWave) }
    }

    @ObservationIgnored var onCalendarSettingsChange: () -> Void = {}

    private(set) var hiddenCalendarIDs: Set<String> {
        didSet {
            defaults.set(hiddenCalendarIDs.sorted(), forKey: Key.hiddenCalendars)
            onCalendarSettingsChange()
        }
    }

    var meetingNotice: Bool {
        didSet {
            defaults.set(meetingNotice, forKey: Key.meetingNotice)
            onCalendarSettingsChange()
        }
    }

    func setCalendar(_ id: String, shown: Bool) {
        if shown {
            hiddenCalendarIDs.remove(id)
        } else {
            hiddenCalendarIDs.insert(id)
        }
    }

    @ObservationIgnored var onTeleprompterSettingsChange: () -> Void = {}

    var hideTeleprompterFromCapture: Bool {
        didSet {
            defaults.set(hideTeleprompterFromCapture, forKey: Key.hideTeleprompter)
            onTeleprompterSettingsChange()
        }
    }

    var openTrayOnDrag: Bool {
        didSet { defaults.set(openTrayOnDrag, forKey: Key.openTrayOnDrag) }
    }

    var removeAfterDragOut: Bool {
        didSet { defaults.set(removeAfterDragOut, forKey: Key.removeAfterDragOut) }
    }

    @ObservationIgnored var onClipboardSettingsChange: () -> Void = {}
    @ObservationIgnored var onTimerSettingsChange: () -> Void = {}
    @ObservationIgnored var onMirrorSettingsChange: () -> Void = {}

    var clipboardEnabled: Bool {
        didSet {
            defaults.set(clipboardEnabled, forKey: Key.clipboard)
            onClipboardSettingsChange()
        }
    }

    var excludedClipboardApps: [String] {
        didSet { defaults.set(excludedClipboardApps, forKey: Key.excludedApps) }
    }

    var focusMinutes: Int {
        didSet { saveTimer(focusMinutes, Key.focusMinutes) }
    }

    var shortBreakMinutes: Int {
        didSet { saveTimer(shortBreakMinutes, Key.shortBreakMinutes) }
    }

    var longBreakMinutes: Int {
        didSet { saveTimer(longBreakMinutes, Key.longBreakMinutes) }
    }

    var sessionsPerCycle: Int {
        didSet { saveTimer(sessionsPerCycle, Key.sessionsPerCycle) }
    }

    var timerNotice: Bool {
        didSet { saveTimer(timerNotice, Key.timerNotice) }
    }

    var timerSound: Bool {
        didSet { defaults.set(timerSound, forKey: Key.timerSound) }
    }

    var notesTextSize: NotesTextSize {
        didSet { defaults.set(notesTextSize.rawValue, forKey: Key.notesTextSize) }
    }

    var mirrorShape: MirrorShape {
        didSet { defaults.set(mirrorShape.rawValue, forKey: Key.mirrorShape) }
    }

    var mirrorCameraID: String? {
        didSet {
            defaults.set(mirrorCameraID, forKey: Key.mirrorCamera)
            onMirrorSettingsChange()
        }
    }

    var mirrorAutoCenter: Bool {
        didSet {
            defaults.set(mirrorAutoCenter, forKey: Key.mirrorAutoCenter)
            onMirrorSettingsChange()
        }
    }

    var voiceLanguage: VoiceLanguage {
        didSet { defaults.set(voiceLanguage.rawValue, forKey: Key.voiceLanguage) }
    }

    var recordTranscriptionEngine: TranscriptionEngine {
        didSet { defaults.set(recordTranscriptionEngine.rawValue, forKey: Key.recordEngine) }
    }

    var autoTranscribeRecordings: Bool {
        didSet { defaults.set(autoTranscribeRecordings, forKey: Key.recordAutoTranscribe) }
    }

    var voiceAutoCopy: Bool {
        didSet { defaults.set(voiceAutoCopy, forKey: Key.voiceAutoCopy) }
    }

    private(set) var disabledHomeWidgets: Set<HomeWidget> {
        didSet { defaults.set(disabledHomeWidgets.map(\.rawValue).sorted(), forKey: Key.disabledHomeWidgets) }
    }

    private(set) var disabledTabs: Set<NotchTab> {
        didSet { defaults.set(disabledTabs.map(\.rawValue).sorted(), forKey: Key.disabledTabs) }
    }

    private(set) var disabledGames: Set<GameID> {
        didSet { defaults.set(disabledGames.map(\.rawValue).sorted(), forKey: Key.disabledGames) }
    }

    var visibleTabs: [NotchTab] {
        Self.visibleTabs(disabledHomeWidgets: disabledHomeWidgets, disabledTabs: disabledTabs, disabledGames: disabledGames)
    }

    var shownWidgets: [HomeWidget] { HomeWidget.allCases.filter { isShown($0) } }
    var shownGames: [GameID] { GameID.allCases.filter { isShown($0) } }

    func isShown(_ widget: HomeWidget) -> Bool { !disabledHomeWidgets.contains(widget) }
    func isShown(_ tab: NotchTab) -> Bool { visibleTabs.contains(tab) }
    func isShown(_ game: GameID) -> Bool { !disabledGames.contains(game) }

    func setShown(_ widget: HomeWidget, _ shown: Bool) {
        let proposed = Self.toggled(widget, shown: shown, in: disabledHomeWidgets)
        guard !Self.visibleTabs(disabledHomeWidgets: proposed, disabledTabs: disabledTabs, disabledGames: disabledGames).isEmpty else { return }
        disabledHomeWidgets = proposed
    }

    func setShown(_ tab: NotchTab, _ shown: Bool) {
        let proposed = Self.toggled(tab, shown: shown, in: disabledTabs)
        guard !Self.visibleTabs(disabledHomeWidgets: disabledHomeWidgets, disabledTabs: proposed, disabledGames: disabledGames).isEmpty else { return }
        disabledTabs = proposed
    }

    func setShown(_ game: GameID, _ shown: Bool) {
        let proposed = Self.toggled(game, shown: shown, in: disabledGames)
        guard !Self.visibleTabs(disabledHomeWidgets: disabledHomeWidgets, disabledTabs: disabledTabs, disabledGames: proposed).isEmpty else { return }
        disabledGames = proposed
    }

    static func visibleTabs(disabledHomeWidgets: Set<HomeWidget>, disabledTabs: Set<NotchTab>, disabledGames: Set<GameID>) -> [NotchTab] {
        NotchTab.allCases.filter { tab in
            switch tab {
            case .home: HomeWidget.allCases.contains { !disabledHomeWidgets.contains($0) }
            case .game: GameID.allCases.contains { !disabledGames.contains($0) }
            default: !disabledTabs.contains(tab)
            }
        }
    }

    private static func toggled<T: Hashable>(_ item: T, shown: Bool, in set: Set<T>) -> Set<T> {
        var set = set
        if shown { set.remove(item) } else { set.insert(item) }
        return set
    }

    private static func storedSet<T: RawRepresentable>(_ defaults: UserDefaults, _ key: String) -> Set<T> where T.RawValue == String {
        Set((defaults.stringArray(forKey: key) ?? []).compactMap(T.init(rawValue:)))
    }

    var timerPlan: TimerPlan {
        TimerPlan(
            focus: TimeInterval(focusMinutes * 60),
            shortBreak: TimeInterval(shortBreakMinutes * 60),
            longBreak: TimeInterval(longBreakMinutes * 60),
            sessionsPerCycle: sessionsPerCycle
        )
    }

    private func saveTimer(_ value: Any, _ key: String) {
        defaults.set(value, forKey: key)
        onTimerSettingsChange()
    }

    var agentServerError: String?
    private(set) var connectedAgents: Set<AgentIntegration> = []
    private(set) var hookErrors: [AgentIntegration: String] = [:]

    private(set) var launchAtLogin = SMAppService.mainApp.status == .enabled
    private(set) var launchAtLoginError: String?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            Key.openOnHover: true,
            Key.hoverDelay: 0.2,
            Key.haptics: true,
            Key.allDisplays: false,
            Key.approvalCards: true,
            Key.universalNowPlaying: true,
            Key.musicActivity: true,
            Key.lyricsLookup: true,
            Key.closedLyrics: true,
            Key.audioWave: true,
            Key.meetingNotice: true,
            Key.hideTeleprompter: true,
            Key.openTrayOnDrag: true,
            Key.clipboard: true,
            Key.excludedApps: ClipboardPolicy.defaultExcludedApps,
            Key.focusMinutes: 25,
            Key.shortBreakMinutes: 5,
            Key.longBreakMinutes: 15,
            Key.sessionsPerCycle: 4,
            Key.timerNotice: true,
            Key.timerSound: true,
        ])
        clipboardEnabled = defaults.bool(forKey: Key.clipboard)
        excludedClipboardApps = defaults.stringArray(forKey: Key.excludedApps) ?? []
        focusMinutes = defaults.integer(forKey: Key.focusMinutes)
        shortBreakMinutes = defaults.integer(forKey: Key.shortBreakMinutes)
        longBreakMinutes = defaults.integer(forKey: Key.longBreakMinutes)
        sessionsPerCycle = defaults.integer(forKey: Key.sessionsPerCycle)
        timerNotice = defaults.bool(forKey: Key.timerNotice)
        timerSound = defaults.bool(forKey: Key.timerSound)
        notesTextSize = defaults.string(forKey: Key.notesTextSize).flatMap(NotesTextSize.init) ?? .small
        mirrorShape = defaults.string(forKey: Key.mirrorShape).flatMap(MirrorShape.init) ?? .rectangle
        mirrorCameraID = defaults.string(forKey: Key.mirrorCamera)
        mirrorAutoCenter = defaults.object(forKey: Key.mirrorAutoCenter) as? Bool ?? true
        voiceLanguage = defaults.string(forKey: Key.voiceLanguage).flatMap(VoiceLanguage.init) ?? .indonesian
        voiceAutoCopy = defaults.bool(forKey: Key.voiceAutoCopy)
        recordTranscriptionEngine = defaults.string(forKey: Key.recordEngine).flatMap(TranscriptionEngine.init) ?? (AppleSpeech.isAvailable ? .apple : .whisper)
        autoTranscribeRecordings = defaults.object(forKey: Key.recordAutoTranscribe) as? Bool ?? true
        hideTeleprompterFromCapture = defaults.bool(forKey: Key.hideTeleprompter)
        openTrayOnDrag = defaults.bool(forKey: Key.openTrayOnDrag)
        removeAfterDragOut = defaults.bool(forKey: Key.removeAfterDragOut)
        openOnHover = defaults.bool(forKey: Key.openOnHover)
        hoverDelay = defaults.double(forKey: Key.hoverDelay)
        hapticsEnabled = defaults.bool(forKey: Key.haptics)
        showOnAllDisplays = defaults.bool(forKey: Key.allDisplays)
        preferredDisplayID = defaults.string(forKey: Key.display)
        approvalCardsEnabled = defaults.bool(forKey: Key.approvalCards)
        universalNowPlaying = defaults.bool(forKey: Key.universalNowPlaying)
        musicActivity = defaults.bool(forKey: Key.musicActivity)
        lyricsLookup = defaults.bool(forKey: Key.lyricsLookup)
        closedLyrics = defaults.bool(forKey: Key.closedLyrics)
        audioWave = defaults.bool(forKey: Key.audioWave)
        hiddenCalendarIDs = Set(defaults.stringArray(forKey: Key.hiddenCalendars) ?? [])
        meetingNotice = defaults.bool(forKey: Key.meetingNotice)
        disabledHomeWidgets = Self.storedSet(defaults, Key.disabledHomeWidgets)
        disabledTabs = Self.storedSet(defaults, Key.disabledTabs)
        disabledGames = Self.storedSet(defaults, Key.disabledGames)
    }

    func refreshHookStatus() {
        connectedAgents = Set(AgentIntegration.allCases.filter { HookInstaller($0).isInstalled })
    }

    func setConnected(_ connect: Bool, _ integration: AgentIntegration) {
        let installer = HookInstaller(integration)
        do {
            if connect {
                try installer.install()
            } else {
                try installer.uninstall()
            }
            hookErrors[integration] = nil
        } catch {
            hookErrors[integration] = error.localizedDescription
        }
        refreshHookStatus()
    }

    var interactionConfiguration: NotchInteraction.Configuration {
        .init(openOnHover: openOnHover, hoverDelay: hoverDelay, openTrayOnDrag: openTrayOnDrag && isShown(.tray))
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLoginError = nil
        } catch {
            launchAtLoginError = error.localizedDescription
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}
