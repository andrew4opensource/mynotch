import AppKit

@MainActor
struct WidgetStores {
    let clipboard: ClipboardStore
    let timer: TimerStore
    let notes: NotesStore
    let mirror: MirrorController
    let bookmarks: BookmarkStore
    let usage: [UsageStore]
    let voice: VoiceStore
    let record: RecordStore
    let transcripts: TranscriptStore
    let whisper: WhisperEngine
    let camera: CameraCapture

    init(
        settings: AppSettings,
        defaults: UserDefaults = .standard,
        clipboardDirectory: URL = ClipboardStore.defaultDirectory,
        pasteboard: NSPasteboard = .general,
        voiceDirectory: URL = VoiceStore.defaultDirectory
    ) {
        clipboard = ClipboardStore(settings: settings, directory: clipboardDirectory, pasteboard: pasteboard)
        timer = TimerStore(settings: settings, defaults: defaults)
        notes = NotesStore(defaults: defaults)
        mirror = MirrorController(settings: settings)
        bookmarks = BookmarkStore(defaults: defaults)
        usage = UsageStore.supported.map { UsageStore($0) }
        let whisper = WhisperEngine()
        self.whisper = whisper
        voice = VoiceStore(settings: settings, directory: voiceDirectory, whisper: whisper, pasteboard: pasteboard)
        transcripts = TranscriptStore(settings: settings, whisper: whisper)
        let camera = CameraCapture()
        self.camera = camera
        record = RecordStore(defaults: defaults, recorder: DisplayRecorder(camera: camera), ensureAccess: { await ScreenCaptureAccess.ensure() })
    }

    func start() {
        clipboard.start()
        timer.start()
        mirror.start()
        voice.start()
    }

    func stop() {
        clipboard.stop()
        timer.stop()
        mirror.stopCamera()
        voice.saveForQuit()
    }
}
