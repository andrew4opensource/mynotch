import AVFoundation
import AppKit
import Observation

@MainActor
@Observable
final class VoiceStore {
    enum Phase: Equatable {
        case idle, starting
        case recording(since: Date)
    }

    enum Model: Equatable {
        case missing
        case downloading(Double)
        case ready
        case failed(String)
    }

    enum ExportKind: CaseIterable {
        case text, audio

        var fileExtension: String {
            switch self {
            case .text: "txt"
            case .audio: "m4a"
            }
        }
    }

    static let maximumDuration: TimeInterval = 30 * 60
    static let minimumDuration: TimeInterval = 1
    nonisolated static var defaultDirectory: URL { URL.applicationSupportDirectory.appending(path: "mynotch/Voice") }

    private(set) var notes: [VoiceNote]
    private(set) var phase = Phase.idle
    private(set) var preview = ""
    private(set) var model: Model
    private(set) var access: MicrophoneAccess
    private(set) var transcribing: Set<UUID> = []
    private(set) var problem: String?
    private(set) var playingID: UUID?
    var selectedID: UUID?

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let folder: URL
    @ObservationIgnored private let downloads: URL
    @ObservationIgnored private let recorder: VoiceRecording
    @ObservationIgnored private let whisper: WhisperTranscribing
    @ObservationIgnored private let dictation: FileDictating
    @ObservationIgnored private let pasteboard: NSPasteboard
    @ObservationIgnored private var recordingID: UUID?
    @ObservationIgnored private var limit: Task<Void, Never>?
    @ObservationIgnored private var download: Task<Void, Never>?
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var playback: Task<Void, Never>?
    @ObservationIgnored private var sleepObserver: NSObjectProtocol?

    init(
        settings: AppSettings,
        directory: URL = VoiceStore.defaultDirectory,
        downloads: URL = .downloadsDirectory,
        recorder: VoiceRecording = AVVoiceRecorder(),
        whisper: WhisperTranscribing = WhisperEngine(),
        dictation: FileDictating = AppleDictation(),
        pasteboard: NSPasteboard = .general
    ) {
        self.settings = settings
        folder = directory
        self.downloads = downloads
        self.recorder = recorder
        self.whisper = whisper
        self.dictation = dictation
        self.pasteboard = pasteboard
        let saved = (try? Data(contentsOf: directory.appending(path: "notes.json")))
            .flatMap { try? JSONDecoder().decode([VoiceNote].self, from: $0) } ?? []
        notes = saved
        selectedID = saved.first?.id
        model = whisper.isDownloaded ? .ready : .missing
        access = recorder.access
    }

    var selected: VoiceNote? {
        notes.first { $0.id == selectedID }
    }

    var recordingStart: Date? {
        if case let .recording(since) = phase { since } else { nil }
    }

    var isRecording: Bool { recordingStart != nil }

    func start() {
        sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                Task { await self.stopRecording() }
            }
        }
    }

    func refreshAccess() {
        access = recorder.access
    }

    func toggleRecording() async {
        if isRecording {
            await stopRecording()
        } else {
            await startRecording()
        }
    }

    func startRecording(now: Date = .now) async {
        guard phase == .idle else { return }
        phase = .starting
        problem = nil
        stopPlayback()
        if recorder.access == .notDetermined {
            // A menu bar app is not active on its own, and the system prompt can open behind other windows.
            NSApp?.activate()
            await recorder.requestAccess()
        }
        refreshAccess()
        guard access == .granted else {
            phase = .idle
            problem = "mynotch needs the microphone. Allow it in System Settings → Privacy & Security."
            NSSound.beep()
            return
        }
        let id = UUID()
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            preview = ""
            try recorder.start(
                to: audioURL(id),
                language: settings.voiceLanguage,
                preview: { [weak self] text in
                    guard self?.recordingID == id else { return }
                    self?.preview = text
                },
                interrupted: { [weak self] in
                    Task { await self?.stopRecording() }
                }
            )
        } catch {
            phase = .idle
            problem = error.localizedDescription
            try? FileManager.default.removeItem(at: audioURL(id))
            NSSound.beep()
            return
        }
        recordingID = id
        phase = .recording(since: now)
        downloadModel()
        limit = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.maximumDuration))
            guard !Task.isCancelled else { return }
            await self?.stopRecording()
        }
    }

    func stopRecording(now: Date = .now) async {
        guard let note = closeRecording(now: now) else { return }
        transcribing.insert(note.id)
        var live = note.text
        // Whisper replaces the preview, so there is no point waiting for the preview to finish.
        if whisper.isDownloaded {
            recorder.cancelPreview()
        } else {
            live = await recorder.finalPreview()
            apply(live, from: .apple, to: note.id)
        }
        await transcribe(note.id, language: settings.voiceLanguage)
        transcribing.remove(note.id)
        if settings.voiceAutoCopy { copy(note.id) }
    }

    func saveForQuit() {
        _ = closeRecording(now: .now)
    }

    func retranscribe(_ id: UUID) async {
        guard !transcribing.contains(id), notes.contains(where: { $0.id == id }) else { return }
        transcribing.insert(id)
        defer { transcribing.remove(id) }
        problem = nil
        downloadModel()
        await download?.value
        guard whisper.isDownloaded else { return }
        do {
            let text = try await whisper.transcribe(audioURL(id), language: settings.voiceLanguage)
            apply(text, from: .whisper, to: id)
        } catch {
            problem = "Whisper could not transcribe this note: \(error.localizedDescription)"
        }
    }

    func downloadModel() {
        if whisper.isDownloaded {
            model = .ready
            return
        }
        if case .downloading = model { return }
        model = .downloading(0)
        download = Task { [weak self, whisper] in
            do {
                try await whisper.prepare { fraction in
                    Task { @MainActor in self?.report(fraction) }
                }
                self?.model = .ready
            } catch {
                self?.model = .failed(error.localizedDescription)
            }
        }
    }

    func waitForDownload() async {
        await download?.value
    }

    func updateText(_ text: String, of id: UUID) {
        guard let index = notes.firstIndex(where: { $0.id == id }), notes[index].text != text else { return }
        notes[index].text = text
        notes[index].isEdited = true
        save()
    }

    func delete(_ id: UUID) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        if playingID == id { stopPlayback() }
        notes.remove(at: index)
        if selectedID == id {
            selectedID = notes.isEmpty ? nil : notes[min(index, notes.count - 1)].id
        }
        try? FileManager.default.removeItem(at: audioURL(id))
        try? FileManager.default.removeItem(at: exportFolder(id))
        save()
    }

    func copy(_ id: UUID) {
        guard let note = notes.first(where: { $0.id == id }), !note.text.isEmpty else { return }
        pasteboard.clearContents()
        pasteboard.setString(note.text, forType: .string)
    }

    // Dragging and the Tray need a file with a readable name that stays put.
    func export(_ id: UUID, as kind: ExportKind) -> URL? {
        guard let note = notes.first(where: { $0.id == id }) else { return nil }
        let manager = FileManager.default
        let target = exportFolder(id).appending(path: "\(note.fileName).\(kind.fileExtension)")
        do {
            try manager.createDirectory(at: exportFolder(id), withIntermediateDirectories: true)
            switch kind {
            case .text:
                try note.text.write(to: target, atomically: true, encoding: .utf8)
            case .audio:
                if !manager.fileExists(atPath: target.path) {
                    try manager.copyItem(at: audioURL(id), to: target)
                }
            }
            return target
        } catch {
            problem = error.localizedDescription
            return nil
        }
    }

    @discardableResult
    func saveToDownloads(_ id: UUID, as kind: ExportKind) -> URL? {
        guard let source = export(id, as: kind) else { return nil }
        let target = Converter.unusedURL(source.deletingPathExtension().lastPathComponent, source.pathExtension, in: downloads)
        do {
            try FileManager.default.copyItem(at: source, to: target)
            return target
        } catch {
            problem = error.localizedDescription
            return nil
        }
    }

    func togglePlayback(_ id: UUID) {
        let wasPlaying = playingID == id
        stopPlayback()
        guard !wasPlaying, !isRecording else { return }
        do {
            let player = try AVAudioPlayer(contentsOf: audioURL(id))
            guard player.play() else { return }
            self.player = player
            playingID = id
            playback = Task { [weak self] in
                while !Task.isCancelled, self?.player?.isPlaying == true {
                    try? await Task.sleep(for: .milliseconds(200))
                }
                guard !Task.isCancelled else { return }
                self?.stopPlayback()
            }
        } catch {
            problem = error.localizedDescription
        }
    }

    func stopPlayback() {
        playback?.cancel()
        player?.stop()
        player = nil
        playingID = nil
    }

    func audioURL(_ id: UUID) -> URL {
        folder.appending(path: "\(id.uuidString).m4a")
    }

    private func exportFolder(_ id: UUID) -> URL {
        folder.appending(path: "Exports/\(id.uuidString)")
    }

    private func closeRecording(now: Date) -> VoiceNote? {
        guard let id = recordingID, let started = recordingStart else { return nil }
        limit?.cancel()
        recorder.finish()
        recordingID = nil
        phase = .idle
        let duration = now.timeIntervalSince(started)
        guard duration >= Self.minimumDuration else {
            recorder.cancelPreview()
            try? FileManager.default.removeItem(at: audioURL(id))
            return nil
        }
        let note = VoiceNote(id: id, createdAt: started, duration: duration, text: preview, source: preview.isEmpty ? .none : .apple)
        notes.insert(note, at: 0)
        selectedID = id
        save()
        return note
    }

    private func transcribe(_ id: UUID, language: VoiceLanguage) async {
        if whisper.isDownloaded {
            do {
                let text = try await whisper.transcribe(audioURL(id), language: language)
                if !text.isEmpty {
                    apply(text, from: .whisper, to: id)
                    return
                }
            } catch {
                problem = "Whisper could not transcribe this note: \(error.localizedDescription)"
            }
        }
        guard notes.first(where: { $0.id == id })?.source == TranscriptSource.none else { return }
        do {
            apply(try await dictation.transcribe(audioURL(id), language: language), from: .apple, to: id)
        } catch {
            problem = error.localizedDescription
        }
    }

    private func apply(_ text: String, from source: TranscriptSource, to id: UUID) {
        guard !text.isEmpty, let index = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[index].text = text
        notes[index].source = source
        notes[index].isEdited = false
        save()
    }

    private func report(_ fraction: Double) {
        guard case let .downloading(current) = model, fraction - current >= 0.01 else { return }
        model = .downloading(min(1, fraction))
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try JSONEncoder().encode(notes).write(to: folder.appending(path: "notes.json"), options: .atomic)
        } catch {
            problem = error.localizedDescription
        }
    }
}
