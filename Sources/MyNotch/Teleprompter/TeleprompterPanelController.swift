import AppKit
import Observation
import SwiftUI

extension NotchGeometry {
    func teleprompterFrame(textHeight: CGFloat) -> CGRect {
        let top = hasNotch ? openFrame.maxY : openFrame.maxY - Self.pillTopInset
        let notch = hasNotch ? closedFrame.height : 0
        let height = notch + textHeight + TeleprompterReadingView.controlsHeight
        let width = max(TeleprompterStore.readingWidth, closedFrame.width + 200)
        return CGRect(x: openFrame.midX - width / 2, y: top - height, width: width, height: height)
    }
}

@MainActor
@Observable
final class TeleprompterPanelModel {
    var notchHeight: CGFloat = 0
}

private final class TeleprompterPanel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovable = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 4)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    }

    // The reader may be typing in another app while the script scrolls.
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

private final class TeleprompterHostingView: NSHostingView<TeleprompterReadingView> {
    var onScroll: (_ points: CGFloat, _ isPrecise: Bool) -> Void = { _, _ in }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func scrollWheel(with event: NSEvent) {
        onScroll(event.scrollingDeltaY, event.hasPreciseScrollingDeltas)
    }
}

@MainActor
final class TeleprompterPanelController {
    var isNotchOpen: (_ displayID: String) -> Bool = { _ in false }
    var isAnyNotchOpen: () -> Bool = { false }
    var onPresentationChange: (_ displayID: String?) -> Void = { _ in }
    var cardDisplayID: String? {
        didSet { if cardDisplayID != oldValue { layout() } }
    }

    private let store: TeleprompterStore
    private let settings: AppSettings
    private let model = TeleprompterPanelModel()
    private let panel = TeleprompterPanel()

    init(store: TeleprompterStore, settings: AppSettings) {
        self.store = store
        self.settings = settings
        let view = TeleprompterHostingView(rootView: TeleprompterReadingView(store: store, panel: model))
        view.onScroll = { [weak store] points, isPrecise in
            guard let store, store.playback.state == .paused else { return }
            let rows = isPrecise ? points / store.textSize.rowHeight : points
            store.skip(lines: -Double(rows))
        }
        panel.contentView = view
    }

    func layout() {
        let screen = NSScreen.screens.first { $0.stableID == store.displayID } ?? NSScreen.screens.first
        guard store.playback.isActive, let screen else {
            hide()
            return
        }
        let isCovered = isNotchOpen(screen.stableID) || cardDisplayID == screen.stableID
        // Text must never scroll while it cannot be read.
        if store.playback.isRunning, isCovered || isAnyNotchOpen() {
            store.pause()
            return
        }
        guard !isCovered else {
            hide()
            return
        }
        let geometry = NotchGeometry(display: screen.metrics)
        model.notchHeight = geometry.hasNotch ? geometry.closedFrame.height : 0
        let textHeight = store.textSize.rowHeight * CGFloat(TeleprompterLayout.visibleRows)
        panel.sharingType = settings.hideTeleprompterFromCapture ? .none : .readOnly
        panel.setFrame(geometry.teleprompterFrame(textHeight: textHeight), display: true)
        panel.orderFrontRegardless()
        onPresentationChange(screen.stableID)
    }

    private func hide() {
        panel.orderOut(nil)
        onPresentationChange(nil)
    }
}
