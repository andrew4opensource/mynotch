import AppKit

private final class SelectionWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class SelectionView: NSView {
    enum Mode { case region, window }

    struct Candidate {
        let id: CGWindowID
        let rect: CGRect
    }

    private enum Drag {
        case none
        case draw(CGPoint)
        case move(CGPoint, CGRect)
        case resize(RegionGeometry.Handle)
    }

    let mode: Mode
    var rect: CGRect? {
        didSet { needsDisplay = true }
    }
    var candidates: [Candidate] = [] {
        didSet { needsDisplay = true }
    }
    var selectedWindow: CGWindowID? {
        didSet { needsDisplay = true }
    }
    var onRegion: (CGRect?) -> Void = { _ in }
    var onPick: (CGWindowID) -> Void = { _ in }
    var onCancel: () -> Void = {}
    var onConfirm: () -> Void = {}

    private var hovered: CGWindowID? {
        didSet { needsDisplay = true }
    }
    private var drag = Drag.none

    init(mode: Mode, frame: NSRect) {
        self.mode = mode
        super.init(frame: frame)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { nil }

    override var acceptsFirstResponder: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var highlight: CGRect? {
        switch mode {
        case .region:
            return rect
        case .window:
            let id = hovered ?? selectedWindow
            return candidates.first { $0.id == id }?.rect
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(rect: bounds)
        if let highlight {
            path.appendRect(highlight)
            path.windingRule = .evenOdd
        }
        NSColor.black.withAlphaComponent(0.45).setFill()
        path.fill()
        guard let highlight else {
            drawHint(mode == .region ? "Drag to choose an area" : "Click a window to record it")
            return
        }
        NSColor.white.setStroke()
        let border = NSBezierPath(rect: highlight)
        border.lineWidth = 1.5
        border.stroke()
        guard mode == .region else { return }
        for handle in RegionGeometry.Handle.allCases {
            let point = RegionGeometry.handlePoint(handle, in: highlight)
            let dot = NSBezierPath(ovalIn: CGRect(x: point.x - 4.5, y: point.y - 4.5, width: 9, height: 9))
            NSColor.white.setFill()
            dot.fill()
        }
        drawLabel("\(Int(highlight.width)) × \(Int(highlight.height))", above: highlight)
    }

    private func drawHint(_ text: String) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 15, weight: .medium),
            .foregroundColor: NSColor.white,
        ]
        let string = NSAttributedString(string: text, attributes: attributes)
        let size = string.size()
        string.draw(at: CGPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2))
    }

    private func drawLabel(_ text: String, above rect: CGRect) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium),
            .foregroundColor: NSColor.white,
        ]
        let string = NSAttributedString(string: text, attributes: attributes)
        let size = string.size()
        let y = rect.maxY + 6 + size.height < bounds.maxY ? rect.maxY + 6 : rect.maxY - size.height - 6
        string.draw(at: CGPoint(x: rect.midX - size.width / 2, y: y))
    }

    override func mouseMoved(with event: NSEvent) {
        guard mode == .window else { return }
        let point = convert(event.locationInWindow, from: nil)
        hovered = candidates.first { $0.rect.contains(point) }?.id
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        switch mode {
        case .window:
            guard let hit = candidates.first(where: { $0.rect.contains(point) }) else { return }
            selectedWindow = hit.id
            onPick(hit.id)
        case .region:
            if let rect, let handle = RegionGeometry.handle(at: point, in: rect) {
                drag = .resize(handle)
            } else if let rect, rect.contains(point) {
                drag = .move(point, rect)
            } else {
                drag = .draw(point)
                rect = nil
            }
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard mode == .region else { return }
        let point = convert(event.locationInWindow, from: nil)
        switch drag {
        case .none: return
        case let .draw(start):
            let clamped = CGPoint(x: min(max(point.x, bounds.minX), bounds.maxX), y: min(max(point.y, bounds.minY), bounds.maxY))
            rect = RegionGeometry.normalized(from: start, to: clamped)
        case let .move(start, original):
            rect = RegionGeometry.moved(original, by: CGSize(width: point.x - start.x, height: point.y - start.y), within: bounds)
        case let .resize(handle):
            guard let rect else { return }
            self.rect = RegionGeometry.resized(rect, handle: handle, to: point, within: bounds)
        }
        onRegion(rect.flatMap { RegionGeometry.isUsable($0) ? $0 : nil })
    }

    override func mouseUp(with event: NSEvent) {
        guard mode == .region else { return }
        if case .draw = drag, let rect, !RegionGeometry.isUsable(rect) {
            self.rect = nil
            onRegion(nil)
        }
        drag = .none
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53: onCancel()
        case 36, 76: onConfirm()
        default: super.keyDown(with: event)
        }
    }

    static func makeWindow(for screen: NSScreen, view: SelectionView) -> NSWindow {
        let window = SelectionWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.level = .statusBar
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        window.isReleasedWhenClosed = false
        window.contentView = view
        window.setFrame(screen.frame, display: false)
        return window
    }
}
