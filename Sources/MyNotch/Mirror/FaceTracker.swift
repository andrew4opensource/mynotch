import AVFoundation
import SwiftUI
import Vision

struct FaceSample: Sendable {
    let center: CGPoint
    let frameAspect: CGFloat
}

struct FaceFraming: Equatable {
    static let neutral = FaceFraming(center: CGPoint(x: 0.5, y: 0.5), zoom: 1, frameAspect: 16.0 / 9.0)
    static let trackingZoom: CGFloat = 1.2

    var center: CGPoint
    var zoom: CGFloat
    var frameAspect: CGFloat

    func transform(for size: CGSize) -> (scale: CGFloat, offset: CGSize) {
        guard size.width > 0, size.height > 0 else { return (1, .zero) }
        let viewAspect = size.width / size.height
        let visibleWidth = min(1, viewAspect / frameAspect)
        let visibleHeight = min(1, frameAspect / viewAspect)
        let faceX = (center.x - (1 - visibleWidth) / 2) / visibleWidth
        let faceY = (center.y - (1 - visibleHeight) / 2) / visibleHeight
        let maxX = size.width * (zoom - 1) / 2
        let maxY = size.height * (zoom - 1) / 2
        let x = min(max(-(faceX - 0.5) * size.width * zoom, -maxX), maxX)
        let y = min(max(-(faceY - 0.5) * size.height * zoom, -maxY), maxY)
        return (zoom, CGSize(width: x, height: y))
    }
}

final class FaceDetector: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    static let interval: TimeInterval = 0.1

    let queue = DispatchQueue(label: "mynotch.mirror.faces", qos: .utility)
    private let onResult: @Sendable (FaceSample?) -> Void
    private var lastRun: TimeInterval = 0

    init(onResult: @escaping @Sendable (FaceSample?) -> Void) {
        self.onResult = onResult
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastRun >= Self.interval,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lastRun = now
        let request = VNDetectFaceRectanglesRequest()
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up)
        guard (try? handler.perform([request])) != nil else { return }
        let aspect = CGFloat(CVPixelBufferGetWidth(pixelBuffer)) / CGFloat(CVPixelBufferGetHeight(pixelBuffer))
        let largest = request.results?
            .max { $0.boundingBox.width * $0.boundingBox.height < $1.boundingBox.width * $1.boundingBox.height }
        guard let box = largest?.boundingBox else {
            onResult(nil)
            return
        }
        let center = CGPoint(x: 1 - box.midX, y: 1 - box.midY)
        onResult(FaceSample(center: center, frameAspect: aspect))
    }
}
