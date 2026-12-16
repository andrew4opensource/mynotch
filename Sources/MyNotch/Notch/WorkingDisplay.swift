import AppKit

enum WorkingDisplay {
    static func index(ofScreenFor window: CGRect?, pointer: CGPoint, screens: [CGRect]) -> Int? {
        if let window {
            let areas = screens.map { screen -> CGFloat in
                let overlap = screen.intersection(window)
                return overlap.isNull ? 0 : overlap.width * overlap.height
            }
            if let best = areas.indices.max(by: { areas[$0] < areas[$1] }), areas[best] > 0 {
                return best
            }
        }
        return screens.firstIndex { NSMouseInRect(pointer, $0, false) } ?? screens.indices.first
    }

    @MainActor
    static func current() -> NSScreen? {
        let screens = NSScreen.screens
        let index = index(ofScreenFor: frontmostWindowFrame(), pointer: NSEvent.mouseLocation, screens: screens.map(\.frame))
        return index.map { screens[$0] }
    }

    // Window bounds are readable without Screen Recording or Accessibility permission.
    @MainActor
    private static func frontmostWindowFrame() -> CGRect? {
        guard
            let app = NSWorkspace.shared.frontmostApplication,
            let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]],
            let primaryHeight = NSScreen.screens.first?.frame.height
        else { return nil }

        for window in list {
            guard
                window[kCGWindowOwnerPID as String] as? pid_t == app.processIdentifier,
                window[kCGWindowLayer as String] as? Int == 0,
                let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                let frame = CGRect(dictionaryRepresentation: bounds),
                frame.width > 100, frame.height > 100
            else { continue }
            return CGRect(x: frame.minX, y: primaryHeight - frame.maxY, width: frame.width, height: frame.height)
        }
        return nil
    }
}
