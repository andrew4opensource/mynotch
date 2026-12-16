import Foundation
@preconcurrency import WhisperKit

protocol WhisperTranscribing: Sendable {
    var isDownloaded: Bool { get }
    func prepare(progress: @escaping @Sendable (Double) -> Void) async throws
    func transcribe(_ url: URL, language: VoiceLanguage) async throws -> String
}

actor WhisperEngine: WhisperTranscribing, TimedTranscribing {
    static let variant = "large-v3-v20240930_626MB"
    static let sizeLabel = "626 MB"
    private static let idleLifetime: Duration = .seconds(5 * 60)

    private let base: URL
    private var kit: WhisperKit?
    private var isBusy = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var unloading: Task<Void, Never>?

    init(base: URL = URL.applicationSupportDirectory.appending(path: "mynotch/Models")) {
        self.base = base
    }

    // Written only after the model has loaded once, so an interrupted download never counts as ready.
    private nonisolated var marker: URL { base.appending(path: "\(Self.variant).ready") }

    private nonisolated var modelFolder: URL? {
        guard let path = try? String(contentsOf: marker, encoding: .utf8) else { return nil }
        let folder = base.appending(path: path)
        return FileManager.default.fileExists(atPath: folder.path) ? folder : nil
    }

    nonisolated var isDownloaded: Bool { modelFolder != nil }

    func prepare(progress: @escaping @Sendable (Double) -> Void) async throws {
        guard modelFolder == nil else { return }
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        let folder = try await WhisperKit.download(variant: Self.variant, downloadBase: base) {
            progress($0.fractionCompleted)
        }
        kit = try await load(folder)
        let relative = String(folder.standardizedFileURL.path.dropFirst(base.standardizedFileURL.path.count))
        try relative.write(to: marker, atomically: true, encoding: .utf8)
        scheduleUnload()
    }

    func transcribe(_ url: URL, language: VoiceLanguage) async throws -> String {
        await acquire()
        defer { release() }
        let results = try await run(url, language: language)
        return results.map(\.text).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func segments(for audio: URL, language: VoiceLanguage) async throws -> [TranscriptSegment] {
        await acquire()
        defer { release() }
        let results = try await run(audio, language: language)
        return results.flatMap(\.segments).compactMap { segment in
            let text = segment.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : TranscriptSegment(start: Double(segment.start), end: Double(segment.end), text: text)
        }
    }

    private func acquire() async {
        if isBusy {
            await withCheckedContinuation { waiters.append($0) }
        } else {
            isBusy = true
        }
    }

    private func release() {
        if waiters.isEmpty {
            isBusy = false
        } else {
            waiters.removeFirst().resume()
        }
    }

    private func run(_ url: URL, language: VoiceLanguage) async throws -> [TranscriptionResult] {
        unloading?.cancel()
        defer { scheduleUnload() }
        if kit == nil {
            guard let modelFolder else { throw WhisperError.modelsUnavailable("The Whisper model is not downloaded.") }
            kit = try await load(modelFolder)
        }
        var options = DecodingOptions(
            task: .transcribe,
            usePrefillPrompt: true,
            detectLanguage: true,
            skipSpecialTokens: true,
            chunkingStrategy: .vad
        )
        var results = try await kit?.transcribe(audioPath: url.path, decodeOptions: options) ?? []
        let expected = Set(VoiceLanguage.allCases.map(\.rawValue))
        // Short or noisy Indonesian is often detected as Malay or another neighbour.
        if results.contains(where: { !expected.contains($0.language) }) {
            options.detectLanguage = false
            options.language = language.rawValue
            results = try await kit?.transcribe(audioPath: url.path, decodeOptions: options) ?? []
        }
        return results
    }

    private func load(_ folder: URL) async throws -> WhisperKit {
        try await WhisperKit(WhisperKitConfig(
            downloadBase: base,
            modelFolder: folder.path,
            verbose: false,
            load: true,
            download: false
        ))
    }

    private func scheduleUnload() {
        unloading?.cancel()
        unloading = Task {
            try? await Task.sleep(for: Self.idleLifetime)
            guard !Task.isCancelled else { return }
            kit = nil
        }
    }
}
