import AppKit
import SwiftUI

@MainActor
final class NotchCoordinator {
    var openSettings: () -> Void = {}
    var onOpenChange: () -> Void = {}

    private struct Notch {
        let displayID: String
        let panel: NotchPanel
        let model: NotchModel
    }

    private let settings: AppSettings
    private let battery = BatteryMonitor()
    private let tracker = MouseTracker()
    private var notches: [Notch] = []
    private let agents: AgentStore
    private let music: MusicStore
    private let calendar: CalendarStore
    private var cardDisplayID: String?
    private let teleprompter: TeleprompterStore
    private var teleprompterDisplayID: String?
    private let tray: TrayStore
    private let airDrop = AirDropSender()
    private let widgets: WidgetStores
    private let converter: ConversionStore

    init(settings: AppSettings, agents: AgentStore, music: MusicStore, calendar: CalendarStore, teleprompter: TeleprompterStore, tray: TrayStore, widgets: WidgetStores, converter: ConversionStore) {
        self.converter = converter
        self.widgets = widgets
        self.tray = tray
        self.teleprompter = teleprompter
        self.settings = settings
        self.agents = agents
        self.music = music
        self.calendar = calendar
    }

    func start() {
        tracker.onMove = { [weak self] location, isDragging in
            self?.interactiveNotches.forEach { $0.model.trackPointer(at: location, isDraggingContent: isDragging) }
        }
        tracker.onClick = { [weak self] location in
            self?.interactiveNotches.forEach { notch in
                notch.model.send(.click(
                    inClosedZone: notch.model.geometry.isInClosedZone(location),
                    inOpenZone: notch.model.geometry.isInOpenZone(location)
                ))
            }
        }
        tracker.start()

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.rebuild() }
        }
        settings.onDisplaySettingsChange = { [weak self] in self?.rebuild() }
        battery.refresh()
        rebuild()
    }

    func isOpen(displayID: String) -> Bool {
        notches.contains { $0.displayID == displayID && $0.model.isOpen }
    }

    func setCardDisplay(_ displayID: String?) {
        cardDisplayID = displayID
        notches.forEach { $0.model.isCardPresented = $0.displayID == displayID }
    }

    func setTeleprompterDisplay(_ displayID: String?) {
        teleprompterDisplayID = displayID
        notches.forEach { $0.model.isTeleprompterPresented = $0.displayID == displayID }
    }

    var isAnyOpen: Bool {
        notches.contains { $0.model.isOpen }
    }

    func closeAll() {
        notches.forEach { $0.model.send(.closeButton) }
    }

    func applyCaptureSettings() {
        notches.forEach { applyCaptureSettings(to: $0.panel, model: $0.model) }
    }

    private func applyCaptureSettings(to panel: NotchPanel, model: NotchModel) {
        let isPrivate = settings.hideTeleprompterFromCapture && model.isOpen && model.tab == .teleprompter
        panel.sharingType = isPrivate ? .none : .readOnly
    }

    // Hovering the notch behind an approval card or the teleprompter must not open the panel over their buttons.
    private var interactiveNotches: [Notch] {
        notches.filter { !$0.model.isCovered || $0.model.isOpen }
    }

    func toggleFromShortcut() {
        shortcutTarget?.model.send(.shortcut)
    }

    func show(tab: NotchTab) {
        guard let model = shortcutTarget?.model else { return }
        if !model.isOpen { model.send(.shortcut) }
        model.tab = tab
    }

    private var shortcutTarget: Notch? {
        let location = NSEvent.mouseLocation
        return notches.first { $0.model.isOpen }
            ?? notches.first { NSMouseInRect(location, $0.panel.screen?.frame ?? .zero, false) }
            ?? notches.first
    }

    private func rebuild() {
        notches.forEach {
            widgets.mirror.viewerDisappeared($0.model.viewerID)
            $0.panel.close()
        }
        let screens = NSScreen.screens
        let targets = DisplaySelection.targets(
            among: screens.map(\.candidate),
            showOnAll: settings.showOnAllDisplays,
            preferredID: settings.preferredDisplayID
        )
        notches = screens
            .filter { targets.contains($0.stableID) }
            .map(makeNotch)
        setCardDisplay(cardDisplayID)
        setTeleprompterDisplay(teleprompterDisplayID)
        onOpenChange()
    }

    private func makeNotch(on screen: NSScreen) -> Notch {
        let geometry = NotchGeometry(display: screen.metrics)
        let model = NotchModel(geometry: geometry, settings: settings, battery: battery, agents: agents, music: music, calendar: calendar, teleprompter: teleprompter, tray: tray, widgets: widgets, converter: converter)
        let panel = NotchPanel(frame: geometry.openFrame)
        let hostingView = NotchHostingView(rootView: NotchRootView(model: model))
        hostingView.dropHandler = model
        panel.contentView = hostingView
        model.airDrop = { [weak self] urls, finished in self?.airDrop.send(urls, finished: finished) }
        panel.setFrame(geometry.openFrame, display: true)
        model.openSettings = { [weak self] in self?.openSettings() }
        // The panel is always open-sized, so it must pass clicks through while closed.
        model.onOpenChange = { [weak self, weak panel, weak model] isOpen in
            panel?.ignoresMouseEvents = !isOpen
            // A closed panel that stays key would swallow what the user types next.
            if !isOpen, let panel, panel.isKeyWindow {
                panel.orderOut(nil)
                panel.orderFrontRegardless()
            }
            if let panel, let model { self?.applyCaptureSettings(to: panel, model: model) }
            self?.onOpenChange()
        }
        model.onTabChange = { [weak self] in self?.applyCaptureSettings() }
        let displayID = screen.stableID
        model.playScript = { [weak self] in
            self?.closeAll()
            self?.teleprompter.play(on: displayID)
        }
        model.openSession = { [weak model] session in
            model?.send(.closeButton)
            SessionJumper.jump(to: session)
        }
        panel.orderFrontRegardless()
        return Notch(displayID: screen.stableID, panel: panel, model: model)
    }
}
