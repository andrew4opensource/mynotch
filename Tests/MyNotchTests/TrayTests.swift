import AppKit
import Testing
@testable import MyNotch

@MainActor
final class TrayStoreTests {
    private let suite = "TrayTests-\(UUID().uuidString)"
    private let defaults: UserDefaults
    private let folder: URL

    init() throws {
        defaults = UserDefaults(suiteName: suite)!
        folder = FileManager.default.temporaryDirectory.appending(path: suite)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    deinit {
        UserDefaults.standard.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: folder)
    }

    private func makeFile(_ name: String) throws -> URL {
        let url = folder.appending(path: name)
        try Data(name.utf8).write(to: url)
        return url
    }

    @Test func keepsFilesFoldersAndLinksAcrossRestarts() throws {
        let file = try makeFile("a.txt")
        let link = URL(string: "https://example.com/page")!
        let store = TrayStore(defaults: defaults)
        store.add([file, folder])
        store.add([link], title: "Example")

        let restored = TrayStore(defaults: defaults)
        #expect(restored.items.map(\.name) == ["Example", "a.txt", folder.lastPathComponent])
    }

    @Test func followsMovedAndRenamedFiles() throws {
        let file = try makeFile("a.txt")
        let store = TrayStore(defaults: defaults)
        store.add([file])
        let nested = folder.appending(path: "nested")
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: file, to: nested.appending(path: "b.txt"))

        let restored = TrayStore(defaults: defaults)
        #expect(restored.items.map(\.name) == ["b.txt"])
        #expect(restored.items.first?.url.deletingLastPathComponent().lastPathComponent == "nested")
    }

    @Test func dropsDeletedFiles() throws {
        let file = try makeFile("a.txt")
        let store = TrayStore(defaults: defaults)
        store.add([file, try makeFile("b.txt")])
        try FileManager.default.removeItem(at: file)
        store.refresh()
        #expect(store.items.map(\.name) == ["b.txt"])
        #expect(TrayStore(defaults: defaults).items.count == 1)
    }

    @Test func doesNotDuplicateAndMovesRepeatsToTheFront() throws {
        let a = try makeFile("a.txt")
        let b = try makeFile("b.txt")
        let store = TrayStore(defaults: defaults)
        store.add([a])
        store.add([b])
        store.add([a, a])
        #expect(store.items.map(\.name) == ["a.txt", "b.txt"])
    }

    @Test func removesAndClearsWithoutTouchingFiles() throws {
        let file = try makeFile("a.txt")
        let store = TrayStore(defaults: defaults)
        store.add([file, try makeFile("b.txt")])
        store.remove(store.items[0].id)
        #expect(store.items.map(\.name) == ["b.txt"])
        store.clear()
        #expect(TrayStore(defaults: defaults).items.isEmpty)
        #expect(FileManager.default.fileExists(atPath: file.path))
    }

    @Test func tellsTrashAndDisconnectedDrivesApart() {
        #expect(TrayStore.isInTrash(URL(filePath: "/Users/someone/.Trash/a.txt")))
        #expect(TrayStore.isInTrash(URL(filePath: "/Volumes/Drive/.Trashes/501/a.txt")))
        #expect(!TrayStore.isInTrash(URL(filePath: "/Users/someone/Trash/a.txt")))
        #expect(TrayStore.isOnUnmountedVolume(URL(filePath: "/Volumes/\(UUID().uuidString)/a.txt")))
        #expect(!TrayStore.isOnUnmountedVolume(URL(filePath: "/tmp/\(UUID().uuidString)")))
    }
}

@MainActor
struct TrayDropTests {
    private func pasteboard() -> NSPasteboard {
        let pasteboard = NSPasteboard.withUniqueName()
        pasteboard.clearContents()
        return pasteboard
    }

    @Test func readsFileAndWebURLs() {
        let board = pasteboard()
        board.writeObjects([URL(filePath: "/tmp") as NSURL, URL(string: "https://example.com")! as NSURL])
        #expect(TrayDrop(pasteboard: board)?.urls.count == 2)
    }

    @Test func readsATextLinkButNotOtherText() {
        let link = pasteboard()
        link.setString(" https://example.com/a \n", forType: .string)
        #expect(TrayDrop(pasteboard: link)?.urls == [URL(string: "https://example.com/a")!])

        let text = pasteboard()
        text.setString("see https://example.com", forType: .string)
        #expect(TrayDrop(pasteboard: text) == nil)
    }

    @Test func splitsAirDropColumnFromTray() {
        #expect(TrayDropZone.at(CGPoint(x: 60, y: 80)) == .airDrop)
        #expect(TrayDropZone.at(CGPoint(x: 400, y: 80)) == .tray)
        #expect(TrayDropZone.at(CGPoint(x: 60, y: NotchGeometry.contentHeight + 10)) == .tray)
    }
}

struct TrayInteractionTests {
    private let dragOnNotch = NotchInteraction.Event.pointer(inClosedZone: true, inOpenZone: true, isDraggingContent: true)
    private let dragAway = NotchInteraction.Event.pointer(inClosedZone: false, inOpenZone: false, isDraggingContent: true)
    private let away = NotchInteraction.Event.pointer(inClosedZone: false, inOpenZone: false, isDraggingContent: false)

    @Test func staysOpenUntilTheDragIsReleased() {
        var notch = NotchInteraction()
        _ = notch.handle(dragOnNotch)
        #expect(notch.handle(dragAway) == [])
        #expect(notch.handle(away) == [.scheduleClose(after: NotchInteraction.closeDelay)])
        #expect(notch.handle(dragAway) == [.cancelClose])
    }

    @Test func pinnedPanelIgnoresLeavingAndOutsideClicks() {
        var notch = NotchInteraction()
        _ = notch.handle(dragOnNotch)
        _ = notch.handle(away)
        notch.pins = [.airDrop, .dragOut]
        #expect(notch.handle(.closeTimerFired) == [])
        #expect(notch.handle(away) == [])
        #expect(notch.handle(.click(inClosedZone: false, inOpenZone: false)) == [])
        notch.pins.remove(.dragOut)
        #expect(notch.handle(away) == [])
        notch.pins.remove(.airDrop)
        #expect(notch.handle(away) == [.scheduleClose(after: NotchInteraction.closeDelay)])
    }

    @Test func closeButtonOverridesPins() {
        var notch = NotchInteraction()
        _ = notch.handle(dragOnNotch)
        notch.pins = [.airDrop]
        #expect(notch.handle(.closeButton) == [.didClose])
        #expect(notch.pins.isEmpty)
    }

    @Test func dragCanBeSetNotToOpenTheTray() {
        var notch = NotchInteraction()
        notch.configuration.openTrayOnDrag = false
        #expect(notch.handle(dragOnNotch) == [])
        #expect(!notch.isOpen)
    }
}
