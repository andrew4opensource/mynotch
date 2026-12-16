import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settings = AppSettings()
    private let agents = AgentStore()
    private let hotKeys = HotKeyCenter()
    private lazy var music = MusicStore(settings: settings)
    private lazy var calendar = CalendarStore(settings: settings)
    private let teleprompter = TeleprompterStore()
    private lazy var tray = TrayStore()
    private let converter = ConversionStore()
    private lazy var teleprompterPanel = TeleprompterPanelController(store: teleprompter, settings: settings)
    private lazy var widgets = WidgetStores(settings: settings)
    private lazy var coordinator = NotchCoordinator(settings: settings, agents: agents, music: music, calendar: calendar, teleprompter: teleprompter, tray: tray, widgets: widgets, converter: converter)
    private lazy var recordBar = RecordBarController(store: widgets.record)
    private lazy var cameraBubble = CameraBubbleController(store: widgets.record, camera: widgets.camera)
    private lazy var approvals = ApprovalPanelController(store: agents)
    private lazy var agentService = AgentService(store: agents) { [settings] in settings.approvalCardsEnabled }
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        coordinator.openSettings = { [weak self] in self?.showSettings() }
        connectApprovals()
        connectTeleprompter()
        coordinator.start()
        settings.onMusicSettingsChange = { [weak self] in self?.music.applySettings() }
        music.start()
        settings.onCalendarSettingsChange = { [weak self] in self?.calendar.refresh() }
        calendar.start()
        settings.onClipboardSettingsChange = { [weak self] in self?.widgets.clipboard.applySettings() }
        settings.onTimerSettingsChange = { [weak self] in self?.widgets.timer.update() }
        settings.onMirrorSettingsChange = { [weak self] in self?.widgets.mirror.applySettings() }
        widgets.start()
        widgets.record.onChange = { [weak self] in
            self?.recordBar.sync()
            self?.cameraBubble.sync()
        }
        widgets.record.onNeedsAttention = { [weak self] in self?.coordinator.show(tab: .record) }
        widgets.record.micAudioDestination = { [weak self] in self?.widgets.transcripts.audioURL(for: $0) }
        widgets.record.onMicAudio = { [weak self] in self?.widgets.transcripts.audioReady(for: $0) }
        widgets.record.onRemove = { [weak self] in self?.widgets.transcripts.remove($0) }
        widgets.record.onFinish = { [weak self] url in
            self?.tray.add([url])
            self?.coordinator.show(tab: .record)
        }
        converter.keptFiles = { [weak self] in self?.tray.items.map(\.url) ?? [] }
        converter.start()
        hotKeys.register(HotKeyCenter.toggle) { [weak self] in self?.coordinator.toggleFromShortcut() }
        hotKeys.register(HotKeyCenter.record) { [weak self] in
            guard let voice = self?.widgets.voice else { return }
            Task { await voice.toggleRecording() }
        }
        hotKeys.register(HotKeyCenter.screenRecord) { [weak self] in
            guard let record = self?.widgets.record else { return }
            Task { await record.toggleFromShortcut() }
        }
        Task { [weak self] in
            guard let self else { return }
            await widgets.record.scanForRecovery()
            if !widgets.record.recoverable.isEmpty { coordinator.show(tab: .record) }
        }
        installStatusItem()
        IntentActions.current = IntentActions(
            coordinator: coordinator,
            music: music,
            widgets: widgets,
            tray: tray,
            openSettings: { [weak self] in self?.showSettings() }
        )
        do {
            try agentService.start()
        } catch {
            NSLog("mynotch could not listen for agents: \(error)")
            settings.agentServerError = "mynotch cannot listen for agents. Is another copy already running?"
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        agentService.stop()
        music.stop()
        calendar.stop()
        widgets.stop()
        converter.stop()
    }

    private func connectApprovals() {
        coordinator.onOpenChange = { [weak self] in
            self?.approvals.layout()
            self?.teleprompterPanel.layout()
        }
        approvals.isNotchOpen = { [weak self] id in self?.coordinator.isOpen(displayID: id) ?? false }
        approvals.onPresentationChange = { [weak self] id in
            self?.coordinator.setCardDisplay(id)
            self?.teleprompterPanel.cardDisplayID = id
        }
        approvals.onActiveChange = { [weak self] isActive in
            guard let self else { return }
            // The answer keys are only claimed while a card is up, so other apps keep them the rest of the time.
            if isActive {
                teleprompter.pause()
                coordinator.closeAll()
                hotKeys.register(HotKeyCenter.allow) { [weak self] in self?.approvals.decide(.allow) }
                hotKeys.register(HotKeyCenter.deny) { [weak self] in self?.approvals.decide(.deny) }
            } else {
                hotKeys.unregister(HotKeyCenter.allow)
                hotKeys.unregister(HotKeyCenter.deny)
            }
        }
        agents.onApprovalsChange = { [weak self] in self?.approvals.refresh() }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.approvals.layout() }
        }
    }

    private func connectTeleprompter() {
        teleprompterPanel.isNotchOpen = { [weak self] id in self?.coordinator.isOpen(displayID: id) ?? false }
        teleprompterPanel.isAnyNotchOpen = { [weak self] in self?.coordinator.isAnyOpen ?? false }
        teleprompterPanel.onPresentationChange = { [weak self] id in self?.coordinator.setTeleprompterDisplay(id) }
        teleprompter.onChange = { [weak self] in self?.teleprompterPanel.layout() }
        teleprompter.onActiveChange = { [weak self] isActive in self?.claimTeleprompterKeys(isActive) }
        settings.onTeleprompterSettingsChange = { [weak self] in
            self?.coordinator.applyCaptureSettings()
            self?.teleprompterPanel.layout()
        }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.teleprompterPanel.layout() }
        }
    }

    private func claimTeleprompterKeys(_ claim: Bool) {
        let actions: [(HotKey, @MainActor (TeleprompterStore) -> Void)] = [
            (HotKeyCenter.playPause, { $0.togglePlayPause() }),
            (HotKeyCenter.faster, { $0.changeSpeed(by: 1) }),
            (HotKeyCenter.slower, { $0.changeSpeed(by: -1) }),
            (HotKeyCenter.lineBack, { $0.skip(lines: -1) }),
            (HotKeyCenter.lineForward, { $0.skip(lines: 1) }),
        ]
        for (key, action) in actions {
            if claim {
                hotKeys.register(key) { [weak self] in
                    guard let self else { return }
                    action(teleprompter)
                }
            } else {
                hotKeys.unregister(key)
            }
        }
    }

    private func installStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let icon = NSImage(named: "MenuBarIcon")
        icon?.size = NSSize(width: 18, height: 18)
        icon?.isTemplate = true
        icon?.accessibilityDescription = "mynotch"
        item.button?.image = icon
        let menu = NSMenu()
        let settingsItem = menu.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",")
        settingsItem.target = self
        settingsItem.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil)
        menu.addItem(.separator())
        let quitItem = menu.addItem(withTitle: "Quit mynotch", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quitItem.image = NSImage(systemSymbolName: "power", accessibilityDescription: nil)
        item.menu = menu
        statusItem = item
    }

    @objc private func showSettings() {
        let window = settingsWindow ?? makeSettingsWindow()
        settingsWindow = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private func makeSettingsWindow() -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(settings: settings, calendar: calendar, tray: tray, widgets: widgets)))
        window.title = "mynotch Settings"
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }
}
