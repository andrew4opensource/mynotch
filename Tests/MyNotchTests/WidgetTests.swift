import AVFoundation
import AppKit
import Testing
@testable import MyNotch

@MainActor
private final class Clock {
    var now = Date(timeIntervalSinceReferenceDate: 800_000_000)
}

@MainActor
private func freshDefaults() -> UserDefaults {
    let name = "mynotch.tests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defaults.removePersistentDomain(forName: name)
    return defaults
}

@MainActor
private final class ClipboardFixture {
    let clock = Clock()
    let settings = AppSettings(defaults: freshDefaults())
    let directory = URL.temporaryDirectory.appending(path: "mynotch-\(UUID().uuidString)", directoryHint: .isDirectory)
    let pasteboard = NSPasteboard.withUniqueName()
    var frontmost = "com.apple.TextEdit"
    lazy var store = makeStore()

    func makeStore() -> ClipboardStore {
        ClipboardStore(
            settings: settings, directory: directory, pasteboard: pasteboard,
            frontmostApp: { self.frontmost }, now: { self.clock.now }
        )
    }

    func copy(_ text: String, extraType: String? = nil) {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        if let extraType {
            pasteboard.setData(Data([1]), forType: .init(extraType))
        }
        store.poll()
    }

    func cleanUp() {
        try? FileManager.default.removeItem(at: directory)
        pasteboard.releaseGlobally()
    }
}

private func png() -> Data {
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 4, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    return bitmap.representation(using: .png, properties: [:])!
}

@MainActor
struct ClipboardTests {
    @Test func recordsTextAndLinksNewestFirstAndMovesRepeatsUp() {
        let fixture = ClipboardFixture()
        defer { fixture.cleanUp() }
        _ = fixture.store
        fixture.copy("hello")
        fixture.copy("https://example.com/a")
        fixture.copy("hello")
        #expect(fixture.store.items.map(\.text) == ["hello", "https://example.com/a"])
        #expect(fixture.store.items.map(\.kind) == [.text, .link])
        #expect(fixture.store.items.first?.sourceApp == "com.apple.TextEdit")
    }

    @Test(arguments: ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType", "com.agilebits.onepassword"])
    func skipsEntriesMarkedAsPrivate(type: String) {
        let fixture = ClipboardFixture()
        defer { fixture.cleanUp() }
        _ = fixture.store
        fixture.copy("hunter2", extraType: type)
        #expect(fixture.store.items.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: fixture.directory.path))
    }

    @Test func skipsExcludedAppsEvenWhenTheUserSwitchedAwayBeforeThePoll() {
        let fixture = ClipboardFixture()
        defer { fixture.cleanUp() }
        _ = fixture.store
        fixture.settings.excludedClipboardApps = ["com.example.vault"]
        fixture.frontmost = "com.example.vault"
        fixture.copy("secret")
        fixture.store.noteActivation("com.example.vault")
        fixture.frontmost = "com.apple.TextEdit"
        fixture.copy("secret again")
        #expect(fixture.store.items.isEmpty)
        fixture.copy("fine")
        #expect(fixture.store.items.map(\.text) == ["fine"])
    }

    @Test func skipsCopiesThatDeclareAnExcludedSource() {
        let fixture = ClipboardFixture()
        defer { fixture.cleanUp() }
        _ = fixture.store
        fixture.settings.excludedClipboardApps = ["com.example.vault"]
        fixture.pasteboard.clearContents()
        fixture.pasteboard.setString("secret", forType: .string)
        fixture.pasteboard.setString("com.example.vault", forType: .init("org.nspasteboard.source"))
        fixture.store.poll()
        #expect(fixture.store.items.isEmpty)
    }

    @Test func recordsNothingWhileOffAndNothingFromBeforeItWasTurnedOn() {
        let fixture = ClipboardFixture()
        defer { fixture.cleanUp() }
        _ = fixture.store
        fixture.settings.clipboardEnabled = false
        fixture.copy("while off")
        fixture.settings.clipboardEnabled = true
        fixture.store.applySettings()
        fixture.store.poll()
        #expect(fixture.store.items.isEmpty)
        fixture.store.stop()
    }

    @Test func keepsSevenDaysAndTwoHundredItems() {
        let fixture = ClipboardFixture()
        defer { fixture.cleanUp() }
        _ = fixture.store
        for index in 0..<205 { fixture.copy("item \(index)") }
        #expect(fixture.store.items.count == 200)
        #expect(fixture.store.items.last?.text == "item 5")
        fixture.clock.now += ClipboardPolicy.maxAge
        fixture.store.poll()
        #expect(fixture.store.items.isEmpty)
    }

    @Test func storesImagesPrivatelyReloadsThemAndClearDeletesEverything() throws {
        let fixture = ClipboardFixture()
        defer { fixture.cleanUp() }
        _ = fixture.store
        fixture.pasteboard.clearContents()
        fixture.pasteboard.setData(png(), forType: .png)
        fixture.store.poll()
        let item = try #require(fixture.store.items.first)
        let url = try #require(fixture.store.imageURL(item))
        #expect(item.kind == .image)
        let permissions = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
        #expect(permissions == 0o600)
        #expect(fixture.makeStore().items == fixture.store.items)

        fixture.store.clear()
        #expect(fixture.store.items.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: fixture.directory.path))
        #expect(fixture.makeStore().items.isEmpty)
    }

    @Test func copiedFilesAreNotRecorded() {
        let fixture = ClipboardFixture()
        defer { fixture.cleanUp() }
        _ = fixture.store
        fixture.pasteboard.clearContents()
        fixture.pasteboard.writeObjects([URL(filePath: "/Applications") as NSURL])
        fixture.store.poll()
        #expect(fixture.store.items.isEmpty)
    }

    @Test func copyingAnOldItemPutsItBackWithoutDuplicatingIt() throws {
        let fixture = ClipboardFixture()
        defer { fixture.cleanUp() }
        _ = fixture.store
        fixture.copy("first")
        fixture.copy("second")
        fixture.store.copy(try #require(fixture.store.items.last))
        fixture.store.poll()
        #expect(fixture.pasteboard.string(forType: .string) == "first")
        #expect(fixture.store.items.map(\.text) == ["first", "second"])
    }

    @Test func searchMatchesTextIgnoringCaseAndFindsImagesByName() {
        let text = ClipboardItem(kind: .text, text: "Meeting Notes", date: .now)
        let image = ClipboardItem(kind: .image, date: .now)
        #expect(text.matches("notes"))
        #expect(text.matches("  "))
        #expect(!text.matches("image"))
        #expect(image.matches("image"))
    }
}

@MainActor
struct TimerTests {
    private let plan = TimerPlan()
    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    @Test func countsFromTheEndDateSoSleepDoesNotStopIt() {
        var timer = PomodoroTimer()
        timer.start(at: start, plan)
        #expect(timer.remaining(at: start + 600, plan) == 900)
        #expect(timer.progress(at: start + 750, plan) == 0.5)
        timer.pause(at: start + 600)
        #expect(timer.remaining(at: start + 5000, plan) == 900)
        timer.start(at: start + 5000, plan)
        #expect(timer.finishIfDue(at: start + 5899, plan) == nil)
        #expect(timer.finishIfDue(at: start + 99_999, plan) == .focus)
        #expect(timer.phase == .shortBreak)
        #expect(!timer.isRunning)
    }

    @Test func everyFourthFocusEarnsALongBreak() {
        var timer = PomodoroTimer()
        var phases: [TimerPhase] = []
        for _ in 0..<9 {
            phases.append(timer.phase)
            timer.skip(plan)
        }
        #expect(phases == [.focus, .shortBreak, .focus, .shortBreak, .focus, .shortBreak, .focus, .longBreak, .focus])
    }

    @Test func resetRestartsTheCountdownAndASecondResetRestartsTheCycle() {
        var timer = PomodoroTimer()
        timer.skip(plan)
        timer.start(at: start, plan)
        timer.reset()
        #expect(timer.phase == .shortBreak)
        #expect(timer.remaining(at: start, plan) == 300)
        timer.reset()
        #expect(timer.label(plan) == "Focus 1 of 4")
    }

    @Test func newLengthsApplyToTheNextCountdownOnly() {
        var timer = PomodoroTimer()
        var longer = plan
        longer.focus = 3000
        #expect(timer.remaining(at: start, longer) == 3000)
        timer.start(at: start, plan)
        #expect(timer.remaining(at: start, longer) == 1500)
    }

    @Test func clockTextRoundsUp() {
        #expect(PomodoroTimer.clockText(1500) == "25:00")
        #expect(PomodoroTimer.clockText(59.2) == "1:00")
        #expect(PomodoroTimer.clockText(0) == "0:00")
    }

    @Test func storeAnnouncesTheLastMinuteAndTheEndThenSurvivesARestart() {
        let clock = Clock()
        let defaults = freshDefaults()
        let settings = AppSettings(defaults: freshDefaults())
        var sounds = 0
        let store = TimerStore(settings: settings, defaults: defaults, now: { clock.now }, playSound: { sounds += 1 })
        store.toggle()
        #expect(store.notice == nil)
        clock.now += 1450
        store.update()
        #expect(store.notice == .ending(clock.now + 50))

        let reopened = TimerStore(settings: settings, defaults: defaults, now: { clock.now }, playSound: {})
        #expect(reopened.timer == store.timer)

        clock.now += 3600
        store.update()
        #expect(store.notice == .finished(.focus))
        #expect(sounds == 1)
        clock.now += TimerStore.finishedDuration
        store.update()
        #expect(store.notice == nil)
        store.stop()
    }

    @Test func noticeAndSoundCanBeTurnedOff() {
        let clock = Clock()
        let settings = AppSettings(defaults: freshDefaults())
        settings.timerNotice = false
        settings.timerSound = false
        var sounds = 0
        let store = TimerStore(settings: settings, defaults: freshDefaults(), now: { clock.now }, playSound: { sounds += 1 })
        store.toggle()
        clock.now += 2000
        store.update()
        #expect(store.notice == nil)
        #expect(sounds == 0)
        #expect(store.timer.phase == .shortBreak)
    }

    @Test func endingTimerOutranksAWorkingAgentButNotAnApproval() {
        let timer = ClosedActivity.timer(isEnding: true)
        #expect(ClosedActivity.shown(among: [timer, .agentWorking, .music]) == .timeSensitive)
        #expect(ClosedActivity.shown(among: [timer, .agentApproval]) == .agentApproval)
    }
}

@MainActor
private final class FakeCamera: CameraSource {
    var access = CameraAccess.granted
    let captureSession = AVCaptureSession()
    var isRunning = false
    var startedWith: [String?] = []

    func requestAccess() async { access = .granted }
    func cameras() -> [CameraInfo] { [CameraInfo(id: "a", name: "A")] }

    func start(cameraID: String?, faceHandler: (@Sendable (FaceSample?) -> Void)?, failed: @escaping @MainActor () -> Void) {
        isRunning = true
        startedWith.append(cameraID)
    }

    func stop() { isRunning = false }
}

@MainActor
struct MirrorTests {
    @Test func cameraRunsOnlyAfterATapAndOnlyWhileVisible() {
        let camera = FakeCamera()
        let mirror = MirrorController(settings: AppSettings(defaults: freshDefaults()), source: camera)
        mirror.startCamera()
        #expect(!camera.isRunning)

        let first = UUID()
        let second = UUID()
        mirror.viewerAppeared(first)
        mirror.viewerAppeared(second)
        #expect(!camera.isRunning)
        mirror.startCamera()
        #expect(camera.isRunning)
        mirror.viewerDisappeared(first)
        #expect(camera.isRunning)
        mirror.viewerDisappeared(second)
        #expect(!camera.isRunning)
        mirror.viewerAppeared(first)
        #expect(!camera.isRunning)
    }

    @Test func deniedAccessNeverStartsAndChangingCameraRestarts() {
        let camera = FakeCamera()
        let settings = AppSettings(defaults: freshDefaults())
        let mirror = MirrorController(settings: settings, source: camera)
        mirror.viewerAppeared(UUID())
        camera.access = .denied
        mirror.startCamera()
        #expect(!mirror.isRunning)
        camera.access = .granted
        mirror.startCamera()
        settings.mirrorCameraID = "a"
        mirror.applySettings()
        #expect(camera.startedWith == [nil, "a"])
    }
}

@MainActor
struct NotesAndBookmarkTests {
    @Test func noteIsSavedAsItIsTyped() {
        let defaults = freshDefaults()
        NotesStore(defaults: defaults).text = "buy milk"
        #expect(NotesStore(defaults: defaults).text == "buy milk")
    }

    @Test(arguments: [
        ("example.com", "https://example.com"),
        ("  https://example.com/a?b=1 ", "https://example.com/a?b=1"),
        ("slack://open", "slack://open"),
        ("mailto:a@example.com", "mailto:a@example.com"),
        ("localhost:3000", "https://localhost:3000"),
    ])
    func acceptsLinks(input: String, expected: String) {
        #expect(Bookmark.link(from: input)?.absoluteString == expected)
    }

    @Test(arguments: ["", "hello", "two words.com", "file:///etc/hosts", "javascript://alert(1)", "https://"])
    func rejectsNonLinks(input: String) {
        #expect(Bookmark.link(from: input) == nil)
    }

    @Test func keepsOrderFollowsMovedFilesAndKeepsMissingOnes() throws {
        let folder = URL.temporaryDirectory.appending(path: "mynotch-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder.appending(path: "Projects"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let defaults = freshDefaults()
        let store = BookmarkStore(defaults: defaults)
        let link = try #require(Bookmark.link(from: "example.com"))
        store.add([folder.appending(path: "Projects"), link, link])
        #expect(store.items.map(\.title) == ["Projects", "example.com"])

        store.move(store.items[1].id, by: -1)
        #expect(BookmarkStore(defaults: defaults).items.map(\.title) == ["example.com", "Projects"])

        try FileManager.default.moveItem(at: folder.appending(path: "Projects"), to: folder.appending(path: "Work"))
        store.refresh()
        #expect(store.items[1].url.lastPathComponent == "Work")
        #expect(store.items[1].isAvailable)

        try FileManager.default.removeItem(at: folder.appending(path: "Work"))
        store.refresh()
        #expect(store.items.count == 2)
        #expect(!store.items[1].isAvailable)
    }
}
