import AppKit
import SwiftUI

enum TrayDropZone: Equatable {
    case airDrop, convert, tray

    static let airDropColumnWidth: CGFloat = 140
    static let convertColumnWidth: CGFloat = 140
    static let sidePadding: CGFloat = 20

    // In window coordinates, so the zones are in place before the open animation finishes.
    static func at(_ point: CGPoint, isConverting: Bool = false) -> TrayDropZone {
        if isConverting { return .convert }
        guard point.y <= NotchGeometry.contentHeight else { return .tray }
        if point.x <= sidePadding + airDropColumnWidth { return .airDrop }
        return point.x <= sidePadding + airDropColumnWidth + convertColumnWidth ? .convert : .tray
    }
}

struct TrayDrop: Equatable {
    var urls: [URL]
    var title: String?

    static let pasteboardTypes: [NSPasteboard.PasteboardType] = [.fileURL, .URL, .string]
    private static let titleType = NSPasteboard.PasteboardType("public.url-name")

    init?(pasteboard: NSPasteboard) {
        var urls = (pasteboard.readObjects(forClasses: [NSURL.self]) as? [URL]) ?? []
        if urls.isEmpty, let link = pasteboard.string(forType: .string).flatMap(Self.webLink) {
            urls = [link]
        }
        guard !urls.isEmpty else { return nil }
        self.urls = urls.map { $0.isFileURL ? ($0 as NSURL).filePathURL ?? $0 : $0 }
        title = pasteboard.string(forType: Self.titleType)
    }

    static func webLink(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.contains(where: \.isWhitespace),
              let url = URL(string: trimmed),
              ["http", "https"].contains(url.scheme?.lowercased()),
              url.host() != nil else { return nil }
        return url
    }
}

@MainActor
protocol PanelDropHandling: AnyObject {
    func dragMoved(_ info: NSDraggingInfo) -> NSDragOperation
    func dragLeft()
    func performDrop(_ info: NSDraggingInfo) -> Bool
}

// Drops are taken by the whole window rather than SwiftUI views, which are still animating in when a drag arrives.
final class NotchHostingView<Content: View>: NSHostingView<Content> {
    weak var dropHandler: PanelDropHandling?

    required init(rootView: Content) {
        super.init(rootView: rootView)
        registerForDraggedTypes(TrayDrop.pasteboardTypes)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        dropHandler?.dragMoved(sender) ?? []
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        dropHandler?.dragMoved(sender) ?? []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        dropHandler?.dragLeft()
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        dropHandler?.dragLeft()
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { true }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        dropHandler?.performDrop(sender) ?? false
    }
}

extension NotchModel: PanelDropHandling {
    private func zone(of info: NSDraggingInfo) -> TrayDropZone {
        TrayDropZone.at(info.draggingLocation, isConverting: tab == .tray && converter.isPresented)
    }

    func dragMoved(_ info: NSDraggingInfo) -> NSDragOperation {
        let zone = zone(of: info)
        guard isOpen, accepts(info, in: zone) else {
            dropTarget = nil
            return []
        }
        if tab != .tray { tab = .tray }
        if dropTarget != zone { dropTarget = zone }
        let allowed = info.draggingSourceOperationMask
        return [NSDragOperation.link, .copy, .generic].first(where: allowed.contains) ?? []
    }

    func dragLeft() {
        dropTarget = nil
    }

    func performDrop(_ info: NSDraggingInfo) -> Bool {
        let zone = zone(of: info)
        dropTarget = nil
        guard isOpen, accepts(info, in: zone), let drop = TrayDrop(pasteboard: info.draggingPasteboard) else {
            return false
        }
        switch zone {
        case .airDrop: sendWithAirDrop(drop.urls)
        case .convert: converter.add(drop.urls)
        case .tray: tray.add(drop.urls, title: drop.title)
        }
        return true
    }

    private func accepts(_ info: NSDraggingInfo, in zone: TrayDropZone) -> Bool {
        if info.draggingSource != nil, !(info.draggingSource is TrayItemNSView && zone != .tray) {
            return false
        }
        guard let drop = TrayDrop(pasteboard: info.draggingPasteboard) else { return false }
        return zone != .convert || drop.urls.contains { FileKind(url: $0) != nil || !$0.isFileURL }
    }
}
