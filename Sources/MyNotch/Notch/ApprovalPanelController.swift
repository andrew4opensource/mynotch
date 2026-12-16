import AppKit
import Observation
import SwiftUI

@MainActor
@Observable
final class ApprovalCardModel {
    // Keeps a click or key press aimed at the previous card from approving the one that replaced it.
    static let armingDelay: Duration = .milliseconds(600)

    private(set) var request: ApprovalRequest?
    private(set) var waitingCount = 0
    private(set) var isArmed = false
    var isExpanded = false {
        didSet { if isExpanded != oldValue { onLayoutChange() } }
    }
    var geometry: NotchGeometry?

    @ObservationIgnored var onLayoutChange: () -> Void = {}
    @ObservationIgnored var onDecision: (UUID, ApprovalDecision) -> Void = { _, _ in }
    @ObservationIgnored private var armTask: Task<Void, Never>?

    func show(_ request: ApprovalRequest?, waitingCount: Int) {
        self.waitingCount = waitingCount
        guard request?.id != self.request?.id else { return }
        self.request = request
        isExpanded = false
        isArmed = false
        armTask?.cancel()
        armTask = Task { [weak self] in
            try? await Task.sleep(for: Self.armingDelay)
            guard !Task.isCancelled else { return }
            self?.isArmed = true
        }
    }

    func decide(_ decision: ApprovalDecision) {
        guard let request, isArmed || decision == .deny else { return }
        onDecision(request.id, decision)
    }
}

final class ApprovalPanel: NSPanel {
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

    // The card must never pull keyboard focus away from what the user is typing in.
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

@MainActor
final class ApprovalPanelController {
    var isNotchOpen: (_ displayID: String) -> Bool = { _ in false }
    var onPresentationChange: (_ displayID: String?) -> Void = { _ in }
    var onActiveChange: (Bool) -> Void = { _ in }

    private let store: AgentStore
    private let card = ApprovalCardModel()
    private let panel = ApprovalPanel()
    private var displayID: String?

    init(store: AgentStore) {
        self.store = store
        panel.contentView = FirstMouseHostingView(rootView: ApprovalCardView(card: card))
        card.onDecision = { [weak store] id, decision in store?.decide(id, decision) }
        card.onLayoutChange = { [weak self] in self?.layout() }
    }

    func decide(_ decision: ApprovalDecision) {
        guard panel.isVisible else { return }
        card.decide(decision)
    }

    func refresh() {
        let previous = card.request?.id
        let request = store.currentApproval
        card.show(request, waitingCount: max(store.approvals.count - 1, 0))
        if request?.id != previous {
            displayID = request == nil ? nil : WorkingDisplay.current()?.stableID
            onActiveChange(request != nil)
        }
        layout()
    }

    func layout() {
        let screen = NSScreen.screens.first { $0.stableID == displayID } ?? NSScreen.screens.first
        guard card.request != nil, let screen, !isNotchOpen(screen.stableID) else {
            panel.orderOut(nil)
            onPresentationChange(nil)
            return
        }
        let geometry = NotchGeometry(display: screen.metrics)
        card.geometry = geometry
        panel.setFrame(geometry.cardFrame(expanded: card.isExpanded), display: true)
        panel.orderFrontRegardless()
        onPresentationChange(screen.stableID)
    }
}
