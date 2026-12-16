import AppKit
import SwiftUI

// AppKit, because SwiftUI's drag gives no end of session, and the panel must stay open until then.
struct TrayItemInteraction: NSViewRepresentable {
    let model: NotchModel
    let item: TrayItem
    let dragImage: NSImage?
    @Binding var isHovered: Bool

    func makeNSView(context: Context) -> TrayItemNSView {
        TrayItemNSView()
    }

    func updateNSView(_ view: TrayItemNSView, context: Context) {
        view.model = model
        view.item = item
        view.dragImage = dragImage
        view.onHover = { isHovered = $0 }
    }
}

final class TrayItemNSView: NSView, NSDraggingSource {
    private static let removeHitSize: CGFloat = 22
    private static let dragThreshold: CGFloat = 4

    weak var model: NotchModel?
    var item: TrayItem?
    var dragImage: NSImage?
    var onHover: (Bool) -> Void = { _ in }

    private var mouseDownPoint: CGPoint?
    private var draggedItemID: TrayItem.ID?

    override var isFlipped: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self
        ))
    }

    override func mouseEntered(with event: NSEvent) { onHover(true) }

    override func mouseExited(with event: NSEvent) { onHover(false) }

    override func mouseDown(with event: NSEvent) {
        mouseDownPoint = convert(event.locationInWindow, from: nil)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = mouseDownPoint, let item, item.isAvailable else { return }
        let point = convert(event.locationInWindow, from: nil)
        guard hypot(point.x - start.x, point.y - start.y) > Self.dragThreshold else { return }
        mouseDownPoint = nil
        draggedItemID = item.id
        let dragged = NSDraggingItem(pasteboardWriter: item.url as NSURL)
        let image = dragImage ?? NSImage(systemSymbolName: item.isFile ? "doc" : "globe", accessibilityDescription: item.name)
        dragged.setDraggingFrame(CGRect(x: start.x - 24, y: start.y - 24, width: 48, height: 48), contents: image)
        model?.setPin(.dragOut, true)
        beginDraggingSession(with: [dragged], event: event, source: self)
    }

    override func mouseUp(with event: NSEvent) {
        guard mouseDownPoint != nil, let item else { return }
        mouseDownPoint = nil
        let point = convert(event.locationInWindow, from: nil)
        guard bounds.contains(point) else { return }
        if point.x >= bounds.maxX - Self.removeHitSize, point.y <= Self.removeHitSize {
            model?.tray.remove(item.id)
        } else if event.clickCount == 2 {
            model?.openTrayItem(item)
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let item else { return nil }
        let menu = NSMenu()
        menu.autoenablesItems = false
        add("Open", "arrow.up.forward.app", #selector(openItem), to: menu, enabled: item.isAvailable)
        if item.isFile {
            add("Show in Finder", "folder", #selector(revealItem), to: menu, enabled: item.isAvailable)
        } else {
            add("Copy Link", "doc.on.doc", #selector(copyLink), to: menu)
        }
        add("Send with AirDrop", "dot.radiowaves.left.and.right", #selector(airDropItem), to: menu, enabled: item.isAvailable)
        menu.addItem(.separator())
        add("Remove from Tray", "xmark", #selector(removeItem), to: menu)
        add("Clear Tray", "trash", #selector(clearTray), to: menu)
        return menu
    }

    // A context menu is a separate window, and choosing from it must not count as leaving the panel.
    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        model?.setPin(.menu, true)
    }

    override func didCloseMenu(_ menu: NSMenu, with event: NSEvent?) {
        model?.setPin(.menu, false)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? .copy : [.copy, .move, .link, .generic]
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        if let id = draggedItemID, operation != [] {
            model?.didDragOut(id, to: screenPoint)
        }
        draggedItemID = nil
        model?.setPin(.dragOut, false)
    }

    private func add(_ title: String, _ symbol: String, _ action: Selector, to menu: NSMenu, enabled: Bool = true) {
        let entry = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
        entry.target = self
        entry.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        entry.isEnabled = enabled
    }

    @objc private func openItem() {
        if let item { model?.openTrayItem(item) }
    }

    @objc private func revealItem() {
        guard let item else { return }
        model?.send(.closeButton)
        NSWorkspace.shared.activateFileViewerSelecting([item.url])
    }

    @objc private func copyLink() {
        guard let item else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([item.url as NSURL])
    }

    @objc private func airDropItem() {
        if let item { model?.sendWithAirDrop([item.url]) }
    }

    @objc private func removeItem() {
        if let item { model?.tray.remove(item.id) }
    }

    @objc private func clearTray() {
        model?.tray.clear()
    }
}
