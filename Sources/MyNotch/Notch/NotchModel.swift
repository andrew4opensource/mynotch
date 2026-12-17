import AppKit
import Observation
import SwiftUI

@MainActor
@Observable
final class NotchModel {
    private(set) var interaction = NotchInteraction()
    let geometry: NotchGeometry
    let battery: BatteryMonitor
    let agents: AgentStore
    let music: MusicStore
    let calendar: CalendarStore
    let teleprompter: TeleprompterStore
    let tray: TrayStore
    let widgets: WidgetStores
    let converter: ConversionStore
    let settings: AppSettings
    let viewerID = UUID()
    var isAddingBookmark = false
    var dropTarget: TrayDropZone?
    var isCardPresented = false
    var isTeleprompterPresented = false

    @ObservationIgnored var onOpenChange: (Bool) -> Void = { _ in }
    @ObservationIgnored var onTabChange: () -> Void = {}
    @ObservationIgnored var playScript: () -> Void = {}
    @ObservationIgnored var openSettings: () -> Void = {}
    @ObservationIgnored var openSession: (AgentSession) -> Void = { _ in }
    @ObservationIgnored var airDrop: ([URL], @escaping () -> Void) -> Void = { _, finished in finished() }

    @ObservationIgnored private var openTask: Task<Void, Never>?
    @ObservationIgnored private var closeTask: Task<Void, Never>?

    init(geometry: NotchGeometry, settings: AppSettings, battery: BatteryMonitor, agents: AgentStore, music: MusicStore, calendar: CalendarStore, teleprompter: TeleprompterStore, tray: TrayStore, widgets: WidgetStores, converter: ConversionStore) {
        self.converter = converter
        self.widgets = widgets
        self.tray = tray
        self.teleprompter = teleprompter
        self.geometry = geometry
        self.settings = settings
        self.battery = battery
        self.agents = agents
        self.music = music
        self.calendar = calendar
    }

    var isOpen: Bool { interaction.isOpen }

    var tab: NotchTab {
        get {
            let tabs = settings.visibleTabs
            return tabs.contains(interaction.tab) ? interaction.tab : (tabs.first ?? .home)
        }
        set {
            guard settings.isShown(newValue) else { return }
            interaction.tab = newValue
            onTabChange()
        }
    }

    var isCovered: Bool { isCardPresented || isTeleprompterPresented }

    func holdOpen(_ hold: NotchInteraction.Hold, _ isHeld: Bool) {
        if isHeld, isOpen {
            interaction.holds.insert(hold)
        } else {
            interaction.holds.remove(hold)
        }
    }

    func releaseDialog() {
        interaction.releaseDialog()
        trackPointer(at: NSEvent.mouseLocation)
    }

    func chooseBookmarks() {
        setPin(.dialog, true)
        FilePicker.choose(types: [.application], directories: true, message: "Choose apps or folders to bookmark") { [weak self] urls in
            self?.widgets.bookmarks.add(urls)
            if !urls.isEmpty { self?.isAddingBookmark = false }
            self?.releaseDialog()
        }
    }

    func openBookmark(_ bookmark: Bookmark) {
        widgets.bookmarks.refresh()
        guard let current = widgets.bookmarks.items.first(where: { $0.id == bookmark.id }), current.isAvailable else { return }
        send(.closeButton)
        NSWorkspace.shared.open(current.url)
    }

    func toggleRecording() {
        let needsPrompt = widgets.voice.access == .notDetermined
        if needsPrompt { setPin(.dialog, true) }
        Task { [weak self] in
            await self?.widgets.voice.toggleRecording()
            if needsPrompt { self?.releaseDialog() }
        }
    }

    func openRecorder() {
        send(.closeButton)
        Task { await widgets.record.open() }
    }

    func saveRecording(_ url: URL) {
        setPin(.dialog, true)
        let panel = NSSavePanel()
        panel.nameFieldStringValue = url.lastPathComponent
        panel.allowedContentTypes = [.mpeg4Movie]
        panel.directoryURL = .desktopDirectory
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 4)
        NSApp.activate()
        panel.begin { [weak self] response in
            MainActor.assumeIsolated {
                if response == .OK, let destination = panel.url {
                    try? FileManager.default.removeItem(at: destination)
                    try? FileManager.default.copyItem(at: url, to: destination)
                }
                self?.releaseDialog()
            }
        }
    }

    func saveSubtitles(_ format: SubtitleFormat, for recording: URL) {
        setPin(.dialog, true)
        let panel = NSSavePanel()
        panel.nameFieldStringValue = recording.deletingPathExtension().lastPathComponent + "." + format.rawValue
        panel.allowedContentTypes = [.init(filenameExtension: format.rawValue) ?? .plainText]
        panel.directoryURL = .desktopDirectory
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 4)
        NSApp.activate()
        panel.begin { [weak self] response in
            MainActor.assumeIsolated {
                if response == .OK, let destination = panel.url {
                    try? self?.widgets.transcripts.write(format, for: recording, to: destination)
                }
                self?.releaseDialog()
            }
        }
    }

    func copyTranscript(for recording: URL) {
        guard let text = widgets.transcripts.transcript(for: recording)?.text else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    func openRecording(_ url: URL) {
        send(.closeButton)
        NSWorkspace.shared.open(url)
    }

    func convertRecording(_ url: URL) {
        converter.add([url])
        tab = .tray
    }

    func requestCameraAccess() {
        setPin(.dialog, true)
        Task { [weak self] in
            await self?.widgets.mirror.requestAccess()
            self?.releaseDialog()
            self?.widgets.mirror.startCamera()
        }
    }

    func setPin(_ pin: NotchInteraction.Pin, _ pinned: Bool) {
        if pinned {
            if isOpen { interaction.pins.insert(pin) }
        } else if interaction.pins.remove(pin) != nil {
            trackPointer(at: NSEvent.mouseLocation)
        }
    }

    func trackPointer(at location: CGPoint, isDraggingContent: Bool = false) {
        send(.pointer(
            inClosedZone: geometry.isInClosedZone(location),
            inOpenZone: geometry.isInOpenZone(location),
            isDraggingContent: isDraggingContent
        ))
    }

    func sendWithAirDrop(_ urls: [URL]) {
        setPin(.airDrop, true)
        // Deferred so a drop finishes its drag session before the AirDrop window appears.
        Task { [weak self] in
            self?.airDrop(urls) { self?.setPin(.airDrop, false) }
        }
    }

    func openTrayItem(_ item: TrayItem) {
        guard item.isAvailable else { return }
        send(.closeButton)
        NSWorkspace.shared.open(item.url)
    }

    func didDragOut(_ id: TrayItem.ID, to screenPoint: CGPoint) {
        if settings.removeAfterDragOut, !geometry.isInOpenZone(screenPoint) {
            tray.remove(id)
        }
    }

    var closedActivity: ClosedActivity? {
        ClosedActivity.shown(among: [
            ClosedActivity.agent(agents.busiestState),
            ClosedActivity.meeting(isStartingSoon: calendar.meeting != nil),
            ClosedActivity.timer(isEnding: widgets.timer.notice != nil),
            ClosedActivity.conversion(isBusy: converter.isBusy, hasNotice: converter.notice != nil),
            ClosedActivity.voice(isRecording: widgets.voice.isRecording),
            ClosedActivity.music(isPlaying: settings.musicActivity && music.track?.isPlaying == true),
        ])
    }

    var followsAudio: Bool { settings.audioWave }

    var showsClosedLyrics: Bool {
        closedActivity == .music && settings.closedLyrics && !music.lyrics.isEmpty
    }

    func send(_ event: NotchInteraction.Event) {
        interaction.configuration = settings.interactionConfiguration
        let wasOpen = isOpen
        let activity = closedActivity
        var next = interaction
        let effects = next.handle(event)
        guard next != interaction else { return }
        withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) {
            interaction = next
        }
        effects.forEach(run)
        if !wasOpen, isOpen { showActivityTab(after: event, activity: activity) }
    }

    private func showActivityTab(after event: NotchInteraction.Event, activity: ClosedActivity?) {
        if case .pointer(_, _, isDraggingContent: true) = event {
            converter.stepAsideIfIdle()
        } else if activity == .conversion {
            converter.present()
            tab = .tray
        } else if activity == .recording {
            tab = .voice
        }
    }

    private func run(_ effect: NotchInteraction.Effect) {
        switch effect {
        case let .scheduleOpen(delay):
            openTask = schedule(after: delay, .openTimerFired)
        case .cancelOpen:
            openTask?.cancel()
        case let .scheduleClose(delay):
            closeTask = schedule(after: delay, .closeTimerFired)
        case .cancelClose:
            closeTask?.cancel()
        case .didOpen:
            if settings.hapticsEnabled {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            }
            battery.refresh()
            calendar.showToday()
            onOpenChange(true)
        case .didClose:
            isAddingBookmark = false
            widgets.mirror.viewerDisappeared(viewerID)
            onOpenChange(false)
        }
    }

    private func schedule(after delay: TimeInterval, _ event: NotchInteraction.Event) -> Task<Void, Never> {
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.send(event)
        }
    }
}
