import AppKit

@MainActor
final class MouseTracker {
    var onMove: (_ location: CGPoint, _ isDraggingContent: Bool) -> Void = { _, _ in }
    var onClick: (_ location: CGPoint) -> Void = { _ in }

    private var monitors: [Any] = []
    private var dragChangeCount = NSPasteboard(name: .drag).changeCount

    func start() {
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .leftMouseDown, .leftMouseUp]
        let global = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            let type = event.type
            MainActor.assumeIsolated { self?.handle(type) }
        }
        let local = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            let type = event.type
            MainActor.assumeIsolated { self?.handle(type) }
            return event
        }
        monitors = [global, local].compactMap { $0 }
    }

    private func handle(_ type: NSEvent.EventType) {
        let location = NSEvent.mouseLocation
        switch type {
        case .leftMouseDown:
            dragChangeCount = NSPasteboard(name: .drag).changeCount
            onClick(location)
        case .leftMouseDragged:
            // A new drag-pasteboard write distinguishes dragging files from moving windows or selecting text.
            onMove(location, NSPasteboard(name: .drag).changeCount != dragChangeCount)
        case .leftMouseUp:
            dragChangeCount = NSPasteboard(name: .drag).changeCount
            onMove(location, false)
        default:
            onMove(location, false)
        }
    }
}
