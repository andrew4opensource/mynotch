import AVFoundation
import ImageIO
import PDFKit
import Testing
import UniformTypeIdentifiers
@testable import MyNotch

struct ConversionFormatTests {
    private let heic = URL(filePath: "/tmp/a.HEIC")
    private let mp3 = URL(filePath: "/tmp/a.mp3")
    private let webm = URL(filePath: "/tmp/a.webm")

    @Test func readsTheKindFromTheExtension() {
        #expect(FileKind(url: heic) == .image)
        #expect(FileKind(url: mp3) == .audio)
        #expect(FileKind(url: webm) == .video)
        #expect(FileKind(url: URL(filePath: "/tmp/a.pdf")) == .pdf)
        #expect(FileKind(url: URL(filePath: "/tmp/a.docx")) == nil)
        #expect(FileKind(url: URL(string: "https://example.com/a.png")!) == nil)
        #expect(FileKind(url: URL(filePath: "/tmp/a.png", directoryHint: .isDirectory)) == nil)
    }

    @Test func doesNotOfferTheFormatEveryInputAlreadyHas() {
        #expect(!OutputFormat.offered(for: .audio, inputs: [mp3]).contains(.mp3))
        #expect(OutputFormat.offered(for: .audio, inputs: [mp3, URL(filePath: "/tmp/b.wav")]).contains(.mp3))
        #expect(!OutputFormat.offered(for: .image, inputs: [heic]).contains(.heic))
    }

    @Test func needsFFmpegOnlyForWhatMacOSCannotDo() {
        #expect(OutputFormat.wav.isAvailable(for: [mp3], hasFFmpeg: false))
        #expect(!OutputFormat.mp3.isAvailable(for: [heic], hasFFmpeg: false))
        #expect(!OutputFormat.mp4.isAvailable(for: [webm], hasFFmpeg: false))
        #expect(OutputFormat.mp4.isAvailable(for: [webm], hasFFmpeg: true))
    }

    @Test func offersCompressionForEveryKind() {
        for (kind, file) in [(FileKind.image, heic), (.audio, mp3), (.video, webm), (.pdf, URL(filePath: "/tmp/a.pdf"))] {
            #expect(OutputFormat.offered(for: kind, inputs: [file]).contains(.compress))
        }
    }

    @Test func compressionNeedsToolsOnlyWhereMacOSFallsShort() {
        let jpg = URL(filePath: "/tmp/a.jpg")
        let mp4 = URL(filePath: "/tmp/a.mp4")
        let pdf = URL(filePath: "/tmp/a.pdf")
        #expect(OutputFormat.compress.isAvailable(for: [jpg, mp4], hasFFmpeg: false, hasGhostscript: false))
        #expect(!OutputFormat.compress.isAvailable(for: [mp3], hasFFmpeg: false))
        #expect(!OutputFormat.compress.isAvailable(for: [pdf], hasFFmpeg: true, hasGhostscript: false))
        #expect(OutputFormat.compress.missingTool(for: [pdf], hasFFmpeg: true, hasGhostscript: false) == "ghostscript")
        #expect(OutputFormat.compress.missingTool(for: [mp3], hasFFmpeg: false, hasGhostscript: true) == "ffmpeg")
    }

    @Test func keepsTheFormatWhenCompressing() {
        #expect(Compressor.outputExtension(for: URL(filePath: "/tmp/a.JPEG")) == "jpg")
        #expect(Compressor.outputExtension(for: URL(filePath: "/tmp/a.png")) == "png")
        #expect(Compressor.outputExtension(for: URL(filePath: "/tmp/a.wav")) == "flac")
        #expect(Compressor.outputExtension(for: URL(filePath: "/tmp/a.m4v")) == "mp4")
    }

    @Test func readsTheDurationFFmpegPrints() {
        #expect(FFmpeg.seconds(inDurationLine: "  Duration: 00:01:02.50, start: 0.0") == 62.5)
        #expect(FFmpeg.seconds(inDurationLine: "  Duration: N/A, bitrate: N/A") == nil)
    }

    @Test func splitsTheConvertColumnFromItsNeighbours() {
        #expect(TrayDropZone.at(CGPoint(x: 220, y: 80)) == .convert)
        #expect(TrayDropZone.at(CGPoint(x: 600, y: 80), isConverting: true) == .convert)
    }

    @Test func ranksConversionBelowMeetingsAndAboveMusic() {
        let busy = ClosedActivity.conversion(isBusy: true, hasNotice: false)
        #expect(ClosedActivity.shown(among: [busy, .music, .agentWorking]) == .conversion)
        #expect(ClosedActivity.shown(among: [busy, .timeSensitive]) == .timeSensitive)
        #expect(ClosedActivity.conversion(isBusy: false, hasNotice: false) == nil)
    }
}

@MainActor
final class ConversionStoreTests {
    private let folder: URL
    private let downloads: URL
    private let store: ConversionStore

    init() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "ConverterTests-\(UUID().uuidString)")
        downloads = folder.appending(path: "Downloads")
        try FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: true)
        store = ConversionStore(folder: folder.appending(path: "Converted"), downloads: downloads)
    }

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    private func makeImage(_ name: String, type: UTType = .png) throws -> URL {
        let url = folder.appending(path: name)
        let context = CGContext(
            data: nil, width: 64, height: 48, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        let destination = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, nil)
        #expect(CGImageDestinationFinalize(destination))
        return url
    }

    private func makeSound(_ name: String) throws -> URL {
        let url = folder.appending(path: name)
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44_100)!
        buffer.frameLength = 44_100
        for channel in 0..<2 {
            for frame in 0..<44_100 {
                buffer.floatChannelData![channel][frame] = sin(Float(frame) * 0.06) * 0.5
            }
        }
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        try file.write(from: buffer)
        file.close()
        return url
    }

    private func convert(_ inputs: [URL], to format: OutputFormat) async throws -> [URL] {
        store.clearResults()
        store.add(inputs)
        let job = try #require(store.awaitingChoice)
        store.choose(format, for: job.id)
        await store.waitUntilIdle()
        #expect(store.failures == [])
        return store.results.map(\.url)
    }

    private func imageType(_ url: URL) -> String? {
        CGImageSourceCreateWithURL(url as CFURL, nil).flatMap { CGImageSourceGetType($0) as String? }
    }

    @Test(arguments: [OutputFormat.jpg, .heic, .tiff])
    func convertsPictures(format: OutputFormat) async throws {
        let outputs = try await convert([makeImage("a.png")], to: format)
        #expect(outputs.map(\.lastPathComponent) == ["a.\(format.rawValue)"])
        #expect(imageType(outputs[0]) == UTType(filenameExtension: format.rawValue)?.identifier)
        #expect(store.notice == .done)
    }

    @Test(arguments: [OutputFormat.png, .jpg, .pdf])
    func convertsSVGs(format: OutputFormat) async throws {
        let url = folder.appending(path: "logo.svg")
        try """
        <svg xmlns="http://www.w3.org/2000/svg" width="100" height="50"><rect width="100" height="50" fill="red"/></svg>
        """.write(to: url, atomically: true, encoding: .utf8)
        let outputs = try await convert([url], to: format)
        #expect(outputs.map(\.lastPathComponent) == ["logo.\(format.rawValue)"])
        if format != .pdf {
            let source = try #require(CGImageSourceCreateWithURL(outputs[0] as CFURL, nil))
            let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
            #expect(image.width == 2048 && image.height == 1024)
        }
    }

    @Test func offersNoCompressionForSVGsOnly() {
        let svg = URL(filePath: "/tmp/a.svg")
        #expect(FileKind(url: svg) == .image)
        #expect(!OutputFormat.offered(for: .image, inputs: [svg]).contains(.compress))
        #expect(OutputFormat.offered(for: .image, inputs: [svg, URL(filePath: "/tmp/a.png")]).contains(.compress))
    }

    @Test func combinesPicturesIntoOnePDFAndSplitsItAgain() async throws {
        let pdf = try await convert([makeImage("a.png"), makeImage("b.png")], to: .pdf)
        #expect(pdf.map(\.lastPathComponent) == ["Combined.pdf"])
        #expect(PDFDocument(url: pdf[0])?.pageCount == 2)

        let pages = try await convert(pdf, to: .png)
        #expect(pages.map(\.lastPathComponent) == ["Combined-1.png", "Combined-2.png"])
    }

    @Test(arguments: [OutputFormat.m4a, .flac, .aiff])
    func convertsSoundWithoutFFmpeg(format: OutputFormat) async throws {
        let outputs = try await convert([makeSound("a.wav")], to: format)
        let converted = try AVAudioFile(forReading: outputs[0])
        #expect(abs(Double(converted.length) / converted.processingFormat.sampleRate - 1) < 0.1)
    }

    @Test(.enabled(if: FFmpeg.locate() != nil))
    func goesThroughFFmpegAndBack() async throws {
        let mp3 = try await convert([makeSound("a.wav")], to: .mp3)
        #expect(mp3.map(\.pathExtension) == ["mp3"])
        let ogg = try await convert(mp3, to: .ogg)
        let wav = try await convert(ogg, to: .wav)
        #expect(try AVAudioFile(forReading: wav[0]).length > 40_000)
    }

    @Test(.enabled(if: FFmpeg.locate() != nil))
    func convertsVideo() async throws {
        let clip = folder.appending(path: "clip.mp4")
        let maker = Process()
        maker.executableURL = FFmpeg.locate()
        maker.arguments = [
            "-nostdin", "-loglevel", "error", "-f", "lavfi", "-i", "testsrc=size=640x360:rate=24:duration=2",
            "-f", "lavfi", "-i", "sine=duration=2", "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac", "-shortest", clip.path,
        ]
        try maker.run()
        maker.waitUntilExit()

        let mov = try await convert([clip], to: .mov)
        let mp4 = try await convert(mov, to: .mp4)
        #expect(mp4.map(\.pathExtension) == ["mp4"])
        let sound = try await convert([clip], to: .m4a)
        #expect(try AVAudioFile(forReading: sound[0]).length > 0)
        let gif = try await convert([clip], to: .gif)
        let source = try #require(CGImageSourceCreateWithURL(gif[0] as CFURL, nil))
        #expect(CGImageSourceGetCount(source) > 20)
        #expect(CGImageSourceCreateImageAtIndex(source, 0, nil)?.width == Converter.gifWidth)
        let webm = try await convert([clip], to: .webm)
        #expect(webm.map(\.pathExtension) == ["webm"])
    }

    @Test func compressesAJPEGAndKeepsItAJPEG() async throws {
        let url = folder.appending(path: "noise.jpg")
        let side = 1200
        let context = CGContext(
            data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )!
        let pixels = context.data!.assumingMemoryBound(to: UInt8.self)
        for index in 0..<(context.bytesPerRow * side) { pixels[index] = UInt8.random(in: 0...255) }
        let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, [kCGImageDestinationLossyCompressionQuality: 1.0] as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        let outputs = try await convert([url], to: .compress)
        let output = try #require(outputs.first)
        #expect(output.pathExtension == "jpg")
        let before = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        let after = try output.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        #expect(after < before / 2)
    }

    @Test func reportsABrokenFileAndFinishesTheRest() async throws {
        let broken = folder.appending(path: "broken.png")
        try Data("nope".utf8).write(to: broken)
        store.add([broken, try makeImage("a.png")])
        store.choose(.jpg, for: try #require(store.awaitingChoice).id)
        await store.waitUntilIdle()
        #expect(store.results.map(\.name) == ["a.jpg"])
        #expect(store.failures.map(\.name) == ["broken.png"])
    }

    @Test func groupsByKindAndQueuesLaterChoices() async throws {
        store.add([try makeImage("a.png"), try makeSound("a.wav"), folder.appending(path: "notes.docx")])
        #expect(store.jobs.map(\.kind) == [.image, .audio])
        #expect(store.failures.map(\.name) == ["notes.docx"])
        store.choose(.jpg, for: store.jobs[0].id)
        store.choose(.flac, for: store.jobs[1].id)
        #expect(store.queuedCount == 1)
        await store.waitUntilIdle()
        #expect(store.results.map(\.name) == ["a.jpg", "a.flac"])
        #expect(store.jobs.isEmpty)
    }

    @Test func cancellingLeavesNoResultAndNoNotice() async throws {
        store.add([try makeSound("a.wav")])
        store.choose(.flac, for: try #require(store.awaitingChoice).id)
        store.cancel()
        await store.waitUntilIdle()
        #expect(store.results.isEmpty)
        #expect(store.failures.isEmpty)
        #expect(store.notice == nil)
    }

    @Test func savesToDownloadsWithoutOverwriting() async throws {
        try Data().write(to: downloads.appending(path: "a.jpg"))
        _ = try await convert([makeImage("a.png")], to: .jpg)
        store.saveToDownloads(store.results.map(\.id))
        #expect(FileManager.default.fileExists(atPath: downloads.appending(path: "a 2.jpg").path))
        #expect(store.results[0].isSaved)
    }

    @Test func expiresAfterADayUnlessKeptInTheTray() async throws {
        let kept = try await convert([makeImage("a.png")], to: .jpg)[0]
        let dropped = try await convert([makeImage("b.png")], to: .jpg)[0]
        store.keptFiles = { [kept] }
        store.removeExpired()
        #expect(FileManager.default.fileExists(atPath: dropped.path))
        store.removeExpired(now: .now + ConversionStore.lifetime + 60)
        #expect(FileManager.default.fileExists(atPath: kept.path))
        #expect(!FileManager.default.fileExists(atPath: dropped.path))
        #expect(store.results.isEmpty)
    }

    @Test func backKeepsTheQueueButClearsFinishedResults() async throws {
        _ = try await convert([makeImage("a.png")], to: .jpg)
        store.stepAsideIfIdle()
        #expect(!store.isPresented)
        #expect(!store.results.isEmpty)
        store.present()
        store.dismiss()
        #expect(store.results.isEmpty)
        #expect(!store.isPresented)
    }
}


struct LinkDownloadTests {
    private let url = URL(string: "https://www.youtube.com/watch?v=abc")!
    private let ffmpeg = URL(filePath: "/opt/homebrew/bin/ffmpeg")

    @Test func readsAVideoFromYtdlpJSON() throws {
        let json = #"{"title":"A song","uploader":"Band","duration":212.0,"thumbnail":"https://i.ytimg.com/a.jpg"}"#
        let info = try YTDLP.info(from: Data(json.utf8))
        #expect(info.title == "A song")
        #expect(info.uploader == "Band")
        #expect(info.duration == 212)
        #expect(info.thumbnail == URL(string: "https://i.ytimg.com/a.jpg"))
    }

    @Test func refusesPlaylistsLiveStreamsAndGarbage() {
        #expect(throws: ConversionError("Playlists are not supported. Open a single video")) {
            try YTDLP.info(from: Data(#"{"_type":"playlist","title":"Mix"}"#.utf8))
        }
        #expect(throws: ConversionError("Live streams cannot be saved")) {
            try YTDLP.info(from: Data(#"{"title":"Now","is_live":true}"#.utf8))
        }
        #expect(throws: ConversionError("This link could not be read")) {
            try YTDLP.info(from: Data("not json".utf8))
        }
    }

    @Test func readsDownloadProgress() {
        #expect(abs((YTDLP.progress(inLine: "[download]  45.3% of 10.00MiB at 2.0MiB/s ETA 00:03") ?? 0) - 0.453) < 0.0001)
        #expect(YTDLP.progress(inLine: "[download] 100% of 10.00MiB in 00:05") == 1)
        #expect(YTDLP.progress(inLine: "[Merger] Merging formats into \"a.mp4\"") == nil)
        #expect(YTDLP.progress(inLine: "50% done") == nil)
    }

    @Test func mapsCommonErrorsToPlainReasons() {
        #expect(YTDLP.message(forErrors: "ERROR: [youtube] x: Sign in to confirm your age") == "This video is age-restricted")
        #expect(YTDLP.message(forErrors: "ERROR: [youtube] x: Private video. Sign in") == "This video is private")
        #expect(YTDLP.message(forErrors: "ERROR: Unsupported URL: https://example.com") == "This link is not supported")
        #expect(YTDLP.message(forErrors: "ERROR: unable to extract nsig function") == "yt-dlp may be out of date. Try: brew upgrade yt-dlp")
        #expect(YTDLP.message(forErrors: "ERROR: Unable to download video subtitles for 'en': HTTP Error 429: Too Many Requests") == "The site is limiting requests. Try again later")
        #expect(YTDLP.message(forErrors: "ERROR: something odd happened") == "something odd happened")
        #expect(YTDLP.message(forErrors: "") == "The download failed")
    }

    @Test func buildsOneCommandPerOutput() {
        let folder = URL(filePath: "/tmp/batch")
        let video = YTDLP.downloadArguments(for: .mp4, url: url, folder: folder, ffmpeg: ffmpeg)
        #expect(video.contains("--merge-output-format"))
        #expect(video.contains("--no-playlist"))
        #expect(video.suffix(2) == ["--", url.absoluteString])
        #expect(YTDLP.downloadArguments(for: .mp3, url: url, folder: folder, ffmpeg: ffmpeg).contains("--audio-format"))
        let captions = YTDLP.downloadArguments(for: .subtitles, url: url, folder: folder, ffmpeg: ffmpeg)
        #expect(captions.contains("--skip-download") && captions.contains("--write-subs"))
        let thumbnail = YTDLP.downloadArguments(for: .thumbnail, url: url, folder: folder, ffmpeg: ffmpeg)
        #expect(thumbnail.contains("--write-thumbnail") && thumbnail.contains("png"))
    }

    @Test func keepsTheLinkOutOfOptionParsing() {
        let hostile = URL(string: "https://example.com/--exec=bad")!
        #expect(YTDLP.probeArguments(for: hostile).suffix(2) == ["--", hostile.absoluteString])
    }

    @Test func findsToolsInAnOverrideBeforeTheUsualFolders() throws {
        let suite = "ToolsTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("/bin/ls", forKey: Tools.overrideKey("yt-dlp"))
        #expect(Tools.locate("yt-dlp", defaults: defaults) == URL(filePath: "/bin/ls"))
        defaults.set("/nonexistent/yt-dlp", forKey: Tools.overrideKey("yt-dlp"))
        #expect(Tools.locate("yt-dlp", defaults: defaults) != URL(filePath: "/nonexistent/yt-dlp"))
    }

    @Test @MainActor func refusesLinksWithoutTheTools() {
        let store = ConversionStore(ffmpeg: nil, ytdlp: nil)
        store.addLinks([url])
        #expect(store.linkJobs.isEmpty)
        #expect(store.failures.first?.message == ConversionStore.missingToolsMessage)
    }
}
