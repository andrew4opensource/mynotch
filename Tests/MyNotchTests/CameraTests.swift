import AVFoundation
import CoreImage
import Foundation
import Testing
@testable import MyNotch

struct CameraTimelineTests {
    @Test func holdsTheLatestKeyframeAtOrBeforeTime() {
        var timeline = CameraTimeline(initial: CameraLayout())
        var moved = CameraLayout()
        moved.centerX = 0.9
        timeline.set(moved, at: 2)
        #expect(timeline.layout(at: 0).centerX == 0.12)
        #expect(timeline.layout(at: 1.99).centerX == 0.12)
        #expect(timeline.layout(at: 2).centerX == 0.9)
        #expect(timeline.layout(at: 100).centerX == 0.9)
    }

    @Test func nearbyEditsMergeIntoOneKeyframe() {
        var timeline = CameraTimeline()
        var layout = CameraLayout()
        for step in 0..<10 {
            layout.centerX = 0.1 + Double(step) * 0.01
            timeline.set(layout, at: 3 + Double(step) * 0.001)
        }
        #expect(timeline.keyframes.count == 2)
        #expect(abs(timeline.layout(at: 3).centerX - 0.19) < 0.0001)
    }

    @Test func replaceAllCollapsesToOneKeyframe() {
        var timeline = CameraTimeline()
        timeline.set(CameraLayout(), at: 5)
        var layout = CameraLayout()
        layout.shape = .rectangle
        timeline.replaceAll(with: layout)
        #expect(timeline.keyframes.count == 1)
        #expect(timeline.layout(at: 9).shape == .rectangle)
    }

    @Test func layoutClampsAndMapsToRect() {
        var layout = CameraLayout()
        layout.centerX = 3
        layout.centerY = -1
        layout.width = 9
        let clamped = layout.clamped()
        #expect(clamped.centerX == 1 && clamped.centerY == 0 && clamped.width == 0.5)

        var wide = CameraLayout()
        wide.shape = .rectangle
        wide.centerX = 0.5
        wide.centerY = 0.5
        wide.width = 0.25
        let rect = wide.rect(in: CGSize(width: 1000, height: 500))
        #expect(rect.width == 250)
        #expect(abs(rect.height - 250 * 9 / 16) < 0.001)
        #expect(abs(rect.midX - 500) < 0.001 && abs(rect.midY - 250) < 0.001)
    }

    @Test func bubbleFrameAndLayoutAreInverse() {
        let area = CGRect(x: 100, y: 50, width: 1000, height: 600)
        var layout = CameraLayout()
        layout.centerX = 0.3
        layout.centerY = 0.7
        let frame = RegionGeometry.bubbleFrame(for: layout, in: area)
        let back = RegionGeometry.layout(forBubble: frame, in: area)
        #expect(abs(back.centerX - 0.3) < 0.0001)
        #expect(abs(back.centerY - 0.7) < 0.0001)
    }

    @Test func regionAndWindowAreasConvertToScreenCoordinates() {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let region = RegionGeometry.screenRect(forRegion: CGRect(x: 100, y: 100, width: 300, height: 200), onScreen: screen)
        #expect(region == CGRect(x: 100, y: 600, width: 300, height: 200))
        let window = RegionGeometry.screenRect(forGlobal: CGRect(x: 50, y: 40, width: 400, height: 300), primaryHeight: 900)
        #expect(window == CGRect(x: 50, y: 560, width: 400, height: 300))
    }
}

struct CameraRenderTests {
    private func solid(_ color: CIColor, size: CGSize) -> CIImage {
        CIImage(color: color).cropped(to: CGRect(origin: .zero, size: size))
    }

    private func pixel(_ image: CIImage, x: Int, y: Int, height: Int) -> (r: UInt8, g: UInt8, b: UInt8) {
        let context = CIContext()
        var bytes = [UInt8](repeating: 0, count: 4)
        context.render(image, toBitmap: &bytes, rowBytes: 4, bounds: CGRect(x: x, y: height - 1 - y, width: 1, height: 1), format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        return (bytes[0], bytes[1], bytes[2])
    }

    @Test func cameraAppearsInsideBubbleOnly() {
        let size = CGSize(width: 400, height: 200)
        var layout = CameraLayout()
        layout.centerX = 0.5
        layout.centerY = 0.5
        layout.width = 0.25
        layout.shape = .roundedSquare
        layout.hasBorder = false
        let output = CameraCompositor.render(
            screen: solid(CIColor(red: 0, green: 0, blue: 1), size: size),
            camera: solid(CIColor(red: 1, green: 0, blue: 0), size: CGSize(width: 160, height: 90)),
            layout: layout, size: size
        )
        let center = pixel(output, x: 200, y: 100, height: 200)
        let corner = pixel(output, x: 10, y: 10, height: 200)
        #expect(center.r > 200 && center.b < 50)
        #expect(corner.b > 200 && corner.r < 50)
    }

    @Test func circleLeavesCornersOfItsBoxOnTheScreen() {
        let size = CGSize(width: 400, height: 400)
        var layout = CameraLayout()
        layout.centerX = 0.5
        layout.centerY = 0.5
        layout.width = 0.5
        layout.hasBorder = false
        let output = CameraCompositor.render(
            screen: solid(CIColor(red: 0, green: 0, blue: 1), size: size),
            camera: solid(CIColor(red: 1, green: 0, blue: 0), size: CGSize(width: 160, height: 90)),
            layout: layout, size: size
        )
        let box = layout.rect(in: size)
        let cornerOfBox = pixel(output, x: Int(box.minX) + 3, y: Int(box.minY) + 3, height: 400)
        #expect(cornerOfBox.b > 200)
    }

    @Test func withoutACameraFrameTheScreenIsUntouched() {
        let size = CGSize(width: 100, height: 100)
        let output = CameraCompositor.render(screen: solid(CIColor(red: 0, green: 1, blue: 0), size: size), camera: nil, layout: CameraLayout(), size: size)
        #expect(pixel(output, x: 12, y: 80, height: 100).g > 200)
    }
}

struct RecordingExportTests {
    func makeVideoForTests(at url: URL, color: (UInt8, UInt8, UInt8), width: Int, height: Int, seconds: Int, firstFrameAt: Double = 0) async throws {
        try await makeVideo(at: url, color: color, width: width, height: height, seconds: seconds, firstFrameAt: firstFrameAt)
    }

    private func makeVideo(at url: URL, color: (UInt8, UInt8, UInt8), width: Int, height: Int, seconds: Int, fragmented: Bool = false, finish: Bool = true, snapshot: URL? = nil, firstFrameAt: Double = 0) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: url.pathExtension == "mp4" ? .mp4 : .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
        ])
        writer.add(input)
        if fragmented { writer.movieFragmentInterval = CMTime(seconds: 1, preferredTimescale: 600) }
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)
        for frame in 0..<(seconds * 10) {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(2)) }
            var buffer: CVPixelBuffer?
            CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, nil, &buffer)
            let pixels = try #require(buffer)
            CVPixelBufferLockBaseAddress(pixels, [])
            let base = try #require(CVPixelBufferGetBaseAddress(pixels)).assumingMemoryBound(to: UInt8.self)
            let stride = CVPixelBufferGetBytesPerRow(pixels)
            for row in 0..<height {
                for column in 0..<width {
                    let offset = row * stride + column * 4
                    base[offset] = color.2
                    base[offset + 1] = color.1
                    base[offset + 2] = color.0
                    base[offset + 3] = 255
                }
            }
            CVPixelBufferUnlockBaseAddress(pixels, [])
            adaptor.append(pixels, withPresentationTime: CMTime(seconds: firstFrameAt + Double(frame) / 10, preferredTimescale: 600))
        }
        if finish {
            input.markAsFinished()
            await writer.finishWriting()
        } else {
            try await Task.sleep(for: .milliseconds(300))
            if let snapshot { try FileManager.default.copyItem(at: url, to: snapshot) }
            writer.cancelWriting()
        }
    }

    @Test func fragmentedFilesSurviveAnInterruptedWrite() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "FragmentTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let snapshot = folder.appending(path: "snapshot.mp4")
        try await makeVideo(at: folder.appending(path: "live.mp4"), color: (0, 0, 255), width: 320, height: 180, seconds: 4, fragmented: true, finish: false, snapshot: snapshot)
        #expect(await RecordingAudio.isPlayable(snapshot))
        let duration = try await AVURLAsset(url: snapshot).load(.duration).seconds
        #expect(duration >= 1)
    }

    @Test func plainFilesAreNotPlayableWhenInterrupted() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PlainTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let snapshot = folder.appending(path: "snapshot.mp4")
        try await makeVideo(at: folder.appending(path: "live.mp4"), color: (0, 0, 255), width: 320, height: 180, seconds: 4, fragmented: false, finish: false, snapshot: snapshot)
        #expect(await RecordingAudio.isPlayable(snapshot) == false)
    }

    @Test func exportAcceptsFragmentedInputs() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "FragmentExport-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let screen = folder.appending(path: "screen.mp4")
        let camera = folder.appending(path: "camera.mov")
        let output = folder.appending(path: "out.mp4")
        try await makeVideo(at: screen, color: (0, 0, 255), width: 640, height: 360, seconds: 3, fragmented: true)
        try await makeVideo(at: camera, color: (255, 0, 0), width: 320, height: 180, seconds: 3, fragmented: true)
        try await RecordingExporter().export(screen: screen, camera: camera, timeline: CameraTimeline(), to: output)
        let duration = try await AVURLAsset(url: output).load(.duration).seconds
        #expect(abs(duration - 3) < 0.3)
    }

    @Test func exportComposesTheCameraOntoTheScreen() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "ExportTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let screen = folder.appending(path: "screen.mp4")
        let camera = folder.appending(path: "camera.mov")
        let output = folder.appending(path: "out.mp4")
        try await makeVideo(at: screen, color: (0, 0, 255), width: 640, height: 360, seconds: 2)
        try await makeVideo(at: camera, color: (255, 0, 0), width: 320, height: 180, seconds: 2)

        var layout = CameraLayout()
        layout.centerX = 0.5
        layout.centerY = 0.5
        layout.width = 0.3
        layout.shape = .roundedSquare
        layout.hasBorder = false
        try await RecordingExporter().export(screen: screen, camera: camera, timeline: CameraTimeline(initial: layout), to: output)

        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: output))
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let image = try await generator.image(at: CMTime(seconds: 1, preferredTimescale: 600)).image
        let data = try #require(image.dataProvider?.data)
        let bytes = try #require(CFDataGetBytePtr(data))
        let bytesPerRow = image.bytesPerRow
        let bytesPerPixel = image.bitsPerPixel / 8
        func color(_ x: Int, _ y: Int) -> (Int, Int, Int) {
            let offset = y * bytesPerRow + x * bytesPerPixel
            return (Int(bytes[offset + 2]), Int(bytes[offset + 1]), Int(bytes[offset]))
        }
        let center = color(image.width / 2, image.height / 2)
        let corner = color(10, 10)
        #expect(center.0 > 150 && center.2 < 100, "center was \(center)")
        #expect(corner.2 > 150 && corner.0 < 100, "corner was \(corner)")
    }
}

struct CameraStartGapTests {
    @Test func cameraCoversTimeZeroEvenWhenItsFirstFrameIsLate() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "GapTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let helper = RecordingExportTests()
        let screen = folder.appending(path: "screen.mp4")
        let camera = folder.appending(path: "camera.mov")
        try await helper.makeVideoForTests(at: screen, color: (0, 0, 255), width: 640, height: 360, seconds: 3)
        try await helper.makeVideoForTests(at: camera, color: (255, 0, 0), width: 320, height: 180, seconds: 3, firstFrameAt: 0.05)

        var layout = CameraLayout()
        layout.centerX = 0.5
        layout.centerY = 0.5
        layout.width = 0.3
        layout.shape = .roundedSquare
        layout.hasBorder = false
        let built = try await RecordingComposer.build(screen: screen, camera: camera, box: TimelineBox(CameraTimeline(initial: layout)))
        let generator = AVAssetImageGenerator(asset: built.composition)
        generator.videoComposition = built.videoComposition
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let image = try await generator.image(at: .zero).image
        let data = try #require(image.dataProvider?.data)
        let bytes = try #require(CFDataGetBytePtr(data))
        let offset = (image.height / 2) * image.bytesPerRow + (image.width / 2) * (image.bitsPerPixel / 8)
        #expect(Int(bytes[offset + 2]) > 150, "red at centre was \(bytes[offset + 2])")
    }
}
