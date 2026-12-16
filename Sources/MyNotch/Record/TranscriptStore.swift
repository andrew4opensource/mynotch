import Foundation
import Observation

@MainActor
@Observable
final class TranscriptStore {
    enum State: Equatable {
        case running(TranscriptionEngine)
        case failed(String)
    }

    nonisolated static var defaultDirectory: URL { URL.applicationSupportDirectory.appending(path: "mynotch/Transcripts") }

    private(set) var states: [String: State] = [:]
    private(set) var transcripts: [String: Transcript] = [:]

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let root: URL
    @ObservationIgnored private let apple: TimedTranscribing
    @ObservationIgnored private let whisper: any WhisperTranscribing & TimedTranscribing

    init(
        settings: AppSettings,
        root: URL = TranscriptStore.defaultDirectory,
        apple: TimedTranscribing = AppleTimedTranscriber(),
        whisper: any WhisperTranscribing & TimedTranscribing
    ) {
        self.settings = settings
        self.root = root
        self.apple = apple
        self.whisper = whisper
    }

    nonisolated static func key(for recording: URL) -> String {
        recording.deletingPathExtension().lastPathComponent
    }

    func folder(for recording: URL) -> URL {
        root.appending(path: Self.key(for: recording))
    }

    func audioURL(for recording: URL) -> URL {
        folder(for: recording).appending(path: "mic.m4a")
    }

    private func transcriptURL(for recording: URL) -> URL {
        folder(for: recording).appending(path: "transcript.json")
    }

    func hasAudio(for recording: URL) -> Bool {
        FileManager.default.fileExists(atPath: audioURL(for: recording).path)
    }

    func transcript(for recording: URL) -> Transcript? {
        transcripts[Self.key(for: recording)]
    }

    func state(for recording: URL) -> State? {
        states[Self.key(for: recording)]
    }

    func refresh(_ recording: URL) {
        let key = Self.key(for: recording)
        guard transcripts[key] == nil,
              let data = try? Data(contentsOf: transcriptURL(for: recording)),
              let transcript = try? JSONDecoder().decode(Transcript.self, from: data)
        else { return }
        transcripts[key] = transcript
    }

    func audioReady(for recording: URL) {
        guard settings.autoTranscribeRecordings else { return }
        Task { await transcribe(recording) }
    }

    func transcribe(_ recording: URL, engine requested: TranscriptionEngine? = nil) async {
        let key = Self.key(for: recording)
        if case .running = states[key] { return }
        guard hasAudio(for: recording) else {
            states[key] = .failed("There is no microphone audio for this recording.")
            return
        }
        let engine = requested ?? settings.recordTranscriptionEngine
        let language = settings.voiceLanguage
        if engine == .whisper, !whisper.isDownloaded {
            states[key] = .failed("Download the Whisper model in Settings, under Voice, first.")
            return
        }
        states[key] = .running(engine)
        do {
            let audio = audioURL(for: recording)
            let segments = engine == .apple
                ? try await apple.segments(for: audio, language: language)
                : try await whisper.segments(for: audio, language: language)
            guard !segments.isEmpty else {
                states[key] = .failed("No speech was found.")
                return
            }
            let transcript = Transcript(engine: engine, language: language.rawValue, segments: segments, createdAt: .now)
            try JSONEncoder().encode(transcript).write(to: transcriptURL(for: recording), options: .atomic)
            transcripts[key] = transcript
            states[key] = nil
        } catch {
            states[key] = .failed(error.localizedDescription)
        }
    }

    func write(_ format: SubtitleFormat, for recording: URL, to destination: URL) throws {
        guard let transcript = transcript(for: recording) else { return }
        try format.render(transcript.segments).write(to: destination, atomically: true, encoding: .utf8)
    }

    func remove(_ recording: URL) {
        let key = Self.key(for: recording)
        transcripts[key] = nil
        states[key] = nil
        try? FileManager.default.removeItem(at: folder(for: recording))
    }
}
