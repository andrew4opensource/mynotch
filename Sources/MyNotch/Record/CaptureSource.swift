import CoreGraphics

enum SourceKind: String, CaseIterable, Identifiable, Sendable {
    case display, window, region

    var id: String { rawValue }

    var title: String {
        switch self {
        case .display: "Screen"
        case .window: "Window"
        case .region: "Area"
        }
    }

    var symbol: String {
        switch self {
        case .display: "display"
        case .window: "macwindow"
        case .region: "rectangle.dashed"
        }
    }
}

enum CaptureSource: Equatable, Sendable {
    case display(CGDirectDisplayID)
    case window(CGWindowID)
    case region(displayID: CGDirectDisplayID, rect: CGRect)
}

struct SelectedRegion: Codable, Equatable {
    var displayID: UInt32
    var x: Double
    var y: Double
    var width: Double
    var height: Double

    init(displayID: UInt32, rect: CGRect) {
        self.displayID = displayID
        x = rect.minX
        y = rect.minY
        width = rect.width
        height = rect.height
    }

    var rect: CGRect { CGRect(x: x, y: y, width: width, height: height) }
}

struct CaptureWindow: Equatable, Identifiable, Sendable {
    let id: CGWindowID
    let frame: CGRect
    let title: String
    let appName: String
}

enum RegionGeometry {
    static let minimumSize: CGFloat = 40

    enum Handle: CaseIterable {
        case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left

        var movesLeft: Bool { self == .topLeft || self == .left || self == .bottomLeft }
        var movesRight: Bool { self == .topRight || self == .right || self == .bottomRight }
        var movesTop: Bool { self == .topLeft || self == .top || self == .topRight }
        var movesBottom: Bool { self == .bottomLeft || self == .bottom || self == .bottomRight }
    }

    static func normalized(from a: CGPoint, to b: CGPoint) -> CGRect {
        CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }

    static func flipped(_ rect: CGRect, height: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: height - rect.maxY, width: rect.width, height: rect.height)
    }

    static func local(forGlobal frame: CGRect, displayOrigin: CGPoint) -> CGRect {
        frame.offsetBy(dx: -displayOrigin.x, dy: -displayOrigin.y)
    }

    static func handlePoint(_ handle: Handle, in rect: CGRect) -> CGPoint {
        let x = handle.movesLeft ? rect.minX : handle.movesRight ? rect.maxX : rect.midX
        let y = handle.movesBottom ? rect.minY : handle.movesTop ? rect.maxY : rect.midY
        return CGPoint(x: x, y: y)
    }

    static func handle(at point: CGPoint, in rect: CGRect, radius: CGFloat = 9) -> Handle? {
        Handle.allCases.first { hypot(handlePoint($0, in: rect).x - point.x, handlePoint($0, in: rect).y - point.y) <= radius }
    }

    static func resized(_ rect: CGRect, handle: Handle, to point: CGPoint, within bounds: CGRect) -> CGRect {
        var minX = rect.minX, maxX = rect.maxX, minY = rect.minY, maxY = rect.maxY
        let x = min(max(point.x, bounds.minX), bounds.maxX)
        let y = min(max(point.y, bounds.minY), bounds.maxY)
        if handle.movesLeft { minX = min(x, maxX - minimumSize) }
        if handle.movesRight { maxX = max(x, minX + minimumSize) }
        if handle.movesBottom { minY = min(y, maxY - minimumSize) }
        if handle.movesTop { maxY = max(y, minY + minimumSize) }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    static func moved(_ rect: CGRect, by delta: CGSize, within bounds: CGRect) -> CGRect {
        var moved = rect.offsetBy(dx: delta.width, dy: delta.height)
        moved.origin.x = min(max(moved.minX, bounds.minX), bounds.maxX - moved.width)
        moved.origin.y = min(max(moved.minY, bounds.minY), bounds.maxY - moved.height)
        return moved
    }

    static func isUsable(_ rect: CGRect) -> Bool {
        rect.width >= minimumSize && rect.height >= minimumSize
    }
}

extension RegionGeometry {
    static func screenRect(forGlobal frame: CGRect, primaryHeight: CGFloat) -> CGRect {
        flipped(frame, height: primaryHeight)
    }

    static func screenRect(forRegion rect: CGRect, onScreen screen: CGRect) -> CGRect {
        CGRect(x: screen.minX + rect.minX, y: screen.maxY - rect.maxY, width: rect.width, height: rect.height)
    }

    static func layout(forBubble frame: CGRect, in area: CGRect) -> (centerX: Double, centerY: Double) {
        (Double((frame.midX - area.minX) / area.width), Double((area.maxY - frame.midY) / area.height))
    }

    static func bubbleFrame(for layout: CameraLayout, in area: CGRect) -> CGRect {
        let width = layout.width * area.width
        let height = width / layout.shape.aspect
        let centerX = area.minX + layout.centerX * area.width
        let centerY = area.maxY - layout.centerY * area.height
        return CGRect(x: centerX - width / 2, y: centerY - height / 2, width: width, height: height)
    }
}
