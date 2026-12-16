import Foundation
import Testing
@testable import MyNotch

struct MusicTests {
    private func track(
        title: String = "Song", artist: String = "Band", duration: TimeInterval = 200,
        elapsed: TimeInterval = 10, rate: Double = 1
    ) -> Track {
        Track(
            identity: TrackIdentity(title: title, artist: artist, album: ""),
            duration: duration, elapsed: elapsed, timestamp: Date(timeIntervalSince1970: 1000),
            rate: rate, bundleID: nil
        )
    }

    @Test func positionAdvancesOnlyWhilePlayingAndStopsAtTheEnd() {
        let later = Date(timeIntervalSince1970: 1005)
        #expect(track().position(at: later) == 15)
        #expect(track(rate: 0).position(at: later) == 10)
        #expect(track(elapsed: 198).position(at: later) == 200)
        #expect(Track.timeText(75) == "1:15")
        #expect(Track.timeText(3671) == "1:01:11")
    }

    @Test func parsesHelperOutput() {
        let playing = #"{"title":"Song","artist":"Band","album":"LP","duration":200,"elapsed":12,"rate":0,"timestamp":1000,"playing":true,"bundle":"com.apple.Safari"}"#
        guard case let .track(track?) = UniversalMessage.parse(Data(playing.utf8)) else {
            Issue.record("no track")
            return
        }
        #expect(track.title == "Song")
        #expect(track.isPlaying)
        #expect(track.bundleID == "com.apple.Safari")

        let paused = #"{"title":"Song","rate":1,"playing":false}"#
        guard case let .track(stopped?) = UniversalMessage.parse(Data(paused.utf8)) else {
            Issue.record("no track")
            return
        }
        #expect(!stopped.isPlaying)

        #expect(UniversalMessage.parse(Data("{}".utf8)) == .track(nil))
        #expect(UniversalMessage.parse(Data("garbage".utf8)) == nil)
        let art = #"{"title":"Song","artist":"Band","album":"LP","artwork":"aGk="}"#
        #expect(UniversalMessage.parse(Data(art.utf8))
            == .artwork(TrackIdentity(title: "Song", artist: "Band", album: "LP"), Data("hi".utf8)))
    }

    @Test func splitsOutputIntoLinesAcrossChunks() {
        var buffer = LineBuffer()
        #expect(buffer.append(Data("ab".utf8)) == [])
        #expect(buffer.append(Data("c\nde\nf".utf8)) == [Data("abc".utf8), Data("de".utf8)])
        #expect(buffer.append(Data("\n".utf8)) == [Data("f".utf8)])
    }

    @Test func parsesSyncedLyrics() {
        let lines = LRC.parse("[ar:Band]\n[00:12.50] second\n[00:01.00]first\n[00:20.00][00:30.00] chorus\n[00:40.00]")
        #expect(lines.map(\.time) == [1, 12.5, 20, 30, 40])
        #expect(LRC.text(at: 0, in: lines) == nil)
        #expect(LRC.text(at: 13, in: lines) == "second")
        #expect(LRC.text(at: 31, in: lines) == "chorus")
        #expect(LRC.text(at: 41, in: lines) == nil)
    }

    @Test func lyricWindowSkipsBlankNeighbours() {
        let lines = LRC.parse("[00:01.00]one\n[00:02.00]\n[00:03.00]two\n[00:04.00]three")
        #expect(LRC.window(at: 0, in: lines).map(\.text) == [nil, "one"])
        #expect(LRC.window(at: 2.5, in: lines).map(\.text) == ["one", nil, "two"])
        #expect(LRC.window(at: 3.5, in: lines).map(\.text) == ["one", "two", "three"])
        #expect(LRC.window(at: 9, in: lines).map(\.slot) == [-1, 0])
    }

    @Test(arguments: [(80.0, 0), (1000.0, 2), (8000.0, 4)])
    func toneLandsInItsBand(frequency: Double, band: Int) {
        let rate = 48000.0
        let samples = (0..<AudioSpectrum.sampleCount).map { Float(0.5 * sin(2 * .pi * frequency * Double($0) / rate)) }
        let decibels = AudioSpectrum().bandDecibels(of: samples, sampleRate: rate)
        #expect(decibels.firstIndex(of: decibels.max()!) == band)
    }

    @MainActor
    @Test func waveFallsBackWhenOnlySilenceArrives() {
        let monitor = AudioLevelMonitor()
        let start = Date(timeIntervalSince1970: 1000)
        monitor.receive([0, 0, 0, 0, 0], isSilent: true, at: start)
        #expect(!monitor.isReceivingAudio)
        monitor.receive([1, 0, 0, 0, 0], isSilent: false, at: start)
        #expect(monitor.isReceivingAudio)
        monitor.receive([0, 0, 0, 0, 0], isSilent: true, at: start.addingTimeInterval(1))
        #expect(monitor.levels[0] == 0.75)
        monitor.receive([0, 0, 0, 0, 0], isSilent: true, at: start.addingTimeInterval(4))
        #expect(!monitor.isReceivingAudio)
    }

    @Test func lyricsAreOnlyRequestedForSongs() {
        #expect(LyricsQuery(track: track(artist: "")) == nil)
        #expect(LyricsQuery(track: track(duration: 10)) == nil)
        #expect(LyricsQuery(track: track(duration: 3600)) == nil)
        let query = LyricsQuery(track: track(title: "Song (Official Music Video)", artist: "Band - Topic"))
        #expect(query?.title == "Song")
        #expect(query?.artist == "Band")
    }

    @Test func fallsBackToSearchAndMatchesDuration() async throws {
        let client = LyricsClient { request in
            let url = request.url!
            let isSearch = url.path.hasSuffix("search")
            if !isSearch { #expect(url.query(percentEncoded: true)?.contains("A%2BB") == true) }
            let body = isSearch
                ? #"[{"duration":90,"syncedLyrics":"[00:01.00]wrong"},{"duration":201,"syncedLyrics":"[00:01.00]right"}]"#
                : "{}"
            let response = HTTPURLResponse(url: url, statusCode: isSearch ? 200 : 404, httpVersion: nil, headerFields: nil)!
            return (Data(body.utf8), response)
        }
        let query = try #require(LyricsQuery(track: track(title: "A+B")))
        #expect(try await client.lyrics(for: query) == [LyricLine(time: 1, text: "right")])
    }

    @Test func readsScriptedPlayerState() {
        let list = NSAppleEventDescriptor.list()
        let values: [NSAppleEventDescriptor] = [
            .init(string: "Song"), .init(string: "Band"), .init(string: "LP"),
            .init(double: 200), .init(double: 12.5), .init(boolean: true),
            .init(string: "https://i.scdn.co/image/x"),
        ]
        for (index, value) in values.enumerated() { list.insert(value, at: index + 1) }
        let state = ScriptablePlayer.spotify.state(from: list)
        #expect(state?.track.title == "Song")
        #expect(state?.track.elapsed == 12.5)
        #expect(state?.track.isPlaying == true)
        #expect(state?.artworkURL?.host() == "i.scdn.co")
        #expect(ScriptablePlayer.spotify.state(from: .list()) == nil)
    }

    @Test func musicIsTheLowestClosedNotchPriority() {
        let music = ClosedActivity.music(isPlaying: true)
        #expect(ClosedActivity.shown(among: [music, ClosedActivity.agent(.working)]) == .agentWorking)
        #expect(ClosedActivity.shown(among: [music, ClosedActivity.agent(.needsApproval)]) == .agentApproval)
        #expect(ClosedActivity.shown(among: [music, ClosedActivity.agent(.idle)]) == .music)
        #expect(ClosedActivity.music(isPlaying: false) == nil)
    }

    @MainActor
    @Test func storeShowsTheUniversalTrackWithItsArtworkOnly() throws {
        let defaults = try #require(UserDefaults(suiteName: "MusicTests"))
        defaults.removePersistentDomain(forName: "MusicTests")
        let settings = AppSettings(defaults: defaults)
        settings.lyricsLookup = false
        let store = MusicStore(settings: settings, universal: UniversalNowPlaying(script: nil))
        let png = try #require(Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="))
        store.receive(.track(track()))
        store.receive(.artwork(track().identity, png))
        #expect(store.track?.title == "Song")
        #expect(store.artwork != nil)
        store.receive(.track(track(title: "Other")))
        #expect(store.artwork == nil)
        store.receive(.track(nil))
        #expect(store.track == nil)
    }
}
