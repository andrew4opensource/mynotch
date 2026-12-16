import AppKit

extension NSScreen {
    var displayNumber: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }

    // Display numbers change across reconnects; the UUID is stable enough to persist.
    var stableID: String {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(displayNumber)?.takeRetainedValue() else {
            return String(displayNumber)
        }
        return CFUUIDCreateString(nil, uuid) as String
    }

    var metrics: DisplayMetrics {
        DisplayMetrics(
            frame: frame,
            safeAreaTop: safeAreaInsets.top,
            auxiliaryLeftWidth: auxiliaryTopLeftArea?.width ?? 0,
            auxiliaryRightWidth: auxiliaryTopRightArea?.width ?? 0,
            menuBarHeight: frame.maxY - visibleFrame.maxY
        )
    }

    var candidate: DisplayCandidate {
        DisplayCandidate(id: stableID, hasNotch: metrics.hasNotch, isMain: self == NSScreen.screens.first)
    }
}
