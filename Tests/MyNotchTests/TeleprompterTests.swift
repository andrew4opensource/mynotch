import AppKit
import Testing
@testable import MyNotch

struct TeleprompterPlaybackTests {
    private let start = Date(timeIntervalSinceReferenceDate: 1000)

    private func playing(words: Int = 130) -> TeleprompterPlayback {
        var playback = TeleprompterPlayback()
        playback.wordCount = words
        playback.play(at: start)
        playback.advance(to: start.addingTimeInterval(3))
        return playback
    }

    @Test func countsDownThenScrollsAtTheChosenSpeed() {
        var playback = TeleprompterPlayback()
        playback.wordCount = 130
        playback.play(at: start)
        #expect(playback.state == .countingDown)
        #expect(playback.countdownRemaining(at: start.addingTimeInterval(1.5)) == 2)
        playback.advance(to: start.addingTimeInterval(3))
        #expect(playback.state == .playing)
        #expect(playback.progress(at: start.addingTimeInterval(33)) == 0.5)
    }

    @Test func resumingSkipsTheCountdownAndKeepsThePlace() {
        var playback = playing()
        playback.pause(at: start.addingTimeInterval(33))
        #expect(playback.progress(at: start.addingTimeInterval(500)) == 0.5)
        playback.play(at: start.addingTimeInterval(500))
        #expect(playback.state == .playing)
        #expect(playback.progress(at: start.addingTimeInterval(515)) == 0.75)
    }

    @Test func changingSpeedKeepsThePlaceAndStaysInRange() {
        var playback = playing()
        playback.setSpeed(250, at: start.addingTimeInterval(33))
        #expect(playback.progress(at: start.addingTimeInterval(33)) == 0.5)
        playback.setSpeed(1000, at: start)
        #expect(playback.wordsPerMinute == 250)
        playback.setSpeed(0, at: start)
        #expect(playback.wordsPerMinute == 60)
    }

    @Test func holdsAtTheEndThenStopsAndRewinds() {
        var playback = playing()
        playback.advance(to: start.addingTimeInterval(63))
        #expect(playback.state == .ending)
        playback.advance(to: start.addingTimeInterval(65))
        #expect(playback.state == .ending)
        playback.advance(to: start.addingTimeInterval(66))
        #expect(playback.state == .stopped)
        #expect(playback.progress(at: start) == 0)
    }

    @Test func emptyScriptsDoNotPlay() {
        var playback = TeleprompterPlayback()
        playback.play(at: start)
        #expect(playback.state == .stopped)
    }
}

@MainActor
struct TeleprompterStoreTests {
    private func defaults() -> UserDefaults {
        UserDefaults(suiteName: "teleprompter-tests-\(UUID().uuidString)")!
    }

    @Test func scriptsPersistAndAreNamedFromTheirFirstLine() {
        let defaults = defaults()
        let store = TeleprompterStore(defaults: defaults)
        store.updateSelectedText("\n  Welcome everyone \nSecond line")
        store.addScript()
        let reloaded = TeleprompterStore(defaults: defaults)
        #expect(reloaded.scripts.map(\.title) == ["Welcome everyone", "New script"])
        #expect(reloaded.selectedID == store.selectedID)
    }

    @Test func deletingThePlayingScriptStopsItAndLeavesOneBehind() {
        let store = TeleprompterStore(defaults: defaults())
        store.updateSelectedText("one two three")
        store.play(on: "display")
        #expect(store.playback.isActive)
        store.delete(store.selectedID)
        #expect(!store.playback.isActive)
        #expect(store.scripts.count == 1)
        #expect(store.selected.text.isEmpty)
    }

    @Test func claimsAndReleasesShortcutsWithTheSession() {
        let store = TeleprompterStore(defaults: defaults())
        var changes: [Bool] = []
        store.onActiveChange = { changes.append($0) }
        store.updateSelectedText("one two three")
        store.play(on: "display")
        store.pause()
        store.stop()
        #expect(changes == [true, false])
    }

    @Test func wrapsLongParagraphsAndKeepsBlankLines() {
        let font = TeleprompterTextSize.medium.font
        let long = Array(repeating: "teleprompter", count: 20).joined(separator: " ")
        let lines = TeleprompterLayout.lines("Intro\n\n\(long)\n", width: 376, font: font)
        #expect(lines.prefix(2) == ["Intro", ""])
        #expect(lines.count > 3)
        #expect(lines.dropFirst(2).joined(separator: " ") == long)
    }
}
