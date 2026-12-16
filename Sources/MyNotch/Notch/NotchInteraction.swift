import Foundation

enum NotchTab: String, CaseIterable, Identifiable {
    case home, tray, agents, clipboard, teleprompter, voice, record, game

    var id: String { rawValue }

    var title: String { rawValue.capitalized }

    var symbol: String {
        switch self {
        case .home: "house.fill"
        case .tray: "tray.fill"
        case .agents: "sparkles"
        case .clipboard: "list.clipboard.fill"
        case .teleprompter: "text.aligncenter"
        case .voice: "mic.fill"
        case .record: "record.circle"
        case .game: "gamecontroller.fill"
        }
    }
}

struct NotchInteraction: Equatable {
    static let closeDelay: TimeInterval = 0.25

    struct Configuration: Equatable {
        var openOnHover = true
        var hoverDelay: TimeInterval = 0.2
        var openTrayOnDrag = true
    }

    // Reasons the panel must stay even though the pointer or a click lands outside it.
    enum Pin: Hashable {
        case dragOut, airDrop, menu, dialog
    }

    // Reasons the panel must survive the pointer leaving, while a click outside still closes it.
    enum Hold: Hashable {
        case teleprompter, notes, clipboardSearch, addBookmark, voice, game
    }

    enum Event: Equatable {
        case pointer(inClosedZone: Bool, inOpenZone: Bool, isDraggingContent: Bool)
        case click(inClosedZone: Bool, inOpenZone: Bool)
        case openTimerFired
        case closeTimerFired
        case shortcut
        case closeButton
    }

    enum Effect: Equatable {
        case scheduleOpen(after: TimeInterval)
        case cancelOpen
        case scheduleClose(after: TimeInterval)
        case cancelClose
        case didOpen
        case didClose
    }

    var configuration = Configuration()
    private(set) var isOpen = false
    var tab: NotchTab = .home
    var holds: Set<Hold> = []
    var pins: Set<Pin> = []

    var isHeldOpen: Bool { !holds.isEmpty }

    private var isOpenPending = false
    private var isClosePending = false
    // Opening by shortcut with the pointer elsewhere must not close the panel immediately.
    private var pointerHasEntered = false

    mutating func handle(_ event: Event) -> [Effect] {
        switch event {
        case let .pointer(inClosedZone, inOpenZone, isDraggingContent):
            return isOpen
                ? trackWhileOpen(inOpenZone: inOpenZone, isDraggingContent: isDraggingContent)
                : trackWhileClosed(inClosedZone: inClosedZone, isDraggingContent: isDraggingContent)
        case let .click(inClosedZone, inOpenZone):
            if !isOpen, inClosedZone {
                return open(pointerInside: true)
            }
            if isOpen, !inOpenZone, pins.isEmpty {
                return close()
            }
            return []
        case .openTimerFired:
            guard isOpenPending else { return [] }
            isOpenPending = false
            return open(pointerInside: true)
        case .closeTimerFired:
            guard isClosePending else { return [] }
            isClosePending = false
            return isHeldOpen || !pins.isEmpty ? [] : close()
        case .shortcut:
            return isOpen ? close() : open(pointerInside: false)
        case .closeButton:
            return close()
        }
    }

    // A dialog leaves the pointer far away, so the panel waits for it to come back before it can close again.
    mutating func releaseDialog() {
        guard pins.remove(.dialog) != nil else { return }
        pointerHasEntered = false
    }

    private mutating func trackWhileClosed(inClosedZone: Bool, isDraggingContent: Bool) -> [Effect] {
        if inClosedZone, isDraggingContent {
            guard configuration.openTrayOnDrag else { return [] }
            tab = .tray
            return open(pointerInside: true)
        }
        if inClosedZone, configuration.openOnHover, !isOpenPending {
            isOpenPending = true
            return [.scheduleOpen(after: configuration.hoverDelay)]
        }
        if !inClosedZone, isOpenPending {
            isOpenPending = false
            return [.cancelOpen]
        }
        return []
    }

    private mutating func trackWhileOpen(inOpenZone: Bool, isDraggingContent: Bool) -> [Effect] {
        if inOpenZone || isDraggingContent {
            if inOpenZone { pointerHasEntered = true }
            guard isClosePending else { return [] }
            isClosePending = false
            return [.cancelClose]
        }
        guard pointerHasEntered, !isClosePending, !isHeldOpen, pins.isEmpty else { return [] }
        isClosePending = true
        return [.scheduleClose(after: Self.closeDelay)]
    }

    private mutating func open(pointerInside: Bool) -> [Effect] {
        guard !isOpen else { return [] }
        var effects: [Effect] = []
        if isOpenPending {
            isOpenPending = false
            effects.append(.cancelOpen)
        }
        isOpen = true
        pointerHasEntered = pointerInside
        effects.append(.didOpen)
        return effects
    }

    private mutating func close() -> [Effect] {
        guard isOpen else { return [] }
        var effects: [Effect] = []
        if isClosePending {
            isClosePending = false
            effects.append(.cancelClose)
        }
        isOpen = false
        holds = []
        pins = []
        pointerHasEntered = false
        effects.append(.didClose)
        return effects
    }
}
