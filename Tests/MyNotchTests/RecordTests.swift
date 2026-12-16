import Foundation
import Testing
@testable import MyNotch

func tempWork() -> URL {
    FileManager.default.temporaryDirectory.appending(path: "RecordWork-\(UUID().uuidString)")
}

private final class FakeRecorder: ScreenRecording, @unchecked Sendable {
    var startError: Error?
    var stopError: Error?
    private(set) var started: URL?
    private(set) var source: CaptureSource?
    private(set) var options: CaptureOptions?
    private(set) var events: [String] = []
    private(set) var stopCount = 0

    func start(to url: URL, options: CaptureOptions) async throws {
        if let startError { throw startError }
        started = url
        self.options = options
        source = options.source
    }

    func pause() { events.append("pause") }
    func resume() { events.append("resume") }
    func setMuted(_ track: AudioTrack, _ isMuted: Bool) { events.append("\(track)-\(isMuted ? "muted" : "unmuted")") }
    var switchError: Error?
    func switchMicrophone(to id: String?) throws {
        if let switchError { throw switchError }
        events.append("mic-switch:\(id ?? "default")")
    }

    var cameraRecorded = false

    func stop() async throws -> CaptureResult {
        stopCount += 1
        if let stopError { throw stopError }
        return CaptureResult(cameraRecorded: cameraRecorded)
    }
}

@MainActor
struct RecordStoreTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "RecordTests-\(UUID().uuidString)")

    private func makeStore(_ recorder: FakeRecorder, granted: Bool = true, requestGranted: Bool = false) -> RecordStore {
        let defaults = UserDefaults(suiteName: "RecordTests-\(UUID().uuidString)")!
        defaults.set(false, forKey: "recordCountdown")
        return RecordStore(defaults: defaults, directory: folder, recorder: recorder, hasPermission: { granted }, requestPermission: { requestGranted }, workDirectory: tempWork(), countdownTick: .milliseconds(1))
    }

    @Test func startsAndStopsRecording() async {
        let recorder = FakeRecorder()
        let store = makeStore(recorder)
        var finished: URL?
        store.onFinish = { finished = $0 }

        await store.toggle()
        #expect(store.isRecording)
        #expect(recorder.started?.deletingLastPathComponent().path == folder.path)

        await store.toggle()
        #expect(store.phase == .idle)
        #expect(finished == recorder.started)
        #expect(store.lastRecording == recorder.started)
    }

    @Test func withoutPermissionItDoesNotStart() async {
        let recorder = FakeRecorder()
        let store = makeStore(recorder, granted: false)

        await store.start()

        #expect(store.phase == .idle)
        #expect(recorder.started == nil)
        #expect(store.hasAccess == false)
        #expect(store.problem != nil)
    }

    @Test func startFailureReturnsToIdleWithProblem() async {
        let recorder = FakeRecorder()
        recorder.startError = ScreenCaptureError.noDisplay
        let store = makeStore(recorder)

        await store.start()

        #expect(store.phase == .idle)
        #expect(store.problem == ScreenCaptureError.noDisplay.errorDescription)
    }

    @Test func stopFailureDoesNotAddToTray() async {
        let recorder = FakeRecorder()
        recorder.stopError = ScreenCaptureError.writerFailed("disk")
        let store = makeStore(recorder)
        var finished = false
        store.onFinish = { _ in finished = true }

        await store.start()
        await store.stop()

        #expect(store.phase == .idle)
        #expect(!finished)
        #expect(store.problem != nil)
    }

    @Test func fileNameIsStableAndSortable() {
        let date = Date(timeIntervalSince1970: 0)
        #expect(RecordStore.fileName(for: date).hasPrefix("Screen Recording 19"))
        #expect(RecordStore.fileName(for: date).hasSuffix(".mp4"))
    }
}

@MainActor
struct RecordSourceTests {
    private func makeStore() -> (RecordStore, FakeRecorder) {
        let recorder = FakeRecorder()
        let defaults = UserDefaults(suiteName: "RecordSourceTests-\(UUID().uuidString)")!
        defaults.set(false, forKey: "recordCountdown")
        return (RecordStore(defaults: defaults, directory: FileManager.default.temporaryDirectory, recorder: recorder, hasPermission: { true }, requestPermission: { true }, workDirectory: tempWork(), countdownTick: .milliseconds(1)), recorder)
    }

    @Test func displayIsDefaultAndFollowsBarScreen() {
        let (store, _) = makeStore()
        store.displayID = 7
        #expect(store.source == .display(7))
        #expect(store.canStart)
    }

    @Test func windowAndRegionNeedASelectionFirst() async {
        let (store, recorder) = makeStore()
        store.kind = .window
        #expect(store.source == nil)
        await store.start()
        #expect(recorder.started == nil)
        #expect(store.problem != nil)

        store.select(CaptureWindow(id: 42, frame: .zero, title: "t", appName: "a"))
        #expect(store.source == .window(42))

        store.kind = .region
        #expect(store.source == nil)
        store.select(region: SelectedRegion(displayID: 3, rect: CGRect(x: 10, y: 20, width: 300, height: 200)))
        #expect(store.source == .region(displayID: 3, rect: CGRect(x: 10, y: 20, width: 300, height: 200)))
    }

    @Test func regionIsRemembered() {
        let suite = "RecordRegionTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let first = RecordStore(defaults: defaults, recorder: FakeRecorder(), hasPermission: { true }, requestPermission: { true }, workDirectory: tempWork())
        first.select(region: SelectedRegion(displayID: 1, rect: CGRect(x: 1, y: 2, width: 100, height: 80)))
        let second = RecordStore(defaults: defaults, recorder: FakeRecorder(), hasPermission: { true }, requestPermission: { true }, workDirectory: tempWork())
        #expect(second.region?.rect == CGRect(x: 1, y: 2, width: 100, height: 80))
    }

    @Test func recordingPassesTheChosenSource() async {
        let (store, recorder) = makeStore()
        store.kind = .window
        store.select(CaptureWindow(id: 9, frame: .zero, title: "", appName: ""))
        await store.start()
        #expect(recorder.source == .window(9))
    }

    @Test func barClosesAfterStop() async {
        let (store, _) = makeStore()
        store.present()
        #expect(store.isBarPresented)
        await store.start()
        store.dismiss()
        #expect(store.isBarPresented)
        await store.stop()
        #expect(!store.isBarPresented)
    }
}

struct RegionGeometryTests {
    let bounds = CGRect(x: 0, y: 0, width: 1000, height: 800)

    @Test func normalizesAnyDragDirection() {
        #expect(RegionGeometry.normalized(from: CGPoint(x: 50, y: 60), to: CGPoint(x: 10, y: 20)) == CGRect(x: 10, y: 20, width: 40, height: 40))
    }

    @Test func flippingIsItsOwnInverse() {
        let rect = CGRect(x: 10, y: 20, width: 100, height: 50)
        let flipped = RegionGeometry.flipped(rect, height: 800)
        #expect(flipped == CGRect(x: 10, y: 730, width: 100, height: 50))
        #expect(RegionGeometry.flipped(flipped, height: 800) == rect)
    }

    @Test func globalFrameBecomesDisplayLocal() {
        let local = RegionGeometry.local(forGlobal: CGRect(x: 1500, y: 100, width: 400, height: 300), displayOrigin: CGPoint(x: 1440, y: 0))
        #expect(local == CGRect(x: 60, y: 100, width: 400, height: 300))
    }

    @Test func resizeKeepsMinimumSizeAndBounds() {
        let rect = CGRect(x: 100, y: 100, width: 200, height: 200)
        let shrunk = RegionGeometry.resized(rect, handle: .topRight, to: CGPoint(x: 90, y: 90), within: bounds)
        #expect(shrunk.width == RegionGeometry.minimumSize)
        #expect(shrunk.height == RegionGeometry.minimumSize)
        #expect(shrunk.minX == 100 && shrunk.minY == 100)
        let grown = RegionGeometry.resized(rect, handle: .bottomLeft, to: CGPoint(x: -50, y: -50), within: bounds)
        #expect(grown.minX == 0 && grown.minY == 0 && grown.maxX == 300 && grown.maxY == 300)
    }

    @Test func moveStaysInsideBounds() {
        let rect = CGRect(x: 100, y: 100, width: 200, height: 200)
        let moved = RegionGeometry.moved(rect, by: CGSize(width: 5000, height: -5000), within: bounds)
        #expect(moved == CGRect(x: 800, y: 0, width: 200, height: 200))
    }

    @Test func handleHitTestFindsCorners() {
        let rect = CGRect(x: 100, y: 100, width: 200, height: 200)
        #expect(RegionGeometry.handle(at: CGPoint(x: 102, y: 299), in: rect) == .topLeft)
        #expect(RegionGeometry.handle(at: CGPoint(x: 200, y: 200), in: rect) == nil)
    }
}

@MainActor
struct RecordAudioTests {
    private func makeStore(countdown: Bool = false, microphone: Bool = false, microphoneGranted: Bool = true) -> (RecordStore, FakeRecorder) {
        let recorder = FakeRecorder()
        let defaults = UserDefaults(suiteName: "RecordAudioTests-\(UUID().uuidString)")!
        defaults.set(countdown, forKey: "recordCountdown")
        defaults.set(microphone, forKey: "recordMicrophone")
        let store = RecordStore(
            defaults: defaults, directory: FileManager.default.temporaryDirectory, recorder: recorder,
            hasPermission: { true }, requestPermission: { true },
            microphoneAccess: { microphoneGranted }, workDirectory: tempWork(), countdownTick: .milliseconds(1)
        )
        return (store, recorder)
    }

    @Test func defaultsAreSystemAudioOnMicrophoneOff() {
        let (store, _) = makeStore()
        #expect(store.isSystemAudioEnabled)
        #expect(!store.isMicrophoneEnabled)
        #expect(store.isCountdownEnabled == false)
    }

    @Test func microphoneIsOnlyCapturedWhenEnabled() async {
        let (off, offRecorder) = makeStore()
        await off.start()
        #expect(offRecorder.options?.microphone == false)

        let (on, onRecorder) = makeStore(microphone: true)
        on.microphoneID = "mic-1"
        await on.start()
        #expect(onRecorder.options?.microphone == true)
        #expect(onRecorder.options?.microphoneID == "mic-1")
    }

    @Test func deniedMicrophoneBlocksStartAndTurnsItOff() async {
        let (store, recorder) = makeStore(microphone: true, microphoneGranted: false)
        await store.start()
        #expect(store.phase == .idle)
        #expect(recorder.started == nil)
        #expect(!store.isMicrophoneEnabled)
        #expect(store.problem != nil)
    }

    @Test func togglesMuteLiveAndOnlyWhenCapturing() async {
        let (store, recorder) = makeStore(microphone: true)
        await store.start()
        store.toggleMicrophone()
        store.toggleSystemAudio()
        #expect(recorder.events == ["microphone-muted", "system-muted"])

        let (plain, plainRecorder) = makeStore()
        await plain.start()
        #expect(!plain.canToggleMicrophone)
        plain.toggleSystemAudio()
        #expect(plainRecorder.events == ["system-muted"])
    }

    @Test func mutedSystemAudioStaysMutedFromTheStart() async {
        let (store, recorder) = makeStore()
        store.isSystemAudioEnabled = false
        await store.start()
        #expect(recorder.events == ["system-muted"])
    }

    @Test func pauseAndResumeShiftTheClock() async {
        let (store, recorder) = makeStore()
        await store.start()
        guard case let .recording(since) = store.phase else { Issue.record("not recording"); return }
        store.togglePause()
        #expect(store.isPaused)
        try? await Task.sleep(for: .milliseconds(30))
        store.togglePause()
        #expect(!store.isPaused)
        guard case let .recording(shifted) = store.phase else { Issue.record("not recording"); return }
        #expect(shifted > since)
        #expect(recorder.events == ["pause", "resume"])
    }

    @Test func countdownRunsThenStarts() async {
        let (store, recorder) = makeStore(countdown: true)
        await store.start()
        #expect(store.isRecording)
        #expect(recorder.started != nil)
    }

    @Test func cancellingTheCountdownNeverStarts() async {
        let (store, recorder) = makeStore(countdown: true)
        let task = Task { await store.start() }
        while case .idle = store.phase { await Task.yield() }
        store.cancelCountdown()
        await task.value
        #expect(store.phase == .idle)
        #expect(recorder.started == nil)
    }
}

private final class FakeExporter: RecordingExporting, @unchecked Sendable {
    var error: Error?
    private(set) var calls: [(camera: URL?, timeline: CameraTimeline, output: URL)] = []

    func export(screen: URL, camera: URL?, timeline: CameraTimeline, to output: URL) async throws {
        calls.append((camera, timeline, output))
        if let error { throw error }
    }
}

@MainActor
struct RecordCameraFlowTests {
    private func makeStore(camera: Bool = true, microphone: Bool = false, cameraGranted: Bool = true, exporter: FakeExporter = FakeExporter()) -> (RecordStore, FakeRecorder, FakeExporter) {
        let recorder = FakeRecorder()
        recorder.cameraRecorded = camera
        let defaults = UserDefaults(suiteName: "RecordCameraTests-\(UUID().uuidString)")!
        defaults.set(false, forKey: "recordCountdown")
        defaults.set(camera, forKey: "recordCamera")
        defaults.set(microphone, forKey: "recordMicrophone")
        let root = FileManager.default.temporaryDirectory.appending(path: "RecordCameraFlow-\(UUID().uuidString)")
        let store = RecordStore(
            defaults: defaults, directory: root.appending(path: "out"), recorder: recorder,
            hasPermission: { true }, requestPermission: { true },
            microphoneAccess: { true }, cameraAccess: { cameraGranted },
            exporter: exporter, workDirectory: root.appending(path: "work"), countdownTick: .milliseconds(1)
        )
        return (store, recorder, exporter)
    }

    @Test func cameraRecordingIsBurnedInOnStop() async {
        let (store, recorder, exporter) = makeStore()
        var exported: URL?
        store.onFinish = { exported = $0 }
        await store.start()
        #expect(recorder.options?.cameraURL != nil)
        #expect(recorder.started?.lastPathComponent == "screen.mp4")

        await store.stop()
        #expect(store.phase == .idle)
        #expect(exporter.calls.count == 1)
        #expect(exporter.calls.first?.camera != nil)
        #expect(exported?.pathExtension == "mp4")
    }

    @Test func layoutChangesDuringRecordingBecomeKeyframes() async {
        let (store, _, exporter) = makeStore()
        await store.start()
        try? await Task.sleep(for: .milliseconds(120))
        var moved = store.cameraLayout
        moved.centerX = 0.77
        store.updateCameraLayout(moved)
        await store.stop()
        let timeline = exporter.calls.first?.timeline
        #expect(timeline?.keyframes.count == 2)
        #expect(timeline?.keyframes.last?.layout.centerX == 0.77)
    }

    @Test func layoutIsClampedAndRemembered() {
        let (store, _, _) = makeStore(camera: false)
        var layout = store.cameraLayout
        layout.width = 5
        store.updateCameraLayout(layout)
        #expect(store.cameraLayout.width == 0.5)
    }

    @Test func failedExportKeepsTheFilesForRecovery() async {
        let exporter = FakeExporter()
        exporter.error = RecordingExportError.failed("disk")
        let (store, _, _) = makeStore(exporter: exporter)
        await store.start()
        await store.stop()
        #expect(store.phase == .idle)
        #expect(store.problem != nil)
        #expect(store.lastRecording == nil)
    }

    @Test func microphoneWithoutCameraStillMixesOnExport() async {
        let (store, recorder, exporter) = makeStore(camera: false, microphone: true)
        recorder.cameraRecorded = false
        await store.start()
        await store.stop()
        #expect(exporter.calls.count == 1)
        #expect(exporter.calls.first?.camera == nil)
        #expect(store.phase == .idle)
    }

    @Test func deniedCameraKeepsItOff() async {
        let (store, _, _) = makeStore(camera: false, cameraGranted: false)
        await store.toggleCamera()
        #expect(!store.isCameraEnabled)
        #expect(store.problem != nil)
    }

    @Test func plainRecordingNeverTouchesTheExporter() async {
        let (store, recorder, exporter) = makeStore(camera: false)
        await store.start()
        #expect(recorder.options?.cameraURL == nil)
        await store.stop()
        #expect(exporter.calls.isEmpty)
        #expect(store.lastRecording != nil)
    }
}

@MainActor
struct RecordRecentsTests {
    private func makeStore(defaults: UserDefaults = UserDefaults(suiteName: "RecordRecents-\(UUID().uuidString)")!) -> RecordStore {
        defaults.set(false, forKey: "recordCountdown")
        return RecordStore(
            defaults: defaults, directory: FileManager.default.temporaryDirectory.appending(path: "RecordRecents-\(UUID().uuidString)"),
            recorder: FakeRecorder(), hasPermission: { true }, requestPermission: { true }, workDirectory: tempWork(), countdownTick: .milliseconds(1)
        )
    }

    @Test func finishedRecordingBecomesSelectedAndFirst() async {
        let store = makeStore()
        await store.start()
        await store.stop()
        #expect(store.recents.count == 1)
        #expect(store.selected == store.recents.first)
        #expect(store.selected == store.lastRecording)
    }

    @Test func recentsPersistOnlyWhileFilesExist() throws {
        let suite = "RecordRecentsPersist-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let folder = FileManager.default.temporaryDirectory.appending(path: suite)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let kept = folder.appending(path: "kept.mp4")
        let gone = folder.appending(path: "gone.mp4")
        try Data("x".utf8).write(to: kept)
        defaults.set([kept.path, gone.path], forKey: "recordRecents")

        let store = makeStore(defaults: defaults)
        #expect(store.recents == [kept])
        #expect(store.selected == kept)
    }

    @Test func trashingRemovesFromRecentsAndMovesSelection() async throws {
        let store = makeStore()
        await store.start()
        await store.stop()
        let first = try #require(store.recents.first)
        await store.start()
        await store.stop()
        #expect(store.recents.count >= 1)
        store.moveToTrash(first)
        #expect(!store.recents.contains(first))
        #expect(store.selected != first)
    }

    @Test func shortcutOpensThenClosesTheBarAndStopsARecording() async {
        let store = makeStore()
        await store.toggleFromShortcut()
        #expect(store.isBarPresented)
        await store.toggleFromShortcut()
        #expect(!store.isBarPresented)
        await store.toggleFromShortcut()
        await store.start()
        #expect(store.isRecording)
        await store.toggleFromShortcut()
        #expect(store.phase == .idle)
    }
}

@MainActor
struct RecordTranscriptHandoffTests {
    @Test func microphoneAudioIsExtractedBeforeExportAndHandedOff() async {
        let recorder = FakeRecorder()
        let exporter = FakeExporter()
        let defaults = UserDefaults(suiteName: "RecordHandoff-\(UUID().uuidString)")!
        defaults.set(false, forKey: "recordCountdown")
        defaults.set(true, forKey: "recordMicrophone")
        let root = FileManager.default.temporaryDirectory.appending(path: "RecordHandoff-\(UUID().uuidString)")
        var extracted: (URL, URL)?
        let store = RecordStore(
            defaults: defaults, directory: root.appending(path: "out"), recorder: recorder,
            hasPermission: { true }, requestPermission: { true }, microphoneAccess: { true },
            exporter: exporter, extractMicrophone: { extracted = ($0, $1) },
            workDirectory: root.appending(path: "work"), countdownTick: .milliseconds(1)
        )
        let audio = root.appending(path: "mic.m4a")
        store.micAudioDestination = { _ in audio }
        var handedOff: URL?
        store.onMicAudio = { handedOff = $0 }

        await store.start()
        await store.stop()

        #expect(extracted?.0.lastPathComponent == "screen.mp4")
        #expect(extracted?.1 == audio)
        #expect(handedOff == store.lastRecording)
    }

    @Test func extractionFailureStillSavesTheRecordingWithoutATranscript() async {
        struct Failure: Error {}
        let defaults = UserDefaults(suiteName: "RecordHandoffFail-\(UUID().uuidString)")!
        defaults.set(false, forKey: "recordCountdown")
        defaults.set(true, forKey: "recordMicrophone")
        let root = FileManager.default.temporaryDirectory.appending(path: "RecordHandoffFail-\(UUID().uuidString)")
        let store = RecordStore(
            defaults: defaults, directory: root.appending(path: "out"), recorder: FakeRecorder(),
            hasPermission: { true }, requestPermission: { true }, microphoneAccess: { true },
            exporter: FakeExporter(), extractMicrophone: { _, _ in throw Failure() },
            workDirectory: root.appending(path: "work"), countdownTick: .milliseconds(1)
        )
        store.micAudioDestination = { _ in root.appending(path: "mic.m4a") }
        var handedOff = false
        store.onMicAudio = { _ in handedOff = true }

        await store.start()
        await store.stop()

        #expect(store.lastRecording != nil)
        #expect(!handedOff)
    }

    @Test func trashingTellsTheTranscriptStore() async {
        let defaults = UserDefaults(suiteName: "RecordTrash-\(UUID().uuidString)")!
        let store = RecordStore(defaults: defaults, recorder: FakeRecorder(), hasPermission: { true }, requestPermission: { true }, workDirectory: tempWork())
        var removed: URL?
        store.onRemove = { removed = $0 }
        let url = URL(filePath: "/tmp/does-not-exist.mp4")
        store.moveToTrash(url)
        #expect(removed == url)
    }
}

@MainActor
struct RecordRecoveryTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "RecordRecovery-\(UUID().uuidString)")

    private func makeStore(
        recorder: FakeRecorder = FakeRecorder(), camera: Bool = false, microphone: Bool = false,
        exporter: FakeExporter = FakeExporter(), playable: Bool = true
    ) -> RecordStore {
        let defaults = UserDefaults(suiteName: "RecordRecovery-\(UUID().uuidString)")!
        defaults.set(false, forKey: "recordCountdown")
        defaults.set(camera, forKey: "recordCamera")
        defaults.set(microphone, forKey: "recordMicrophone")
        return RecordStore(
            defaults: defaults, directory: root.appending(path: "out"), recorder: recorder,
            hasPermission: { true }, requestPermission: { true }, microphoneAccess: { true }, cameraAccess: { true },
            exporter: exporter, extractMicrophone: { _, _ in }, isPlayable: { _ in playable },
            workDirectory: root.appending(path: "work"), countdownTick: .milliseconds(1)
        )
    }

    private var workFolders: [URL] {
        (try? FileManager.default.contentsOfDirectory(at: root.appending(path: "work"), includingPropertiesForKeys: nil)) ?? []
    }

    @Test func interruptedPlainRecordingIsOfferedAndRecovered() async throws {
        let recorder = FakeRecorder()
        let crashed = makeStore(recorder: recorder)
        await crashed.start()
        let output = try #require(recorder.started)
        #expect(workFolders.count == 1)

        let relaunched = makeStore()
        await relaunched.scanForRecovery()
        #expect(relaunched.recoverable.count == 1)
        #expect(relaunched.recoverable.first?.output == output)

        var finished: URL?
        relaunched.onFinish = { finished = $0 }
        await relaunched.recover(relaunched.recoverable[0])
        #expect(finished == output)
        #expect(relaunched.recoverable.isEmpty)
        #expect(workFolders.isEmpty)
    }

    @Test func interruptedMicrophoneRecordingIsExportedOnRecovery() async throws {
        let crashed = makeStore(microphone: true)
        await crashed.start()

        let exporter = FakeExporter()
        let relaunched = makeStore(exporter: exporter)
        await relaunched.scanForRecovery()
        await relaunched.recover(relaunched.recoverable[0])
        #expect(exporter.calls.count == 1)
        #expect(exporter.calls.first?.camera == nil)
        #expect(relaunched.lastRecording != nil)
        #expect(workFolders.isEmpty)
    }

    @Test func interruptedCameraRecordingIsBurnedInOnRecovery() async throws {
        let crashed = makeStore(camera: true)
        await crashed.start()

        let exporter = FakeExporter()
        let relaunched = makeStore(exporter: exporter)
        await relaunched.scanForRecovery()
        await relaunched.recover(relaunched.recoverable[0])
        #expect(relaunched.phase == .idle)
        #expect(exporter.calls.count == 1)
        #expect(exporter.calls.first?.camera != nil)
    }

    @Test func unplayableLeftoversAreDiscardedSilently() async {
        let crashed = makeStore(microphone: true)
        await crashed.start()
        #expect(workFolders.count == 1)

        let relaunched = makeStore(playable: false)
        await relaunched.scanForRecovery()
        #expect(relaunched.recoverable.isEmpty)
        #expect(workFolders.isEmpty)
    }

    @Test func discardingARecoverableRemovesItsFolder() async {
        let crashed = makeStore()
        await crashed.start()
        let relaunched = makeStore()
        await relaunched.scanForRecovery()
        relaunched.discardRecoverable(relaunched.recoverable[0])
        #expect(relaunched.recoverable.isEmpty)
        #expect(workFolders.isEmpty)
    }

    @Test func aRunningRecordingIsNeverOfferedForRecovery() async {
        let store = makeStore()
        await store.start()
        await store.scanForRecovery()
        #expect(store.recoverable.isEmpty)
        #expect(workFolders.count == 1)
    }

    @Test func finishedRecordingsLeaveNothingBehind() async {
        let store = makeStore()
        await store.start()
        await store.stop()
        #expect(workFolders.isEmpty)
    }

    @Test func cameraKeyframesReachTheJournal() async throws {
        let crashed = makeStore(camera: true)
        await crashed.start()
        try? await Task.sleep(for: .milliseconds(120))
        var moved = crashed.cameraLayout
        moved.centerX = 0.66
        crashed.updateCameraLayout(moved)
        try? await Task.sleep(for: .milliseconds(1400))

        let journal = try #require(RecordingBundle(directory: workFolders[0]).readJournal())
        #expect(journal.timeline?.keyframes.count == 2)
        #expect(journal.timeline?.keyframes.last?.layout.centerX == 0.66)
    }
}

@MainActor
struct RecordMicrophoneSwapTests {
    private func makeStore(microphone: Bool) -> (RecordStore, FakeRecorder) {
        let recorder = FakeRecorder()
        let defaults = UserDefaults(suiteName: "RecordSwap-\(UUID().uuidString)")!
        defaults.set(false, forKey: "recordCountdown")
        defaults.set(microphone, forKey: "recordMicrophone")
        let store = RecordStore(
            defaults: defaults, directory: FileManager.default.temporaryDirectory, recorder: recorder,
            hasPermission: { true }, requestPermission: { true }, microphoneAccess: { true },
            exporter: FakeExporter(), workDirectory: tempWork(), countdownTick: .milliseconds(1)
        )
        return (store, recorder)
    }

    @Test func changingTheMicrophoneWhileRecordingSwapsTheDevice() async {
        let (store, recorder) = makeStore(microphone: true)
        await store.start()
        store.microphoneID = "usb-mic"
        #expect(recorder.events == ["mic-switch:usb-mic"])
        store.microphoneID = nil
        #expect(recorder.events.last == "mic-switch:default")
    }

    @Test func changingItBeforeRecordingOrWithoutAMicrophoneDoesNothing() async {
        let (idle, idleRecorder) = makeStore(microphone: true)
        idle.microphoneID = "usb-mic"
        #expect(idleRecorder.events.isEmpty)

        let (noMic, noMicRecorder) = makeStore(microphone: false)
        await noMic.start()
        noMic.microphoneID = "usb-mic"
        #expect(noMicRecorder.events.isEmpty)
    }

    @Test func aFailedSwapIsReported() async {
        let (store, recorder) = makeStore(microphone: true)
        recorder.switchError = ScreenCaptureError.noMicrophone
        await store.start()
        store.microphoneID = "gone"
        #expect(store.problem == ScreenCaptureError.noMicrophone.errorDescription)
    }
}

@MainActor
struct RecordOpenAccessTests {
    private func makeStore(screen: Bool, microphone: Bool = false, camera: Bool = false, micGranted: Bool = true, camGranted: Bool = true, ensureCalls: Counter = Counter()) -> RecordStore {
        let defaults = UserDefaults(suiteName: "RecordOpen-\(UUID().uuidString)")!
        defaults.set(microphone, forKey: "recordMicrophone")
        defaults.set(camera, forKey: "recordCamera")
        return RecordStore(
            defaults: defaults, directory: FileManager.default.temporaryDirectory, recorder: FakeRecorder(),
            hasPermission: { false }, requestPermission: { false },
            ensureAccess: { ensureCalls.count += 1; return screen },
            microphoneAccess: { micGranted }, cameraAccess: { camGranted },
            workDirectory: tempWork(), countdownTick: .milliseconds(1)
        )
    }

    final class Counter: @unchecked Sendable { var count = 0 }

    @Test func screenAccessIsEnsuredBeforeTheBarOpens() async {
        let calls = Counter()
        let store = makeStore(screen: true, ensureCalls: calls)
        await store.open()
        #expect(calls.count == 1)
        #expect(store.isBarPresented)
        #expect(store.hasAccess)
    }

    @Test func withoutScreenAccessNothingOpensAndTheTabIsToldToShowIt() async {
        let store = makeStore(screen: false)
        var attention = 0
        store.onNeedsAttention = { attention += 1 }
        await store.open()
        #expect(!store.isBarPresented)
        #expect(!store.hasAccess)
        #expect(store.problem?.contains("Screen Recording") == true)
        #expect(attention == 1)
    }

    @Test func microphoneAndCameraArePromptedUpFrontAndTurnedOffWhenDenied() async {
        let store = makeStore(screen: true, microphone: true, camera: true, micGranted: false, camGranted: false)
        await store.open()
        #expect(store.isBarPresented)
        #expect(!store.isMicrophoneEnabled)
        #expect(!store.isCameraEnabled)
        #expect(store.problem != nil)
    }

    @Test func grantedDevicesStayOn() async {
        let store = makeStore(screen: true, microphone: true, camera: true)
        await store.open()
        #expect(store.isMicrophoneEnabled && store.isCameraEnabled)
        #expect(store.problem == nil)
    }

    @Test func opensOnlyWhenIdle() async {
        let store = makeStore(screen: true)
        await store.open()
        await store.start()
        let calls = Counter()
        let busy = makeStore(screen: true, ensureCalls: calls)
        await busy.start()
        await busy.open()
        #expect(calls.count <= 1)
    }
}
