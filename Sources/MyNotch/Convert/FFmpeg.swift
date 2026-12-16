import Foundation

enum FFmpeg {
    static func locate() -> URL? {
        Tools.locate("ffmpeg")
    }

    static func arguments(for format: OutputFormat) -> [String] {
        let evenSize = "scale=trunc(iw/2)*2:trunc(ih/2)*2"
        return switch format {
        case .mp3: ["-vn", "-c:a", "libmp3lame", "-b:a", "320k"]
        case .ogg: ["-vn", "-c:a", "libopus", "-b:a", "192k"]
        case .wav: ["-vn", "-c:a", "pcm_s16le"]
        case .aiff: ["-vn", "-c:a", "pcm_s16be"]
        case .flac: ["-vn", "-c:a", "flac"]
        case .m4a: ["-vn", "-c:a", "aac", "-b:a", "256k"]
        case .mp4: ["-vf", evenSize, "-c:v", "libx264", "-crf", "20", "-pix_fmt", "yuv420p", "-c:a", "aac", "-movflags", "+faststart"]
        case .mov: ["-vf", evenSize, "-c:v", "libx264", "-crf", "20", "-pix_fmt", "yuv420p", "-c:a", "aac"]
        case .webm: ["-c:v", "libvpx-vp9", "-crf", "32", "-b:v", "0", "-row-mt", "1", "-c:a", "libopus"]
        case .gif: [
            "-t", "\(Int(Converter.gifMaximumSeconds))",
            "-vf", "fps=\(Int(Converter.gifFrameRate)),scale='min(\(Converter.gifWidth),iw)':-2:flags=lanczos,split[a][b];[a]palettegen[p];[b][p]paletteuse",
        ]
        default: []
        }
    }

    static func seconds(inDurationLine line: String) -> Double? {
        guard let start = line.range(of: "Duration: ") else { return nil }
        let parts = line[start.upperBound...].prefix { $0 != "," }.split(separator: ":").compactMap { Double($0) }
        return parts.count == 3 ? parts[0] * 3600 + parts[1] * 60 + parts[2] : nil
    }

    static func convert(
        _ input: URL,
        to format: OutputFormat,
        at output: URL,
        using ffmpeg: URL,
        progress: @escaping Converter.Progress
    ) async throws {
        try await run(input, arguments: arguments(for: format), at: output, using: ffmpeg, progress: progress)
    }

    static func run(
        _ input: URL,
        arguments: [String],
        at output: URL,
        using ffmpeg: URL,
        progress: @escaping Converter.Progress
    ) async throws {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = ffmpeg
        process.arguments = ["-nostdin", "-hide_banner", "-y", "-nostats", "-progress", "pipe:1", "-i", input.path]
            + arguments + [output.path]
        process.standardOutput = pipe
        process.standardError = pipe
        try Task.checkCancellation()
        try process.run()
        let running = RunningProcess(process)
        try await withTaskCancellationHandler {
            var duration: Double?
            var lastMessage = "ffmpeg failed"
            for try await line in pipe.fileHandleForReading.bytes.lines {
                if duration == nil, let found = seconds(inDurationLine: line) {
                    duration = found
                } else if line.hasPrefix("out_time_us="), let duration, duration > 0,
                          let microseconds = Double(line.dropFirst("out_time_us=".count)) {
                    progress(min(1, microseconds / 1_000_000 / duration))
                } else if line.contains("rror") {
                    lastMessage = line
                }
            }
            process.waitUntilExit()
            try Task.checkCancellation()
            guard process.terminationStatus == 0 else { throw ConversionError(lastMessage) }
        } onCancel: {
            running.terminate()
        }
    }
}
