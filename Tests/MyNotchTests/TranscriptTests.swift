import Foundation
import Testing
@testable import MyNotch

struct SubtitleFormatTests {
    private let segments = [
        TranscriptSegment(start: 0, end: 2.5, text: "Hello there."),
        TranscriptSegment(start: 3.25, end: 5, text: "This is the second line."),
    ]

    @Test func srtNumbersCuesAndUsesCommaMilliseconds() {
        let srt = SubtitleFormat.srt.render(segments)
        #expect(srt == """
        1
        00:00:00,000 --> 00:00:02,500
        Hello there.

        2
        00:00:03,250 --> 00:00:05,000
        This is the second line.

        """)
    }

    @Test func vttHasHeaderAndDotMilliseconds() {
        let vtt = SubtitleFormat.vtt.render(segments)
        #expect(vtt.hasPrefix("WEBVTT\n\n00:00:00.000 --> 00:00:02.500\nHello there."))
        #expect(vtt.contains("00:00:03.250 --> 00:00:05.000"))
    }

    @Test func plainTextHasNoTimestamps() {
        #expect(SubtitleFormat.txt.render(segments) == "Hello there.\nThis is the second line.\n")
    }

    @Test func timestampsRollOverHours() {
        #expect(SubtitleFormat.stamp(3725.5, separator: ",") == "01:02:05,500")
        #expect(SubtitleFormat.stamp(-3, separator: ",") == "00:00:00,000")
    }

    @Test func longSegmentsSplitIntoCuesWithWrappedLines() {
        let text = "This is a very long sentence that keeps going and going so that a single subtitle cue could never hold it all without becoming unreadable on screen."
        let cues = SubtitleCues.make(from: [TranscriptSegment(start: 10, end: 20, text: text)])
        #expect(cues.count >= 2)
        #expect(cues.first?.start == 10)
        #expect(abs((cues.last?.end ?? 0) - 20) < 0.001)
        for cue in cues {
            #expect(cue.text.split(separator: "\n").count <= 2)
            #expect(cue.text.split(separator: "\n").allSatisfy { $0.count <= SubtitleCues.lineLength + 8 })
        }
        #expect(cues.map(\.text).joined(separator: " ").replacingOccurrences(of: "\n", with: " ") == text)
    }

    @Test func cuesNeverOverlap() {
        let cues = SubtitleCues.make(from: [
            TranscriptSegment(start: 0, end: 5, text: "First part."),
            TranscriptSegment(start: 2, end: 4, text: "Second part."),
        ])
        #expect(cues.count == 2)
        #expect(cues[0].end <= cues[1].start)
    }

    @Test func emptySegmentsProduceNothing() {
        #expect(SubtitleCues.make(from: [TranscriptSegment(start: 0, end: 1, text: "   ")]).isEmpty)
    }
}

private struct FakeTimed: TimedTranscribing {
    var segments: [TranscriptSegment]
    var error: Error?

    func segments(for audio: URL, language: VoiceLanguage) async throws -> [TranscriptSegment] {
        if let error { throw error }
        return segments
    }
}

private final class FakeWhisper: WhisperTranscribing, TimedTranscribing, @unchecked Sendable {
    var isDownloaded: Bool
    var segments: [TranscriptSegment]

    init(isDownloaded: Bool, segments: [TranscriptSegment] = []) {
        self.isDownloaded = isDownloaded
        self.segments = segments
    }

    func prepare(progress: @escaping @Sendable (Double) -> Void) async throws {}
    func transcribe(_ url: URL, language: VoiceLanguage) async throws -> String { "" }
    func segments(for audio: URL, language: VoiceLanguage) async throws -> [TranscriptSegment] { segments }
}

@MainActor
struct TranscriptStoreTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "TranscriptStoreTests-\(UUID().uuidString)")
    private let recording = URL(filePath: "/tmp/Screen Recording 2026-12-07 at 10.00.00.mp4")

    private func makeStore(apple: TimedTranscribing = FakeTimed(segments: [TranscriptSegment(start: 0, end: 1, text: "apple words")]), whisper: FakeWhisper = FakeWhisper(isDownloaded: true, segments: [TranscriptSegment(start: 0, end: 1, text: "whisper words")]), auto: Bool = true) throws -> (TranscriptStore, AppSettings) {
        let settings = AppSettings(defaults: UserDefaults(suiteName: "TranscriptTests-\(UUID().uuidString)")!)
        settings.autoTranscribeRecordings = auto
        let store = TranscriptStore(settings: settings, root: root, apple: apple, whisper: whisper)
        try FileManager.default.createDirectory(at: store.folder(for: recording), withIntermediateDirectories: true)
        try Data("audio".utf8).write(to: store.audioURL(for: recording))
        return (store, settings)
    }

    @Test func transcribesWithTheConfiguredEngineAndPersists() async throws {
        let (store, settings) = try makeStore()
        await store.transcribe(recording)
        #expect(store.transcript(for: recording)?.engine == .apple)
        #expect(store.transcript(for: recording)?.text == "apple words")
        #expect(store.state(for: recording) == nil)

        settings.recordTranscriptionEngine = .whisper
        let reloaded = TranscriptStore(settings: settings, root: root, apple: FakeTimed(segments: []), whisper: FakeWhisper(isDownloaded: true))
        reloaded.refresh(recording)
        #expect(reloaded.transcript(for: recording)?.text == "apple words")
    }

    @Test func retranscribingWithTheOtherEngineReplacesTheTranscript() async throws {
        let (store, _) = try makeStore()
        await store.transcribe(recording)
        await store.transcribe(recording, engine: .whisper)
        #expect(store.transcript(for: recording)?.engine == .whisper)
        #expect(store.transcript(for: recording)?.text == "whisper words")
    }

    @Test func whisperWithoutAModelFailsWithAHint() async throws {
        let (store, settings) = try makeStore(whisper: FakeWhisper(isDownloaded: false))
        settings.recordTranscriptionEngine = .whisper
        await store.transcribe(recording)
        #expect(store.transcript(for: recording) == nil)
        guard case let .failed(message)? = store.state(for: recording) else { Issue.record("expected failure"); return }
        #expect(message.contains("Whisper"))
    }

    @Test func emptyResultsAndErrorsAreReported() async throws {
        let (silent, _) = try makeStore(apple: FakeTimed(segments: []))
        await silent.transcribe(recording)
        #expect(silent.state(for: recording) == .failed("No speech was found."))

        struct Boom: LocalizedError { var errorDescription: String? { "boom" } }
        let (broken, _) = try makeStore(apple: FakeTimed(segments: [], error: Boom()))
        await broken.transcribe(recording)
        #expect(broken.state(for: recording) == .failed("boom"))
    }

    @Test func missingAudioFailsWithoutRunning() async throws {
        let (store, _) = try makeStore()
        try FileManager.default.removeItem(at: store.audioURL(for: recording))
        await store.transcribe(recording)
        #expect(!store.hasAudio(for: recording))
        #expect(store.state(for: recording) != nil)
    }

    @Test func autoTranscribeHonoursTheSetting() async throws {
        let (off, _) = try makeStore(auto: false)
        off.audioReady(for: recording)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(off.transcript(for: recording) == nil)

        let (on, _) = try makeStore(auto: true)
        on.audioReady(for: recording)
        for _ in 0..<50 where on.transcript(for: recording) == nil { try? await Task.sleep(for: .milliseconds(20)) }
        #expect(on.transcript(for: recording) != nil)
    }

    @Test func writesSubtitleFilesAndRemovesEverything() async throws {
        let (store, _) = try makeStore()
        await store.transcribe(recording)
        let destination = root.appending(path: "out.srt")
        try store.write(.srt, for: recording, to: destination)
        #expect(try String(contentsOf: destination, encoding: .utf8).contains("apple words"))

        store.remove(recording)
        #expect(store.transcript(for: recording) == nil)
        #expect(!FileManager.default.fileExists(atPath: store.folder(for: recording).path))
    }
}
