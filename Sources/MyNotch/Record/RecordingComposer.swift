import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins

protocol RecordingExporting: Sendable {
    func export(screen: URL, camera: URL?, timeline: CameraTimeline, to output: URL) async throws
}

enum RecordingExportError: LocalizedError {
    case noVideo
    case sessionUnavailable
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .noVideo: "The recording has no video."
        case .sessionUnavailable: "Could not start the export."
        case let .failed(reason): "Export failed: \(reason)"
        }
    }
}

final class CameraInstruction: NSObject, AVVideoCompositionInstructionProtocol, @unchecked Sendable {
    let timeRange: CMTimeRange
    let enablePostProcessing = false
    let containsTweening = true
    let requiredSourceTrackIDs: [NSValue]?
    let passthroughTrackID = kCMPersistentTrackID_Invalid
    let screenTrackID: CMPersistentTrackID
    let cameraTrackID: CMPersistentTrackID
    let box: TimelineBox

    init(timeRange: CMTimeRange, screenTrackID: CMPersistentTrackID, cameraTrackID: CMPersistentTrackID, box: TimelineBox) {
        self.timeRange = timeRange
        self.screenTrackID = screenTrackID
        self.cameraTrackID = cameraTrackID
        self.box = box
        requiredSourceTrackIDs = [NSNumber(value: screenTrackID), NSNumber(value: cameraTrackID)]
    }
}

final class CameraCompositor: NSObject, AVVideoCompositing, @unchecked Sendable {
    private static let context = CIContext(options: [.workingColorSpace: NSNull()])
    private static let pixelFormat: [String: any Sendable] = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]

    var sourcePixelBufferAttributes: [String: any Sendable]? { Self.pixelFormat }
    var requiredPixelBufferAttributesForRenderContext: [String: any Sendable] { Self.pixelFormat }

    func renderContextChanged(_ newRenderContext: AVVideoCompositionRenderContext) {}

    func startRequest(_ request: AVAsynchronousVideoCompositionRequest) {
        guard let instruction = request.videoCompositionInstruction as? CameraInstruction,
              let output = request.renderContext.newPixelBuffer()
        else {
            request.finish(with: RecordingExportError.failed("missing frame"))
            return
        }
        guard let screenBuffer = request.sourceFrame(byTrackID: instruction.screenTrackID) else {
            request.finish(withComposedVideoFrame: output)
            return
        }
        let size = CGSize(width: CVPixelBufferGetWidth(output), height: CVPixelBufferGetHeight(output))
        let layout = instruction.box.timeline.layout(at: request.compositionTime.seconds)
        let camera = request.sourceFrame(byTrackID: instruction.cameraTrackID).map { CIImage(cvPixelBuffer: $0) }
        let image = Self.render(screen: CIImage(cvPixelBuffer: screenBuffer), camera: camera, layout: layout, size: size)
        Self.context.render(image, to: output, bounds: CGRect(origin: .zero, size: size), colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        request.finish(withComposedVideoFrame: output)
    }

    static func render(screen: CIImage, camera: CIImage?, layout: CameraLayout, size: CGSize) -> CIImage {
        guard let camera, camera.extent.width > 0 else { return screen }
        let top = layout.rect(in: size)
        let rect = CGRect(x: top.minX, y: size.height - top.maxY, width: top.width, height: top.height)
        let scale = max(rect.width / camera.extent.width, rect.height / camera.extent.height)
        let scaledWidth = camera.extent.width * scale
        let scaledHeight = camera.extent.height * scale
        var placed = camera.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        if layout.mirrored {
            placed = placed.transformed(by: CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: scaledWidth, ty: 0))
        }
        placed = placed
            .transformed(by: CGAffineTransform(translationX: rect.midX - scaledWidth / 2, y: rect.midY - scaledHeight / 2))
            .cropped(to: rect)

        let radius = layout.shape.cornerFraction * min(rect.width, rect.height)
        let mask = CIFilter.roundedRectangleGenerator()
        mask.extent = rect
        mask.radius = Float(radius)
        mask.color = .white
        let clear = CIImage(color: .clear).cropped(to: rect)
        var result = placed.applyingFilter("CIBlendWithAlphaMask", parameters: [
            kCIInputBackgroundImageKey: clear,
            kCIInputMaskImageKey: mask.outputImage ?? clear,
        ])
        if layout.hasBorder {
            let border = max(2, size.width * 0.002)
            let ring = CIFilter.roundedRectangleGenerator()
            ring.extent = rect.insetBy(dx: -border, dy: -border)
            ring.radius = Float(radius + border)
            ring.color = .white
            if let ringImage = ring.outputImage {
                result = result.composited(over: ringImage)
            }
        }
        return result.composited(over: screen)
    }
}

struct BuiltComposition {
    let composition: AVMutableComposition
    let videoComposition: AVMutableVideoComposition?
    let audioMix: AVMutableAudioMix?
    let renderSize: CGSize
    let duration: CMTime
}

enum RecordingComposer {
    private static let cameraSnapWindow = 0.25

    static func build(screen: URL, camera: URL?, box: TimelineBox?) async throws -> BuiltComposition {
        let screenAsset = AVURLAsset(url: screen)
        guard let screenVideo = try await screenAsset.loadTracks(withMediaType: .video).first else {
            throw RecordingExportError.noVideo
        }
        let videoRange = try await screenVideo.load(.timeRange)
        let duration = min(try await screenAsset.load(.duration), CMTimeRangeGetEnd(videoRange))
        let renderSize = try await screenVideo.load(.naturalSize)
        let composition = AVMutableComposition()
        let fullRange = CMTimeRange(start: .zero, duration: duration)

        guard let videoTrack = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw RecordingExportError.sessionUnavailable
        }
        try videoTrack.insertTimeRange(fullRange, of: screenVideo, at: .zero)

        var parameters: [AVMutableAudioMixInputParameters] = []
        for source in try await screenAsset.loadTracks(withMediaType: .audio) {
            guard let track = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { continue }
            let range = try await source.load(.timeRange)
            try track.insertTimeRange(CMTimeRange(start: range.start, duration: min(range.duration, duration)), of: source, at: range.start)
            let input = AVMutableAudioMixInputParameters(track: track)
            input.setVolume(1, at: .zero)
            parameters.append(input)
        }
        let audioMix: AVMutableAudioMix? = parameters.isEmpty ? nil : {
            let mix = AVMutableAudioMix()
            mix.inputParameters = parameters
            return mix
        }()

        var videoComposition: AVMutableVideoComposition?
        if let camera, let box {
            let cameraAsset = AVURLAsset(url: camera)
            if let cameraSource = try await cameraAsset.loadTracks(withMediaType: .video).first,
               let cameraTrack = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) {
                let range = try await cameraSource.load(.timeRange)
                let firstMedia = try await cameraSource.load(.segments).first { !$0.isEmpty }?.timeMapping.target.start ?? range.start
                let anchor = firstMedia.seconds < Self.cameraSnapWindow ? CMTime.zero : firstMedia
                let available = CMTimeSubtract(CMTimeRangeGetEnd(range), firstMedia)
                try cameraTrack.insertTimeRange(
                    CMTimeRange(start: firstMedia, duration: min(available, CMTimeSubtract(duration, anchor))),
                    of: cameraSource, at: anchor
                )
                let configuration = AVMutableVideoComposition()
                configuration.customVideoCompositorClass = CameraCompositor.self
                configuration.renderSize = renderSize
                configuration.frameDuration = CMTime(value: 1, timescale: 60)
                configuration.instructions = [
                    CameraInstruction(timeRange: fullRange, screenTrackID: videoTrack.trackID, cameraTrackID: cameraTrack.trackID, box: box),
                ]
                videoComposition = configuration
            }
        }
        return BuiltComposition(composition: composition, videoComposition: videoComposition, audioMix: audioMix, renderSize: renderSize, duration: duration)
    }
}

struct RecordingExporter: RecordingExporting {
    func export(screen: URL, camera: URL?, timeline: CameraTimeline, to output: URL) async throws {
        let built = try await RecordingComposer.build(screen: screen, camera: camera, box: TimelineBox(timeline))
        guard let session = AVAssetExportSession(asset: built.composition, presetName: AVAssetExportPresetHEVCHighestQuality) else {
            throw RecordingExportError.sessionUnavailable
        }
        session.videoComposition = built.videoComposition
        session.audioMix = built.audioMix
        try? FileManager.default.removeItem(at: output)
        do {
            try await session.export(to: output, as: .mp4)
        } catch {
            throw RecordingExportError.failed(error.localizedDescription)
        }
    }
}
