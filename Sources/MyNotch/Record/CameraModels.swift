import CoreGraphics
import Foundation

enum CameraShape: String, Codable, CaseIterable, Identifiable, Sendable {
    case circle, roundedSquare, rectangle

    var id: String { rawValue }

    var aspect: Double { self == .rectangle ? 16.0 / 9.0 : 1 }

    var cornerFraction: Double {
        switch self {
        case .circle: 0.5
        case .roundedSquare: 0.2
        case .rectangle: 0.06
        }
    }

    var title: String {
        switch self {
        case .circle: "Circle"
        case .roundedSquare: "Rounded square"
        case .rectangle: "Rectangle"
        }
    }

    var symbol: String {
        switch self {
        case .circle: "circle"
        case .roundedSquare: "app"
        case .rectangle: "rectangle"
        }
    }
}

struct CameraLayout: Codable, Equatable, Sendable {
    static let widthRange = 0.08...0.5

    var centerX = 0.12
    var centerY = 0.8
    var width = 0.16
    var shape = CameraShape.circle
    var mirrored = true
    var hasBorder = true

    func clamped() -> CameraLayout {
        var layout = self
        layout.centerX = min(max(centerX, 0), 1)
        layout.centerY = min(max(centerY, 0), 1)
        layout.width = min(max(width, Self.widthRange.lowerBound), Self.widthRange.upperBound)
        return layout
    }

    func rect(in size: CGSize) -> CGRect {
        let w = width * size.width
        let h = w / shape.aspect
        return CGRect(x: centerX * size.width - w / 2, y: centerY * size.height - h / 2, width: w, height: h)
    }
}

struct CameraKeyframe: Codable, Equatable, Sendable {
    var time: Double
    var layout: CameraLayout
}

struct CameraTimeline: Codable, Equatable, Sendable {
    private static let mergeWindow = 0.05

    private(set) var keyframes: [CameraKeyframe]

    init(initial layout: CameraLayout = CameraLayout()) {
        keyframes = [CameraKeyframe(time: 0, layout: layout)]
    }

    func layout(at time: Double) -> CameraLayout {
        keyframes.last { $0.time <= time }?.layout ?? keyframes.first?.layout ?? CameraLayout()
    }

    mutating func set(_ layout: CameraLayout, at time: Double) {
        let time = max(0, time)
        if let index = keyframes.firstIndex(where: { abs($0.time - time) < Self.mergeWindow }) {
            keyframes[index].layout = layout
        } else {
            keyframes.append(CameraKeyframe(time: time, layout: layout))
            keyframes.sort { $0.time < $1.time }
        }
    }

    mutating func replaceAll(with layout: CameraLayout) {
        keyframes = [CameraKeyframe(time: 0, layout: layout)]
    }
}

final class TimelineBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: CameraTimeline

    init(_ timeline: CameraTimeline) {
        stored = timeline
    }

    var timeline: CameraTimeline {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}
