import AVFoundation
import ImageIO
import UniformTypeIdentifiers

enum Compressor {
    static let maximumImageSide = 2560
    static let jpegQuality = 0.7
    static let heicQuality = 0.5

    private static let ffmpegOnly: Set<String> = [
        "gif", "webp", "webm",
        "mp3", "wav", "m4a", "aac", "flac", "aif", "aiff", "caf", "ogg", "oga", "opus",
    ]

    static func needsFFmpeg(_ source: URL) -> Bool {
        ffmpegOnly.contains(source.pathExtension.lowercased())
    }

    static func needsGhostscript(_ source: URL) -> Bool {
        source.pathExtension.lowercased() == "pdf"
    }

    static func outputExtension(for source: URL) -> String {
        switch source.pathExtension.lowercased() {
        case "jpeg": "jpg"
        case "heif": "heic"
        case "tif": "tiff"
        case "bmp": "png"
        case "m4v": "mp4"
        case "wav", "aif", "aiff", "caf": "flac"
        case let other: other
        }
    }

    static func ffmpegArguments(for source: URL) -> [String] {
        let evenSize = "scale=trunc(iw/2)*2:trunc(ih/2)*2"
        switch source.pathExtension.lowercased() {
        case "mp3": return ["-vn", "-c:a", "libmp3lame", "-b:a", "128k"]
        case "m4a", "aac": return ["-vn", "-c:a", "aac", "-b:a", "128k"]
        case "ogg", "oga", "opus": return ["-vn", "-c:a", "libopus", "-b:a", "64k"]
        case "wav", "aif", "aiff", "caf", "flac": return ["-vn", "-c:a", "flac", "-compression_level", "12"]
        case "webm": return ["-vf", evenSize, "-c:v", "libvpx-vp9", "-crf", "40", "-b:v", "0", "-row-mt", "1", "-c:a", "libopus", "-b:a", "96k"]
        case "gif": return ["-vf", "split[a][b];[a]palettegen=max_colors=128[p];[b][p]paletteuse=dither=bayer:bayer_scale=5", "-loop", "0"]
        case "webp": return ["-c:v", "libwebp", "-quality", "70", "-loop", "0"]
        case "png": return ["-vf", "split[a][b];[a]palettegen=max_colors=256[p];[b][p]paletteuse=dither=sierra2_4a", "-c:v", "png", "-compression_level", "9"]
        case "mov": return ["-vf", evenSize, "-c:v", "libx264", "-crf", "28", "-preset", "medium", "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "128k"]
        default: return ["-vf", evenSize, "-c:v", "libx264", "-crf", "28", "-preset", "medium", "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "128k", "-movflags", "+faststart"]
        }
    }

    static func ghostscriptArguments(input: URL, output: URL) -> [String] {
        [
            "-sDEVICE=pdfwrite", "-dCompatibilityLevel=1.5", "-dPDFSETTINGS=/ebook",
            "-dNOPAUSE", "-dBATCH", "-dQUIET", "-dSAFER",
            "-sOutputFile=\(output.path)", input.path,
        ]
    }

    static func compress(
        _ input: URL,
        into folder: URL,
        ffmpeg: URL?,
        ghostscript: URL?,
        progress: @escaping Converter.Progress
    ) async throws -> URL {
        let kind = FileKind(url: input)
        if ImageTools.isSVG(input) { throw ConversionError("SVGs are already text, so there is nothing to compress") }
        let output = Converter.unusedURL(input.deletingPathExtension().lastPathComponent, outputExtension(for: input), in: folder)
        do {
            if kind == .pdf {
                guard let ghostscript else { throw ConversionError("This needs ghostscript") }
                try await runGhostscript(ghostscript, input: input, output: output)
            } else if needsFFmpeg(input) || (input.pathExtension.lowercased() == "png" && ffmpeg != nil) {
                guard let ffmpeg else { throw ConversionError("This needs ffmpeg") }
                try await FFmpeg.run(input, arguments: ffmpegArguments(for: input), at: output, using: ffmpeg, progress: progress)
            } else if kind == .image {
                try writeSmallerImage(input, to: output)
            } else if let ffmpeg {
                try await FFmpeg.run(input, arguments: ffmpegArguments(for: input), at: output, using: ffmpeg, progress: progress)
            } else {
                try await exportSmallerVideo(input, to: output, progress: progress)
            }
            try Task.checkCancellation()
            try requireSmaller(output, than: input)
        } catch {
            try? FileManager.default.removeItem(at: output)
            throw error
        }
        return output
    }

    private static func fileSize(_ url: URL) -> Int {
        (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
    }

    private static func requireSmaller(_ output: URL, than input: URL) throws {
        guard fileSize(output) > 0 else { throw ConversionError("Nothing could be compressed") }
        let outputExtension = output.pathExtension.lowercased()
        let inputExtension = input.pathExtension.lowercased()
        let sameFormat = outputExtension == inputExtension || (outputExtension == "jpg" && inputExtension == "jpeg")
        if sameFormat, fileSize(output) >= fileSize(input) { throw ConversionError("Already as small as it gets") }
    }

    private static func writeSmallerImage(_ input: URL, to output: URL) throws {
        guard let source = CGImageSourceCreateWithURL(input as CFURL, nil) else {
            throw ConversionError("This picture could not be read")
        }
        let primary = CGImageSourceGetPrimaryImageIndex(source)
        let properties = (CGImageSourceCopyPropertiesAtIndex(source, primary, nil) as? [CFString: Any]) ?? [:]
        let width = properties[kCGImagePropertyPixelWidth] as? Int ?? 0
        let height = properties[kCGImagePropertyPixelHeight] as? Int ?? 0
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, min(max(width, height), maximumImageSide)),
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, primary, options as CFDictionary) else {
            throw ConversionError("This picture could not be read")
        }
        let type: UTType = switch output.pathExtension.lowercased() {
        case "jpg": .jpeg
        case "heic": .heic
        case "tiff": .tiff
        default: .png
        }
        guard let destination = CGImageDestinationCreateWithURL(output as CFURL, type.identifier as CFString, 1, nil) else {
            throw ConversionError("The picture could not be written")
        }
        var settings: [CFString: Any] = [:]
        switch type {
        case .jpeg: settings[kCGImageDestinationLossyCompressionQuality] = jpegQuality
        case .heic: settings[kCGImageDestinationLossyCompressionQuality] = heicQuality
        case .tiff: settings[kCGImagePropertyTIFFDictionary] = [kCGImagePropertyTIFFCompression: 5]
        default: break
        }
        CGImageDestinationAddImage(destination, image, settings as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw ConversionError("The picture could not be written") }
    }

    private static func exportSmallerVideo(_ input: URL, to output: URL, progress: @escaping Converter.Progress) async throws {
        let asset = AVURLAsset(url: input)
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetMediumQuality) else {
            throw ConversionError("This video cannot be compressed")
        }
        // AVAssetExportSession is built to be watched while it exports, but is not marked Sendable.
        nonisolated(unsafe) let watched = session
        let watcher = Task {
            for await state in watched.states(updateInterval: 0.2) {
                if case let .exporting(exportProgress) = state { progress(exportProgress.fractionCompleted) }
            }
        }
        defer { watcher.cancel() }
        try await session.export(to: output, as: output.pathExtension.lowercased() == "mov" ? .mov : .mp4)
    }

    private static func runGhostscript(_ ghostscript: URL, input: URL, output: URL) async throws {
        let process = Process()
        let errors = Pipe()
        process.executableURL = ghostscript
        process.arguments = ghostscriptArguments(input: input, output: output)
        process.standardError = errors
        process.standardOutput = FileHandle.nullDevice
        let running = RunningProcess(process)
        try Task.checkCancellation()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                process.terminationHandler = { finished in
                    if finished.terminationStatus == 0 {
                        continuation.resume()
                    } else {
                        let text = String(data: errors.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                        let message = text.split(separator: "\n").last.map(String.init) ?? "ghostscript failed"
                        continuation.resume(throwing: ConversionError(message))
                    }
                }
                do { try process.run() } catch { continuation.resume(throwing: error) }
            }
        } onCancel: {
            running.terminate()
        }
    }
}
