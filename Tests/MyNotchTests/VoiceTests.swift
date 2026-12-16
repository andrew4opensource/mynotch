import AppKit
import Testing
@testable import MyNotch

@MainActor
private final class FakeRecorder: VoiceRecording {
    var access = MicrophoneAccess.granted
    var final = "halo dari apple"
    var live: @MainActor (String) -> Void = { _ in }
    var interrupted: @MainActor () -> Void = {}

    func requestAccess() async { access = .denied }

    func start(
        to url: URL,
        language: VoiceLanguage,
        preview: @escaping @MainActor (String) -> Void,
        interrupted: @escaping @MainActor () -> Void
    ) throws {
        live = preview
        self.interrupted = interrupted
        try Data("audio".utf8).write(to: url)
    }

    func finish() {}
    func finalPreview() async -> String { final }
    func cancelPreview() {}
}

private final class FakeWhisper: WhisperTranscribing, @unchecked Sendable {
    var isDownloaded = false
    var failsDownload = false
    var failsTranscription = false

    struct Failure: Error {}

    func prepare(progress: @escaping @Sendable (Double) -> Void) async throws {
        if failsDownload { throw Failure() }
        isDownloaded = true
    }

    func transcribe(_ url: URL, language: VoiceLanguage) async throws -> String {
        if failsTranscription { throw Failure() }
        return "text from whisper"
    }
}

private struct FakeDictation: FileDictating {
    func transcribe(_ url: URL, language: VoiceLanguage) async throws -> String { "text from the file" }
}

@MainActor
private struct Fixture {
    let directory = URL.temporaryDirectory.appending(path: "voice-\(UUID().uuidString)")
    let recorder = FakeRecorder()
    let whisper = FakeWhisper()
    let pasteboard = NSPasteboard(name: .init("voice-\(UUID().uuidString)"))
    let settings = AppSettings(defaults: UserDefaults(suiteName: "voice-\(UUID().uuidString)")!)
    let start = Date(timeIntervalSinceReferenceDate: 1000)

    func store() -> VoiceStore {
        VoiceStore(
            settings: settings,
            directory: directory,
            downloads: directory.appending(path: "Downloads"),
            recorder: recorder,
            whisper: whisper,
            dictation: FakeDictation(),
            pasteboard: pasteboard
        )
    }

    func record(_ store: VoiceStore, seconds: TimeInterval = 5) async {
        await store.startRecording(now: start)
        await store.stopRecording(now: start.addingTimeInterval(seconds))
    }
}

@MainActor
struct VoiceStoreTests {
    @Test func firstNoteKeepsAppleTextWhileTheModelDownloads() async {
        let fixture = Fixture()
        fixture.whisper.failsDownload = true
        let store = fixture.store()
        await fixture.record(store)
        #expect(store.notes.first?.text == "halo dari apple")
        #expect(store.notes.first?.source == .apple)
    }

    @Test func whisperWritesTheFinalTextOnceDownloaded() async {
        let fixture = Fixture()
        fixture.whisper.isDownloaded = true
        let store = fixture.store()
        await fixture.record(store)
        #expect(store.notes.first?.text == "text from whisper")
        #expect(store.notes.first?.source == .whisper)
        #expect(fixture.store().notes == store.notes)
    }

    @Test func aFailedWhisperRunKeepsTheLivePreview() async {
        let fixture = Fixture()
        fixture.whisper.isDownloaded = true
        fixture.whisper.failsTranscription = true
        let store = fixture.store()
        await store.startRecording(now: fixture.start)
        fixture.recorder.live("pratinjau")
        await store.stopRecording(now: fixture.start.addingTimeInterval(5))
        #expect(store.notes.first?.text == "pratinjau")
        #expect(store.notes.first?.source == .apple)
        #expect(store.problem != nil)
    }

    @Test func aSilentPreviewFallsBackToTheRecordedFile() async {
        let fixture = Fixture()
        fixture.recorder.final = ""
        fixture.whisper.failsDownload = true
        let store = fixture.store()
        await fixture.record(store)
        #expect(store.notes.first?.text == "text from the file")
    }

    @Test func anAppleNoteCanBeRetranscribedWithWhisper() async throws {
        let fixture = Fixture()
        fixture.whisper.failsDownload = true
        let store = fixture.store()
        await fixture.record(store)
        await store.waitForDownload()
        let id = try #require(store.notes.first?.id)
        fixture.whisper.failsDownload = false
        await store.retranscribe(id)
        #expect(store.notes.first?.text == "text from whisper")
        #expect(store.notes.first?.source == .whisper)
    }

    @Test func anAccidentalTapLeavesNothingBehind() async throws {
        let fixture = Fixture()
        let store = fixture.store()
        await fixture.record(store, seconds: 0.4)
        #expect(store.notes.isEmpty)
        #expect(!store.isRecording)
        let files = try FileManager.default.contentsOfDirectory(atPath: fixture.directory.path)
        #expect(!files.contains { $0.hasSuffix(".m4a") })
    }

    @Test func quittingWhileRecordingKeepsTheNote() async {
        let fixture = Fixture()
        let store = fixture.store()
        await store.startRecording(now: .now.addingTimeInterval(-10))
        fixture.recorder.live("belum selesai")
        store.saveForQuit()
        #expect(fixture.store().notes.first?.text == "belum selesai")
    }

    @Test func aDeniedMicrophoneRecordsNothing() async {
        let fixture = Fixture()
        fixture.recorder.access = .notDetermined
        let store = fixture.store()
        await store.startRecording()
        #expect(!store.isRecording)
        #expect(store.problem != nil)
    }

    @Test func copiesOnlyWhenAskedTo() async {
        let fixture = Fixture()
        fixture.whisper.isDownloaded = true
        let store = fixture.store()
        await fixture.record(store)
        #expect(fixture.pasteboard.string(forType: .string) == nil)
        fixture.settings.voiceAutoCopy = true
        await fixture.record(store)
        #expect(fixture.pasteboard.string(forType: .string) == "text from whisper")
    }

    @Test func exportsReadableFilesAndDeletesThemWithTheNote() async throws {
        let fixture = Fixture()
        fixture.whisper.isDownloaded = true
        let store = fixture.store()
        await fixture.record(store)
        let id = try #require(store.notes.first?.id)
        store.updateText("Plan: a/b\nsecond line", of: id)
        try FileManager.default.createDirectory(at: fixture.directory.appending(path: "Downloads"), withIntermediateDirectories: true)

        let text = try #require(store.export(id, as: .text))
        let audio = try #require(store.export(id, as: .audio))
        #expect(text.lastPathComponent == "Plan  a b.txt")
        #expect(audio.lastPathComponent == "Plan  a b.m4a")
        let saved = try #require(store.saveToDownloads(id, as: .text))
        #expect(try String(contentsOf: saved, encoding: .utf8) == "Plan: a/b\nsecond line")

        store.delete(id)
        #expect(!FileManager.default.fileExists(atPath: text.path))
        #expect(!FileManager.default.fileExists(atPath: store.audioURL(id).path))
        #expect(FileManager.default.fileExists(atPath: saved.path))
    }
}

struct VoiceModelTests {
    @Test func recordingOutranksConversionButNotAlerts() {
        #expect(ClosedActivity.shown(among: [.conversion, .recording, .agentWorking]) == .recording)
        #expect(ClosedActivity.shown(among: [.recording, .timeSensitive]) == .timeSensitive)
    }

    @Test func dictationReplacesVolatileTextWithFinalText() {
        var text = DictationText()
        text.apply("halo", isFinal: false)
        text.apply("Halo semua.", isFinal: true)
        text.apply(" apa", isFinal: false)
        #expect(text.text == "Halo semua. apa")
    }
}
