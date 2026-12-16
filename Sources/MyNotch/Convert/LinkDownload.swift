import Foundation

enum LinkOutput: String, CaseIterable, Identifiable {
    case mp4, mp3, subtitles, thumbnail

    var id: String { rawValue }

    var label: String {
        switch self {
        case .mp4: "MP4"
        case .mp3: "MP3"
        case .subtitles: "Subtitles"
        case .thumbnail: "Thumbnail"
        }
    }

    var symbol: String {
        switch self {
        case .mp4: "film"
        case .mp3: "waveform"
        case .subtitles: "captions.bubble"
        case .thumbnail: "photo"
        }
    }

    var activity: String {
        switch self {
        case .mp4: "Downloading video"
        case .mp3: "Downloading audio"
        case .subtitles: "Getting subtitles"
        case .thumbnail: "Getting thumbnail"
        }
    }

    // Video and audio come as separate streams, and each one reports its own 0 to 100%.
    var streamCount: Int { self == .mp4 ? 2 : 1 }
}

struct LinkInfo: Equatable {
    let title: String
    let uploader: String?
    let duration: TimeInterval?
    let thumbnail: URL?
}

struct LinkJob: Identifiable, Equatable {
    let id = UUID()
    let url: URL
    var info: LinkInfo?
    var outputs: Set<LinkOutput> = [.mp4]
    var isConfirmed = false

    var name: String { info?.title ?? url.host() ?? url.absoluteString }
    var orderedOutputs: [LinkOutput] { LinkOutput.allCases.filter(outputs.contains) }
}

enum YTDLP {
    static let outputTemplate = "%(title).120B.%(ext)s"

    static func probeArguments(for url: URL) -> [String] {
        ["--no-playlist", "--flat-playlist", "--dump-single-json", "--skip-download", "--no-warnings", "--", url.absoluteString]
    }

    static func downloadArguments(for output: LinkOutput, url: URL, folder: URL, ffmpeg: URL) -> [String] {
        let common = [
            "--no-playlist", "--no-warnings", "--newline", "--no-mtime",
            "--ffmpeg-location", ffmpeg.path, "-P", folder.path, "-o", outputTemplate,
        ]
        let specific: [String] = switch output {
        case .mp4: ["-f", "bv*+ba/b", "-S", "res,ext:mp4:m4a", "--merge-output-format", "mp4"]
        case .mp3: ["-x", "--audio-format", "mp3", "--audio-quality", "0"]
        case .subtitles: ["--skip-download", "--write-subs", "--write-auto-subs", "--sub-langs", "en,id", "--convert-subs", "srt"]
        case .thumbnail: ["--skip-download", "--write-thumbnail", "--convert-thumbnails", "png"]
        }
        return common + specific + ["--", url.absoluteString]
    }

    static func info(from data: Data) throws -> LinkInfo {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ConversionError("This link could not be read")
        }
        if json["_type"] as? String == "playlist" {
            throw ConversionError("Playlists are not supported. Open a single video")
        }
        if json["is_live"] as? Bool == true {
            throw ConversionError("Live streams cannot be saved")
        }
        return LinkInfo(
            title: (json["title"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "Untitled",
            uploader: json["uploader"] as? String,
            duration: json["duration"] as? Double,
            thumbnail: (json["thumbnail"] as? String).flatMap(URL.init(string:))
        )
    }

    static func progress(inLine line: String) -> Double? {
        guard line.hasPrefix("[download]"),
              let token = line.split(separator: " ").first(where: { $0.hasSuffix("%") }),
              let percent = Double(token.dropLast()) else { return nil }
        return min(1, max(0, percent / 100))
    }

    static func message(forErrors text: String) -> String {
        let lowered = text.lowercased()
        let table: [(needles: [String], message: String)] = [
            (["confirm your age", "age-restricted", "age restricted"], "This video is age-restricted"),
            (["private video"], "This video is private"),
            (["not available in your country", "geo restriction", "blocked it in your country"], "Not available in your region"),
            (["live event", "is live", "live stream"], "Live streams cannot be saved"),
            (["unsupported url"], "This link is not supported"),
            (["video unavailable", "has been removed", "no longer available"], "This video is unavailable"),
            (["members-only", "join this channel"], "This video is for members only"),
            (["http error 429", "too many requests"], "The site is limiting requests. Try again later"),
            (["unable to extract", "http error 403", "nsig", "requested format is not available", "unable to download"],
             "yt-dlp may be out of date. Try: brew upgrade yt-dlp"),
            (["urlopen error", "timed out", "name or service not known", "network is unreachable"], "Could not reach the site"),
        ]
        if let match = table.first(where: { $0.needles.contains(where: lowered.contains) }) { return match.message }
        let last = text.split(separator: "\n").last { $0.hasPrefix("ERROR:") }
        let cleaned = last.map { String($0.dropFirst("ERROR:".count)).trimmingCharacters(in: .whitespaces) }
        return cleaned.map { String($0.prefix(120)) } ?? "The download failed"
    }

    static func probe(_ url: URL, using ytdlp: URL) async throws -> LinkInfo {
        let output = try await run(ytdlp, probeArguments(for: url))
        guard output.status == 0 else { throw ConversionError(message(forErrors: output.errors)) }
        return try info(from: output.data)
    }

    static func download(
        _ output: LinkOutput,
        from url: URL,
        into folder: URL,
        ytdlp: URL,
        ffmpeg: URL,
        progress: @escaping Converter.Progress
    ) async throws -> [URL] {
        let manager = FileManager.default
        let before = Set((try? manager.contentsOfDirectory(atPath: folder.path)) ?? [])
        let process = Process()
        let pipe = Pipe()
        process.executableURL = ytdlp
        process.arguments = downloadArguments(for: output, url: url, folder: folder, ffmpeg: ffmpeg)
        process.environment = Tools.processEnvironment
        process.standardOutput = pipe
        process.standardError = pipe
        process.standardInput = FileHandle.nullDevice
        try Task.checkCancellation()
        try process.run()
        let running = RunningProcess(process)
        var errors = ""
        try await withTaskCancellationHandler {
            var stage = 0
            var last = 0.0
            for try await line in pipe.fileHandleForReading.bytes.lines {
                if let fraction = Self.progress(inLine: line) {
                    if fraction + 0.5 < last { stage = min(stage + 1, output.streamCount - 1) }
                    last = fraction
                    progress((Double(stage) + fraction) / Double(output.streamCount))
                } else if line.hasPrefix("ERROR:") {
                    errors += line + "\n"
                }
            }
            process.waitUntilExit()
            try Task.checkCancellation()
            guard process.terminationStatus == 0 else { throw ConversionError(message(forErrors: errors)) }
        } onCancel: {
            running.terminate()
        }
        let after = (try? manager.contentsOfDirectory(atPath: folder.path)) ?? []
        let made = after.filter { !before.contains($0) && !$0.hasSuffix(".part") && !$0.hasSuffix(".ytdl") }.sorted()
        guard !made.isEmpty else {
            throw ConversionError(output == .subtitles ? "This video has no subtitles" : "Nothing was downloaded")
        }
        return made.map { folder.appending(path: $0) }
    }

    private static func run(_ executable: URL, _ arguments: [String]) async throws -> (status: Int32, data: Data, errors: String) {
        let process = Process()
        let out = Pipe()
        let err = Pipe()
        process.executableURL = executable
        process.arguments = arguments
        process.environment = Tools.processEnvironment
        process.standardOutput = out
        process.standardError = err
        process.standardInput = FileHandle.nullDevice
        try Task.checkCancellation()
        try process.run()
        let running = RunningProcess(process)
        return try await withTaskCancellationHandler {
            async let errorData = Task.detached { err.fileHandleForReading.readDataToEndOfFile() }.value
            let data = await Task.detached { out.fileHandleForReading.readDataToEndOfFile() }.value
            let errors = String(decoding: await errorData, as: UTF8.self)
            process.waitUntilExit()
            try Task.checkCancellation()
            return (process.terminationStatus, data, errors)
        } onCancel: {
            running.terminate()
        }
    }
}
