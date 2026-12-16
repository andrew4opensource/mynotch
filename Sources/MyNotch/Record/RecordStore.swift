import AppKit
import CoreGraphics
import Observation

@MainActor
@Observable
final class RecordStore {
    enum Phase: Equatable {
        case idle
        case countdown(Int)
        case starting
        case recording(since: Date)
        case finishing
        case exporting
    }

    nonisolated static var defaultDirectory: URL { URL.moviesDirectory.appending(path: "MyNotch") }

    private(set) var phase = Phase.idle {
        didSet { onChange() }
    }
    var kind = SourceKind.display {
        didSet { problem = nil; onChange() }
    }
    private(set) var region: SelectedRegion?
    private(set) var window: CaptureWindow?
    private(set) var isBarPresented = false {
        didSet { onChange() }
    }
    private(set) var pausedAt: Date?
    private(set) var microphones: [MicrophoneDevice] = []
    var displayID: CGDirectDisplayID?
    var isMicrophoneEnabled: Bool {
        didSet { defaults.set(isMicrophoneEnabled, forKey: Self.microphoneKey) }
    }
    var isSystemAudioEnabled: Bool {
        didSet { defaults.set(isSystemAudioEnabled, forKey: Self.systemAudioKey) }
    }
    var isCountdownEnabled: Bool {
        didSet { defaults.set(isCountdownEnabled, forKey: Self.countdownKey) }
    }
    var microphoneID: String? {
        didSet {
            defaults.set(microphoneID, forKey: Self.microphoneIDKey)
            guard isRecording, recordingHasMicrophone else { return }
            do {
                try recorder.switchMicrophone(to: microphoneID)
            } catch {
                problem = error.localizedDescription
            }
        }
    }
    private(set) var recoverable: [RecoverableRecording] = []
    var isCameraEnabled: Bool {
        didSet { defaults.set(isCameraEnabled, forKey: Self.cameraKey); onChange() }
    }
    var cameraID: String? {
        didSet { defaults.set(cameraID, forKey: Self.cameraIDKey); onChange() }
    }
    private(set) var cameras: [CameraDevice] = []
    private(set) var cameraLayout: CameraLayout
    private(set) var recents: [URL]
    var selected: URL?
    private(set) var lastRecording: URL?
    private(set) var problem: String?
    private(set) var hasAccess: Bool

    @ObservationIgnored var onFinish: (URL) -> Void = { _ in }
    @ObservationIgnored var onChange: () -> Void = {}
    @ObservationIgnored var onPresent: () -> Void = {}
    @ObservationIgnored var onNeedsAttention: () -> Void = {}
    @ObservationIgnored var micAudioDestination: (URL) -> URL? = { _ in nil }
    @ObservationIgnored var onMicAudio: (URL) -> Void = { _ in }
    @ObservationIgnored var onRemove: (URL) -> Void = { _ in }

    @ObservationIgnored private static let regionKey = "recordRegion"
    @ObservationIgnored private static let microphoneKey = "recordMicrophone"
    @ObservationIgnored private static let systemAudioKey = "recordSystemAudio"
    @ObservationIgnored private static let countdownKey = "recordCountdown"
    @ObservationIgnored private static let microphoneIDKey = "recordMicrophoneID"
    @ObservationIgnored private static let cameraKey = "recordCamera"
    @ObservationIgnored private static let cameraIDKey = "recordCameraID"
    @ObservationIgnored private static let layoutKey = "recordCameraLayout"
    @ObservationIgnored private static let recentsKey = "recordRecents"
    @ObservationIgnored private static let recentsLimit = 12
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let directory: URL
    @ObservationIgnored private let recorder: ScreenRecording
    @ObservationIgnored private let hasPermission: () -> Bool
    @ObservationIgnored private let ensureAccess: (() async -> Bool)?
    @ObservationIgnored private let requestPermission: () -> Bool
    @ObservationIgnored private let microphoneAccess: () async -> Bool
    @ObservationIgnored private let cameraAccess: () async -> Bool
    @ObservationIgnored private let exporter: RecordingExporting
    @ObservationIgnored private let extractMicrophone: (URL, URL) async throws -> Void
    @ObservationIgnored private let workDirectory: URL
    @ObservationIgnored private var currentBundle: RecordingBundle?
    @ObservationIgnored private var currentUsesBundle = false
    @ObservationIgnored private var currentJournal: RecordingJournal?
    @ObservationIgnored private var journalTask: Task<Void, Never>?
    @ObservationIgnored private let isPlayable: (URL) async -> Bool
    @ObservationIgnored private var recordingTimeline: CameraTimeline?
    @ObservationIgnored private let countdownTick: Duration
    @ObservationIgnored private var currentURL: URL?
    @ObservationIgnored private var startToken = 0
    @ObservationIgnored private var recordingHasMicrophone = false

    init(
        defaults: UserDefaults = .standard,
        directory: URL = RecordStore.defaultDirectory,
        recorder: ScreenRecording = DisplayRecorder(),
        hasPermission: @escaping () -> Bool = { ScreenCaptureAccess.isGranted },
        requestPermission: @escaping () -> Bool = { ScreenCaptureAccess.request() },
        ensureAccess: (() async -> Bool)? = nil,
        microphoneAccess: @escaping () async -> Bool = { await CaptureMicrophoneAccess.ensure() },
        cameraAccess: @escaping () async -> Bool = { await CameraCaptureAccess.ensure() },
        exporter: RecordingExporting = RecordingExporter(),
        extractMicrophone: @escaping (URL, URL) async throws -> Void = { try await RecordingAudio.extractMicrophone(from: $0, to: $1) },
        isPlayable: @escaping (URL) async -> Bool = { await RecordingAudio.isPlayable($0) },
        workDirectory: URL = URL.applicationSupportDirectory.appending(path: "mynotch/Recordings"),
        countdownTick: Duration = .seconds(1)
    ) {
        self.defaults = defaults
        self.directory = directory
        self.recorder = recorder
        self.hasPermission = hasPermission
        self.ensureAccess = ensureAccess
        self.requestPermission = requestPermission
        self.microphoneAccess = microphoneAccess
        self.cameraAccess = cameraAccess
        self.exporter = exporter
        self.extractMicrophone = extractMicrophone
        self.isPlayable = isPlayable
        self.workDirectory = workDirectory
        let saved = (defaults.stringArray(forKey: Self.recentsKey) ?? [])
            .map { URL(filePath: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
        recents = saved
        selected = saved.first
        isCameraEnabled = defaults.bool(forKey: Self.cameraKey)
        cameraID = defaults.string(forKey: Self.cameraIDKey)
        cameraLayout = defaults.data(forKey: Self.layoutKey).flatMap { try? JSONDecoder().decode(CameraLayout.self, from: $0) } ?? CameraLayout()
        self.countdownTick = countdownTick
        isMicrophoneEnabled = defaults.bool(forKey: Self.microphoneKey)
        isSystemAudioEnabled = defaults.object(forKey: Self.systemAudioKey) as? Bool ?? true
        isCountdownEnabled = defaults.object(forKey: Self.countdownKey) as? Bool ?? true
        microphoneID = defaults.string(forKey: Self.microphoneIDKey)
        hasAccess = hasPermission()
        region = defaults.data(forKey: Self.regionKey).flatMap { try? JSONDecoder().decode(SelectedRegion.self, from: $0) }
    }

    var source: CaptureSource? {
        switch kind {
        case .display: .display(displayID ?? CGMainDisplayID())
        case .window: window.map { .window($0.id) }
        case .region: region.map { .region(displayID: $0.displayID, rect: $0.rect) }
        }
    }

    var canStart: Bool { source != nil && phase == .idle }

    func open() async {
        guard phase == .idle else { return }
        problem = nil
        let granted: Bool
        if let ensureAccess {
            granted = await ensureAccess()
        } else {
            granted = hasPermission() || requestPermission()
        }
        hasAccess = granted
        guard granted else {
            problem = "Screen Recording is off for this copy of mynotch. In System Settings, remove mynotch from Screen Recording with the minus button, open the recorder again, allow it, then restart mynotch."
            onNeedsAttention()
            return
        }
        var notice: String?
        if isMicrophoneEnabled, !(await microphoneAccess()) {
            isMicrophoneEnabled = false
            notice = "Allow mynotch under Microphone in System Settings to record your voice."
        }
        if isCameraEnabled, !(await cameraAccess()) {
            isCameraEnabled = false
            notice = "Allow mynotch under Camera in System Settings to show your face."
        }
        present()
        problem = notice
    }

    func present() {
        problem = nil
        microphones = MicrophoneDevice.available()
        cameras = CameraDevice.available()
        isBarPresented = true
        onPresent()
    }

    func dismiss() {
        guard phase == .idle else { return }
        isBarPresented = false
    }

    func cancelCountdown() {
        guard case .countdown = phase else { return }
        startToken += 1
        phase = .idle
    }

    func toggleMicrophone() {
        isMicrophoneEnabled.toggle()
        if isRecording, recordingHasMicrophone {
            recorder.setMuted(.microphone, !isMicrophoneEnabled)
        }
    }

    func toggleSystemAudio() {
        isSystemAudioEnabled.toggle()
        if isRecording {
            recorder.setMuted(.system, !isSystemAudioEnabled)
        }
    }

    func toggleCamera() async {
        if isCameraEnabled {
            isCameraEnabled = false
            return
        }
        guard await cameraAccess() else {
            problem = "Allow mynotch under Camera in System Settings to show your face."
            return
        }
        problem = nil
        isCameraEnabled = true
    }

    func updateCameraLayout(_ layout: CameraLayout) {
        let layout = layout.clamped()
        guard layout != cameraLayout else { return }
        cameraLayout = layout
        if let data = try? JSONEncoder().encode(layout) {
            defaults.set(data, forKey: Self.layoutKey)
        }
        if case let .recording(since) = phase, recordingTimeline != nil {
            recordingTimeline?.set(layout, at: (pausedAt ?? .now).timeIntervalSince(since))
            scheduleJournal()
        }
        onChange()
    }

    var canToggleMicrophone: Bool { !isRecording || recordingHasMicrophone }

    var isPaused: Bool { pausedAt != nil }

    func togglePause() {
        guard case let .recording(since) = phase else { return }
        if let pausedAt {
            phase = .recording(since: since.addingTimeInterval(Date.now.timeIntervalSince(pausedAt)))
            self.pausedAt = nil
            recorder.resume()
        } else {
            pausedAt = .now
            recorder.pause()
        }
    }

    func select(_ window: CaptureWindow?) {
        self.window = window
        problem = nil
        onChange()
    }

    func select(region: SelectedRegion?) {
        self.region = region
        problem = nil
        if let region, let data = try? JSONEncoder().encode(region) {
            defaults.set(data, forKey: Self.regionKey)
        }
        onChange()
    }

    var isRecording: Bool {
        if case .recording = phase { return true }
        return false
    }

    var isBusy: Bool { phase != .idle }

    func refreshAccess() {
        hasAccess = hasPermission()
    }

    func toggle() async {
        switch phase {
        case .idle: await start()
        case .recording: await stop()
        case .countdown: cancelCountdown()
        case .starting, .finishing, .exporting: break
        }
    }

    func start() async {
        guard phase == .idle else { return }
        problem = nil
        guard let source else {
            problem = kind == .window ? "Click a window to record." : "Drag to choose an area."
            return
        }
        guard hasPermission() else {
            hasAccess = requestPermission()
            if !hasAccess {
                problem = "Allow mynotch under Screen Recording in System Settings, then reopen it."
            }
            return
        }
        hasAccess = true
        let wantsMicrophone = isMicrophoneEnabled
        phase = .starting
        if wantsMicrophone, !(await microphoneAccess()) {
            phase = .idle
            isMicrophoneEnabled = false
            problem = "Allow mynotch under Microphone in System Settings to record your voice."
            return
        }
        startToken += 1
        let token = startToken
        if isCountdownEnabled {
            for count in [3, 2, 1] {
                phase = .countdown(count)
                try? await Task.sleep(for: countdownTick)
                guard startToken == token, case .countdown = phase else { return }
            }
            phase = .starting
        }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let url = directory.appending(path: Self.fileName(for: .now))
            let wantsCamera = isCameraEnabled
            let usesBundle = wantsCamera || wantsMicrophone
            let bundle = try RecordingBundle.create(in: workDirectory)
            currentURL = url
            currentBundle = bundle
            currentUsesBundle = usesBundle
            let options = CaptureOptions(
                source: source, systemAudio: true, microphone: wantsMicrophone, microphoneID: microphoneID,
                cameraURL: wantsCamera ? bundle.cameraURL : nil
            )
            do {
                try await recorder.start(to: usesBundle ? bundle.screenURL : url, options: options)
            } catch {
                bundle.remove()
                throw error
            }
            recordingTimeline = wantsCamera ? CameraTimeline(initial: cameraLayout) : nil
            currentJournal = RecordingJournal(
                startedAt: .now, output: url.path, usesBundleFiles: usesBundle,
                hasCamera: wantsCamera, hasMicrophone: wantsMicrophone, timeline: recordingTimeline
            )
            if let currentJournal { bundle.writeJournal(currentJournal) }
            recordingHasMicrophone = wantsMicrophone
            if !isSystemAudioEnabled { recorder.setMuted(.system, true) }
            pausedAt = nil
            phase = .recording(since: .now)
        } catch {
            currentURL = nil
            currentBundle = nil
            currentJournal = nil
            phase = .idle
            problem = error.localizedDescription
        }
    }

    func stop() async {
        guard isRecording, let url = currentURL else { return }
        phase = .finishing
        let bundle = currentBundle
        let usesBundle = currentUsesBundle
        let timeline = recordingTimeline
        journalTask?.cancel()
        journalTask = nil
        currentJournal = nil
        currentURL = nil
        currentBundle = nil
        currentUsesBundle = false
        recordingTimeline = nil
        pausedAt = nil
        let hadMicrophone = recordingHasMicrophone
        recordingHasMicrophone = false
        isBarPresented = false
        do {
            let result = try await recorder.stop()
            guard let bundle, usesBundle else {
                bundle?.remove()
                finish(url)
                return
            }
            let session = EditSession(bundle: bundle, output: url, timeline: timeline ?? CameraTimeline(initial: cameraLayout), hasCamera: result.cameraRecorded, hasMicrophone: hadMicrophone)
            await process(session)
        } catch {
            problem = error.localizedDescription
            try? FileManager.default.removeItem(at: url)
            bundle?.remove()
            phase = .idle
        }
    }

    func process(_ session: EditSession) async {
        phase = .exporting
        var micAudio: URL?
        if session.hasMicrophone, let destination = micAudioDestination(session.output) {
            do {
                try await extractMicrophone(session.bundle.screenURL, destination)
                micAudio = destination
            } catch {
                micAudio = nil
            }
        }
        do {
            try await exporter.export(
                screen: session.bundle.screenURL, camera: session.hasCamera ? session.bundle.cameraURL : nil,
                timeline: session.timeline, to: session.output
            )
            session.bundle.remove()
            finish(session.output)
            if micAudio != nil { onMicAudio(session.output) }
        } catch {
            problem = error.localizedDescription
            if !session.hasCamera { session.bundle.remove() }
            phase = .idle
        }
    }

    private func scheduleJournal() {
        guard journalTask == nil else { return }
        journalTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, let self else { return }
            journalTask = nil
            guard var journal = currentJournal, let bundle = currentBundle else { return }
            journal.timeline = recordingTimeline
            currentJournal = journal
            bundle.writeJournal(journal)
        }
    }

    func scanForRecovery() async {
        guard phase == .idle,
              let folders = try? FileManager.default.contentsOfDirectory(at: workDirectory, includingPropertiesForKeys: nil)
        else { return }
        var found: [RecoverableRecording] = []
        for folder in folders where folder != currentBundle?.directory {
            let bundle = RecordingBundle(directory: folder)
            guard let journal = bundle.readJournal() else { continue }
            let probe = journal.usesBundleFiles ? bundle.screenURL : URL(filePath: journal.output)
            if await isPlayable(probe) {
                found.append(RecoverableRecording(bundle: bundle, journal: journal))
            } else {
                bundle.remove()
            }
        }
        recoverable = found.sorted { $0.journal.startedAt < $1.journal.startedAt }
    }

    func recover(_ item: RecoverableRecording) async {
        guard phase == .idle, recoverable.contains(item) else { return }
        recoverable.removeAll { $0 == item }
        guard item.journal.usesBundleFiles else {
            item.bundle.remove()
            finish(item.output)
            return
        }
        var hasCamera = item.journal.hasCamera
        if hasCamera { hasCamera = await isPlayable(item.bundle.cameraURL) }
        let session = EditSession(
            bundle: item.bundle, output: item.output,
            timeline: item.journal.timeline ?? CameraTimeline(initial: cameraLayout),
            hasCamera: hasCamera, hasMicrophone: item.journal.hasMicrophone
        )
        await process(session)
    }

    func discardRecoverable(_ item: RecoverableRecording) {
        item.bundle.remove()
        recoverable.removeAll { $0 == item }
    }

    func refreshRecents() {
        let existing = recents.filter { FileManager.default.fileExists(atPath: $0.path) }
        guard existing != recents else { return }
        recents = existing
        if let selected, !existing.contains(selected) { self.selected = existing.first }
        saveRecents()
    }

    func moveToTrash(_ url: URL) {
        try? FileManager.default.trashItem(at: url, resultingItemURL: nil)
        recents.removeAll { $0 == url }
        if selected == url { selected = recents.first }
        saveRecents()
        onRemove(url)
    }

    func toggleFromShortcut() async {
        switch phase {
        case .idle:
            if isBarPresented { dismiss() } else { await open() }
        case .recording:
            await stop()
        case .countdown:
            cancelCountdown()
        case .starting, .finishing, .exporting:
            break
        }
    }

    private func saveRecents() {
        defaults.set(recents.map(\.path), forKey: Self.recentsKey)
    }

    private func finish(_ url: URL) {
        recents.removeAll { $0 == url }
        recents.insert(url, at: 0)
        recents = Array(recents.prefix(Self.recentsLimit))
        selected = url
        saveRecents()
        lastRecording = url
        phase = .idle
        onFinish(url)
    }

    func reveal(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func openPrivacySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") else { return }
        NSWorkspace.shared.open(url)
    }

    nonisolated static func fileName(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return "Screen Recording \(formatter.string(from: date)).mp4"
    }
}
