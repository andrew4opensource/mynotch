import Foundation

enum FileKind: String, CaseIterable {
    case image, audio, video, pdf

    private static let extensions: [FileKind: Set<String>] = [
        .image: ["png", "jpg", "jpeg", "heic", "heif", "tif", "tiff", "gif", "webp", "bmp", "svg"],
        .audio: ["mp3", "wav", "m4a", "aac", "flac", "aif", "aiff", "caf", "ogg", "oga", "opus"],
        .video: ["mov", "mp4", "m4v", "webm"],
        .pdf: ["pdf"],
    ]

    init?(url: URL) {
        guard url.isFileURL, !url.hasDirectoryPath else { return nil }
        let type = url.pathExtension.lowercased()
        guard let kind = Self.allCases.first(where: { Self.extensions[$0]!.contains(type) }) else { return nil }
        self = kind
    }

    var formats: [OutputFormat] {
        switch self {
        case .image: [.jpg, .png, .heic, .tiff, .pdf, .cutout, .text, .compress]
        case .audio: [.mp3, .wav, .m4a, .flac, .aiff, .ogg, .compress]
        case .video: [.mp4, .mov, .gif, .m4a, .mp3, .webm, .compress]
        case .pdf: [.png, .jpg, .compress]
        }
    }

    func noun(_ count: Int) -> String {
        let singular = self == .pdf ? "PDF" : self == .audio ? "audio file" : rawValue
        return "\(count) \(singular)\(count == 1 ? "" : "s")"
    }

    var symbol: String {
        switch self {
        case .image: "photo"
        case .audio: "waveform"
        case .video: "film"
        case .pdf: "doc.richtext"
        }
    }
}

enum OutputFormat: String, CaseIterable, Identifiable {
    case png, jpg, heic, tiff, pdf, wav, m4a, flac, aiff, mp3, ogg, mp4, mov, gif, webm, cutout, text, compress

    var id: String { rawValue }

    var label: String {
        switch self {
        case .cutout: "Remove BG"
        case .text: "Copy Text"
        case .compress: "Compress"
        default: rawValue.uppercased()
        }
    }

    var activity: String {
        switch self {
        case .cutout: "Removing background"
        case .text: "Reading text"
        case .compress: "Compressing"
        default: "Making \(label)"
        }
    }

    var pathExtension: String {
        switch self {
        case .cutout: "png"
        case .text: "txt"
        case .compress: ""
        default: rawValue
        }
    }

    func matches(_ url: URL) -> Bool {
        let type = url.pathExtension.lowercased()
        return switch self {
        case .jpg: type == "jpg" || type == "jpeg"
        case .tiff: type == "tif" || type == "tiff"
        case .heic: type == "heic" || type == "heif"
        case .aiff: type == "aif" || type == "aiff"
        default: type == rawValue
        }
    }

    // macOS cannot write MP3, OGG or WebM, and cannot read OGG, Opus or WebM.
    func needsFFmpeg(for source: URL) -> Bool {
        if self == .compress { return Compressor.needsFFmpeg(source) }
        return [.mp3, .ogg, .webm].contains(self) || ["ogg", "oga", "opus", "webm"].contains(source.pathExtension.lowercased())
    }

    func needsGhostscript(for source: URL) -> Bool {
        self == .compress && Compressor.needsGhostscript(source)
    }

    static func offered(for kind: FileKind, inputs: [URL]) -> [OutputFormat] {
        kind.formats.filter { format in
            !inputs.allSatisfy(format.matches) && !(format == .compress && inputs.allSatisfy(ImageTools.isSVG))
        }
    }

    func isAvailable(for inputs: [URL], hasFFmpeg: Bool, hasGhostscript: Bool = true) -> Bool {
        (hasFFmpeg || !inputs.contains(where: needsFFmpeg)) && (hasGhostscript || !inputs.contains(where: needsGhostscript))
    }

    func missingTool(for inputs: [URL], hasFFmpeg: Bool, hasGhostscript: Bool) -> String? {
        if !hasFFmpeg, inputs.contains(where: needsFFmpeg) { return "ffmpeg" }
        if !hasGhostscript, inputs.contains(where: needsGhostscript) { return "ghostscript" }
        return nil
    }
}
