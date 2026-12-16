import AppKit
import SwiftUI

@MainActor
final class RecordBarController {
    private let store: RecordStore
    private var panel: NSPanel?
    private var overlays: [(window: NSWindow, view: SelectionView, screen: NSScreen)] = []
    private var overlayKind: SourceKind?
    private var windowList: [CaptureWindow] = []
    private var listTask: Task<Void, Never>?

    var onStart: () -> Void = {}

    init(store: RecordStore) {
        self.store = store
    }

    func sync() {
        guard store.isBarPresented else {
            closeBar()
            closeOverlays()
            return
        }
        showBarIfNeeded()
        let wanted: SourceKind? = store.phase == .idle && store.kind != .display ? store.kind : nil
        if wanted != overlayKind {
            closeOverlays()
            if let wanted { openOverlays(wanted) }
        }
    }

    private func showBarIfNeeded() {
        guard panel == nil else { return }
        let screen = Self.screenUnderMouse()
        store.displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
        let hosting = NSHostingView(rootView: RecordBarView(store: store, start: { [weak self] in self?.start() }, close: { [weak self] in self?.store.dismiss() }))
        hosting.sizingOptions = [.intrinsicContentSize]
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.contentView = hosting
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        let size = hosting.fittingSize
        let frame = screen.visibleFrame
        panel.setFrame(CGRect(x: frame.midX - size.width / 2, y: frame.minY + 60, width: size.width, height: size.height), display: false)
        panel.orderFrontRegardless()
        self.panel = panel
    }

    private func start() {
        Task { await store.start() }
    }

    private func closeBar() {
        panel?.close()
        panel = nil
    }

    private func closeOverlays() {
        listTask?.cancel()
        for overlay in overlays { overlay.window.close() }
        overlays = []
        overlayKind = nil
    }

    private func openOverlays(_ kind: SourceKind) {
        overlayKind = kind
        let mode: SelectionView.Mode = kind == .window ? .window : .region
        for screen in NSScreen.screens {
            let view = SelectionView(mode: mode, frame: CGRect(origin: .zero, size: screen.frame.size))
            view.onCancel = { [weak self] in self?.store.dismiss() }
            view.onConfirm = { [weak self] in self?.start() }
            let window = SelectionView.makeWindow(for: screen, view: view)
            overlays.append((window, view, screen))
            configure(view, screen: screen)
            window.orderFrontRegardless()
        }
        panel?.orderFrontRegardless()
        if let first = overlays.first(where: { $0.screen == Self.screenUnderMouse() }) ?? overlays.first {
            NSApp.activate()
            first.window.makeKeyAndOrderFront(nil)
            first.window.makeFirstResponder(first.view)
        }
        if kind == .window { loadWindows() }
    }

    private func configure(_ view: SelectionView, screen: NSScreen) {
        let id = Self.displayID(of: screen)
        if view.mode == .region {
            if let region = store.region, region.displayID == id {
                view.rect = RegionGeometry.flipped(region.rect, height: screen.frame.height)
            }
            view.onRegion = { [weak self, weak view] rect in
                guard let self, let id else { return }
                for overlay in overlays where overlay.view !== view { overlay.view.rect = nil }
                store.displayID = id
                store.select(region: rect.map { SelectedRegion(displayID: id, rect: RegionGeometry.flipped($0, height: screen.frame.height)) })
            }
        } else {
            view.onPick = { [weak self] windowID in
                guard let self else { return }
                for overlay in overlays where overlay.view !== view { overlay.view.selectedWindow = nil }
                store.select(windowList.first { $0.id == windowID })
            }
        }
    }

    private func loadWindows() {
        listTask = Task { [weak self] in
            let windows = await DisplayRecorder.windows()
            guard !Task.isCancelled, let self else { return }
            windowList = windows
            for overlay in overlays {
                guard let id = Self.displayID(of: overlay.screen) else { continue }
                let origin = CGDisplayBounds(id).origin
                overlay.view.candidates = windows.compactMap { window in
                    let local = RegionGeometry.local(forGlobal: window.frame, displayOrigin: origin)
                    guard CGRect(origin: .zero, size: overlay.screen.frame.size).intersects(local) else { return nil }
                    let viewRect = RegionGeometry.flipped(local, height: overlay.screen.frame.height)
                    return SelectionView.Candidate(id: window.id, rect: viewRect)
                }
                overlay.view.selectedWindow = store.window?.id
            }
        }
    }

    private static func displayID(of screen: NSScreen) -> CGDirectDisplayID? {
        screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }

    private static func screenUnderMouse() -> NSScreen {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens[0]
    }
}

struct RecordBarView: View {
    let store: RecordStore
    let start: () -> Void
    let close: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            if store.phase == .idle {
                setup
            } else {
                active
            }
        }
        .font(.system(size: 12, weight: .medium))
        .padding(.horizontal, 12)
        .frame(height: 44)
        .background(.black.opacity(0.88), in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.14)))
        .environment(\.colorScheme, .dark)
        .buttonStyle(.plain)
        .padding(8)
    }

    @ViewBuilder private var setup: some View {
        Button(action: close) {
            Image(systemName: "xmark")
                .frame(width: 24, height: 24)
                .contentShape(Circle())
        }
        .accessibilityLabel("Close")
        HStack(spacing: 2) {
            ForEach(SourceKind.allCases) { kind in
                Button {
                    store.kind = kind
                } label: {
                    Label(kind.title, systemImage: kind.symbol)
                        .labelStyle(.titleAndIcon)
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(.white.opacity(store.kind == kind ? 0.18 : 0), in: Capsule())
                        .contentShape(Capsule())
                }
                .accessibilityAddTraits(store.kind == kind ? .isSelected : [])
            }
        }
        audioControls
        cameraToggle
        options
        if let problem = store.problem {
            Text(problem)
                .foregroundStyle(.red)
                .lineLimit(1)
        }
        Button(action: start) {
            Label("Record", systemImage: "record.circle")
                .padding(.horizontal, 12)
                .frame(height: 28)
                .background(Color.red.opacity(store.canStart ? 0.85 : 0.3), in: Capsule())
                .contentShape(Capsule())
        }
        .disabled(!store.canStart)
    }

    private var cameraToggle: some View {
        toggle(
            on: store.isCameraEnabled, onSymbol: "video.fill", offSymbol: "video.slash.fill",
            label: "Camera", action: { Task { await store.toggleCamera() } }
        )
    }

    @ViewBuilder private var audioControls: some View {
        toggle(
            on: store.isMicrophoneEnabled, onSymbol: "mic.fill", offSymbol: "mic.slash.fill",
            label: "Microphone", action: store.toggleMicrophone
        )
        .disabled(!store.canToggleMicrophone)
        toggle(
            on: store.isSystemAudioEnabled, onSymbol: "speaker.wave.2.fill", offSymbol: "speaker.slash.fill",
            label: "System audio", action: store.toggleSystemAudio
        )
    }

    private func toggle(on: Bool, onSymbol: String, offSymbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: on ? onSymbol : offSymbol)
                .foregroundStyle(on ? .white : .white.opacity(0.45))
                .frame(width: 28, height: 28)
                .background(.white.opacity(on ? 0.14 : 0), in: Circle())
                .contentShape(Circle())
        }
        .help("\(label) \(on ? "on" : "off")")
        .accessibilityLabel(label)
        .accessibilityValue(on ? "On" : "Off")
    }

    private var options: some View {
        Menu {
            Section("Microphone") {
                Button {
                    store.microphoneID = nil
                } label: {
                    Label("System Default", systemImage: store.microphoneID == nil ? "checkmark" : "")
                }
                ForEach(store.microphones) { device in
                    Button {
                        store.microphoneID = device.id
                    } label: {
                        Label(device.name, systemImage: store.microphoneID == device.id ? "checkmark" : "")
                    }
                }
            }
            Section("Camera") {
                Button {
                    store.cameraID = nil
                } label: {
                    Label("System Default", systemImage: store.cameraID == nil ? "checkmark" : "")
                }
                ForEach(store.cameras) { device in
                    Button {
                        store.cameraID = device.id
                    } label: {
                        Label(device.name, systemImage: store.cameraID == device.id ? "checkmark" : "")
                    }
                }
            }
            Toggle("3-2-1 Countdown", isOn: Bindable(store).isCountdownEnabled)
        } label: {
            Image(systemName: "ellipsis")
                .frame(width: 24, height: 24)
                .contentShape(Circle())
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Recording options")
    }

    @ViewBuilder private var active: some View {
        switch store.phase {
        case let .countdown(count):
            Text("Starting in \(count)")
                .monospacedDigit()
            Button(action: store.cancelCountdown) {
                Text("Cancel")
                    .padding(.horizontal, 12)
                    .frame(height: 28)
                    .background(.white.opacity(0.14), in: Capsule())
                    .contentShape(Capsule())
            }
        case let .recording(since):
            if let pausedAt = store.pausedAt {
                Image(systemName: "pause.circle.fill")
                    .foregroundStyle(.orange)
                Text(Self.clock(pausedAt.timeIntervalSince(since)))
                    .monospacedDigit()
                    .frame(minWidth: 44, alignment: .leading)
            } else {
                Image(systemName: "record.circle.fill")
                    .foregroundStyle(.red)
                Text(since, style: .timer)
                    .monospacedDigit()
                    .frame(minWidth: 44, alignment: .leading)
            }
            audioControls
            cameraToggle
            Button(action: store.togglePause) {
                Image(systemName: store.isPaused ? "play.fill" : "pause.fill")
                    .frame(width: 28, height: 28)
                    .background(.white.opacity(0.14), in: Circle())
                    .contentShape(Circle())
            }
            .accessibilityLabel(store.isPaused ? "Resume" : "Pause")
            Button {
                Task { await store.stop() }
            } label: {
                Label("Stop", systemImage: "stop.fill")
                    .padding(.horizontal, 12)
                    .frame(height: 28)
                    .background(Color.red.opacity(0.85), in: Capsule())
                    .contentShape(Capsule())
            }
        default:
            Text(store.phase == .starting ? "Starting…" : "Saving…")
        }
    }

    private static func clock(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
