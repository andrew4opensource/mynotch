import AVFoundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers

struct ConversionError: LocalizedError, Equatable {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

enum Converter {
    static let gifWidth = 480
    static let gifFrameRate = 12.0
    static let gifMaximumSeconds = 60.0
    private static let pdfScale: CGFloat = 2

    typealias Progress = @Sendable (Double) -> Void

    static func convert(
        _ input: URL,
        to format: OutputFormat,
        into folder: URL,
        ffmpeg: URL?,
        ghostscript: URL? = nil,
        progress: @escaping Progress
    ) async throws -> [URL] {
        let name = input.deletingPathExtension().lastPathComponent
        if format == .compress {
            return [try await Compressor.compress(input, into: folder, ffmpeg: ffmpeg, ghostscript: ghostscript, progress: progress)]
        }
        if format.matches(input) {
            let output = unusedURL(name, format.pathExtension, in: folder)
            try FileManager.default.copyItem(at: input, to: output)
            return [output]
        }
        if FileKind(url: input) == .pdf {
            return try renderPages(of: input, as: format, into: folder, progress: progress)
        }
        let output = unusedURL(format == .cutout ? "\(name)-cutout" : name, format.pathExtension, in: folder)
        do {
            if format.needsFFmpeg(for: input) {
                guard let ffmpeg else { throw ConversionError("This needs ffmpeg") }
                try await FFmpeg.convert(input, to: format, at: output, using: ffmpeg, progress: progress)
            } else if format == .cutout {
                try ImageTools.removeBackground(of: uprightImage(input), writingTo: output)
            } else if format == .text {
                try ImageTools.recognizedText(in: uprightImage(input)).write(to: output, atomically: true, encoding: .utf8)
            } else if format == .pdf {
                _ = try writePDF([input], to: output)
            } else if FileKind(url: input) == .image {
                try writeImage(input, as: format, to: output)
            } else if format == .gif {
                try await writeGIF(input, to: output, progress: progress)
            } else if FileKind(url: input) == .audio, format != .m4a {
                try writeAudio(input, as: format, to: output, progress: progress)
            } else {
                try await export(input, as: format, to: output, progress: progress)
            }
            try Task.checkCancellation()
        } catch {
            try? FileManager.default.removeItem(at: output)
            throw error
        }
        return [output]
    }

    static func unusedURL(_ name: String, _ pathExtension: String, in folder: URL) -> URL {
        var url = folder.appending(path: "\(name).\(pathExtension)")
        var number = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appending(path: "\(name) \(number).\(pathExtension)")
            number += 1
        }
        return url
    }

    // MARK: Images

    static func imageType(_ format: OutputFormat) -> UTType {
        switch format {
        case .jpg: .jpeg
        case .heic: .heic
        case .tiff: .tiff
        default: .png
        }
    }

    static func writeImage(_ input: URL, as format: OutputFormat, to output: URL) throws {
        let image: CGImage
        var properties: [CFString: Any] = [:]
        if ImageTools.isSVG(input) {
            image = try ImageTools.rasterizedSVG(input)
        } else {
            guard let source = CGImageSourceCreateWithURL(input as CFURL, nil),
                  case let primary = CGImageSourceGetPrimaryImageIndex(source),
                  let decoded = CGImageSourceCreateImageAtIndex(source, primary, nil)
            else { throw ConversionError("This picture could not be read") }
            image = decoded
            properties = (CGImageSourceCopyPropertiesAtIndex(source, primary, nil) as? [CFString: Any]) ?? [:]
        }
        guard let destination = CGImageDestinationCreateWithURL(output as CFURL, imageType(format).identifier as CFString, 1, nil)
        else { throw ConversionError("This picture could not be read") }
        properties[kCGImageDestinationLossyCompressionQuality] = 0.92
        // JPEG has no transparency, and ImageIO would turn clear pixels black.
        if format == .jpg, hasAlpha(image) {
            CGImageDestinationAddImage(destination, try flattened(image), properties as CFDictionary)
        } else {
            CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        }
        guard CGImageDestinationFinalize(destination) else { throw ConversionError("The picture could not be written") }
    }

    static func hasAlpha(_ image: CGImage) -> Bool {
        ![.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo)
    }

    private static func bitmap(width: Int, height: Int) throws -> CGContext {
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { throw ConversionError("The picture is too large") }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context
    }

    static func flattened(_ image: CGImage) throws -> CGImage {
        let context = try bitmap(width: image.width, height: image.height)
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let result = context.makeImage() else { throw ConversionError("The picture could not be written") }
        return result
    }

    private static func uprightImage(_ url: URL) throws -> CGImage {
        if ImageTools.isSVG(url) { return try ImageTools.rasterizedSVG(url) }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, CGImageSourceGetPrimaryImageIndex(source), options as CFDictionary)
        else { throw ConversionError("\(url.lastPathComponent) could not be read") }
        return image
    }

    // MARK: PDF

    static func combine(_ images: [URL], into folder: URL) async throws -> (output: URL, unreadable: [URL]) {
        let name = images.count == 1 ? images[0].deletingPathExtension().lastPathComponent : "Combined"
        let output = unusedURL(name, OutputFormat.pdf.rawValue, in: folder)
        do {
            return (output, try writePDF(images, to: output))
        } catch {
            try? FileManager.default.removeItem(at: output)
            throw error
        }
    }

    private static func writePDF(_ images: [URL], to output: URL) throws -> [URL] {
        guard let context = CGContext(output as CFURL, mediaBox: nil, nil) else {
            throw ConversionError("The PDF could not be written")
        }
        defer { context.closePDF() }
        var unreadable: [URL] = []
        for url in images {
            try Task.checkCancellation()
            autoreleasepool {
                guard let image = try? uprightImage(url) else { return unreadable.append(url) }
                var box = CGRect(x: 0, y: 0, width: image.width, height: image.height)
                context.beginPage(mediaBox: &box)
                context.draw(image, in: box)
                context.endPage()
            }
        }
        if unreadable.count == images.count { throw ConversionError("No picture could be read") }
        return unreadable
    }

    private static func renderPages(of input: URL, as format: OutputFormat, into folder: URL, progress: Progress) throws -> [URL] {
        guard let document = PDFDocument(url: input), !document.isLocked, document.pageCount > 0 else {
            throw ConversionError("This PDF is empty or locked")
        }
        let name = input.deletingPathExtension().lastPathComponent
        var outputs: [URL] = []
        do {
            for index in 0..<document.pageCount {
                try Task.checkCancellation()
                try autoreleasepool {
                    guard let page = document.page(at: index) else { return }
                    let bounds = page.bounds(for: .cropBox)
                    let turned = page.rotation % 180 != 0
                    let size = turned ? CGSize(width: bounds.height, height: bounds.width) : bounds.size
                    let context = try bitmap(width: Int(size.width * pdfScale), height: Int(size.height * pdfScale))
                    context.scaleBy(x: pdfScale, y: pdfScale)
                    page.draw(with: .cropBox, to: context)
                    let output = unusedURL(document.pageCount == 1 ? name : "\(name)-\(index + 1)", format.rawValue, in: folder)
                    guard let image = context.makeImage(),
                          let destination = CGImageDestinationCreateWithURL(output as CFURL, imageType(format).identifier as CFString, 1, nil)
                    else { throw ConversionError("The page could not be written") }
                    CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
                    guard CGImageDestinationFinalize(destination) else { throw ConversionError("The page could not be written") }
                    outputs.append(output)
                }
                progress(Double(index + 1) / Double(document.pageCount))
            }
        } catch {
            outputs.forEach { try? FileManager.default.removeItem(at: $0) }
            throw error
        }
        return outputs
    }

    // MARK: Audio

    private static func writeAudio(_ input: URL, as format: OutputFormat, to output: URL, progress: Progress) throws {
        let source = try AVAudioFile(forReading: input)
        let rate = source.processingFormat.sampleRate
        let channels = source.processingFormat.channelCount
        let sourceBits = source.fileFormat.settings[AVLinearPCMBitDepthKey] as? Int ?? 16
        var settings: [String: Any] = [AVSampleRateKey: rate, AVNumberOfChannelsKey: channels]
        switch format {
        case .wav, .aiff:
            settings[AVFormatIDKey] = kAudioFormatLinearPCM
            settings[AVLinearPCMBitDepthKey] = sourceBits > 16 ? 24 : 16
            settings[AVLinearPCMIsFloatKey] = false
            settings[AVLinearPCMIsBigEndianKey] = format == .aiff
        case .flac:
            settings[AVFormatIDKey] = kAudioFormatFLAC
            settings[AVLinearPCMBitDepthKey] = sourceBits > 16 ? 24 : 16
        default:
            throw ConversionError("\(format.label) is not an audio format")
        }
        let target = try AVAudioFile(
            forWriting: output, settings: settings,
            commonFormat: source.processingFormat.commonFormat, interleaved: source.processingFormat.isInterleaved
        )
        defer { target.close() }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: source.processingFormat, frameCapacity: 32_768) else {
            throw ConversionError("This sound could not be read")
        }
        while source.framePosition < source.length {
            try Task.checkCancellation()
            try source.read(into: buffer)
            if buffer.frameLength == 0 { break }
            try target.write(from: buffer)
            progress(Double(source.framePosition) / Double(source.length))
        }
    }

    // MARK: Export sessions

    private static func export(_ input: URL, as format: OutputFormat, to output: URL, progress: @escaping Progress) async throws {
        let asset = AVURLAsset(url: input)
        let preset: String
        let type: AVFileType
        switch format {
        case .m4a:
            guard try await !asset.loadTracks(withMediaType: .audio).isEmpty else { throw ConversionError("There is no sound in this file") }
            (preset, type) = (AVAssetExportPresetAppleM4A, .m4a)
        case .mp4: (preset, type) = (AVAssetExportPresetHighestQuality, .mp4)
        case .mov: (preset, type) = (AVAssetExportPresetPassthrough, .mov)
        default: throw ConversionError("\(format.label) is not a video format")
        }
        guard let session = AVAssetExportSession(asset: asset, presetName: preset) else {
            throw ConversionError("This file cannot become \(format.label)")
        }
        // AVAssetExportSession is built to be watched while it exports, but is not marked Sendable.
        nonisolated(unsafe) let watched = session
        let watcher = Task {
            for await state in watched.states(updateInterval: 0.2) {
                if case let .exporting(exportProgress) = state { progress(exportProgress.fractionCompleted) }
            }
        }
        defer { watcher.cancel() }
        try await session.export(to: output, as: type)
    }

    private static func writeGIF(_ input: URL, to output: URL, progress: Progress) async throws {
        let asset = AVURLAsset(url: input)
        let seconds = try await asset.load(.duration).seconds
        guard seconds <= gifMaximumSeconds else {
            throw ConversionError("GIFs are limited to \(Int(gifMaximumSeconds)) seconds")
        }
        let count = max(1, Int(seconds * gifFrameRate))
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: gifWidth, height: gifWidth * 4)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.5 / gifFrameRate, preferredTimescale: 600)
        guard let destination = CGImageDestinationCreateWithURL(output as CFURL, UTType.gif.identifier as CFString, count, nil) else {
            throw ConversionError("The GIF could not be written")
        }
        CGImageDestinationSetProperties(destination, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        let delay = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 1 / gifFrameRate]] as CFDictionary
        for index in 0..<count {
            try Task.checkCancellation()
            let time = CMTime(seconds: Double(index) / gifFrameRate, preferredTimescale: 600)
            CGImageDestinationAddImage(destination, try await generator.image(at: time).image, delay)
            progress(Double(index + 1) / Double(count))
        }
        guard CGImageDestinationFinalize(destination) else { throw ConversionError("The GIF could not be written") }
    }
}
