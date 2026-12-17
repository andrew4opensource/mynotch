import AppKit
import Observation

@MainActor
@Observable
final class MusicStore {
    private(set) var track: Track?
    private(set) var artwork: NSImage?
    private(set) var siteIcon: NSImage?
    private(set) var lyrics: [LyricLine] = []
    private(set) var universalUnavailable = false

    let audio = AudioLevelMonitor()

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let universal: UniversalNowPlaying
    @ObservationIgnored private let lyricsClient: LyricsClient

    @ObservationIgnored private var universalTrack: Track?
    @ObservationIgnored private var universalArtwork: (identity: TrackIdentity, image: NSImage)?
    @ObservationIgnored private var scripted: (player: ScriptablePlayer, track: Track)?
    @ObservationIgnored private var scriptedArtwork: (identity: TrackIdentity, image: NSImage)?
    @ObservationIgnored private var siteIconIdentity: TrackIdentity?
    @ObservationIgnored private var siteIconTask: Task<Void, Never>?
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var lyricsQuery: LyricsQuery?
    @ObservationIgnored private var lyricsTask: Task<Void, Never>?
    @ObservationIgnored private var lyricsCache: [LyricsQuery: [LyricLine]] = [:]

    init(
        settings: AppSettings,
        universal: UniversalNowPlaying = UniversalNowPlaying(),
        lyricsClient: LyricsClient = LyricsClient()
    ) {
        self.settings = settings
        self.universal = universal
        self.lyricsClient = lyricsClient
        universal.onMessage = { [weak self] in self?.receive($0) }
        universal.onUnavailable = { [weak self] in self?.universalUnavailable = true }
    }

    func start() {
        applySettings()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.pollScriptablePlayers()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    func stop() {
        pollTask?.cancel()
        lyricsTask?.cancel()
        universal.stop()
    }

    func applySettings() {
        if settings.universalNowPlaying {
            universalUnavailable = false
            universal.start()
        } else {
            universal.stop()
            universalTrack = nil
        }
        refresh()
    }

    func send(_ command: PlayerCommand) {
        if universalTrack != nil {
            universal.send(command)
        } else if let scripted {
            ScriptablePlayer.run(scripted.player.script(for: command))
        }
    }

    func receive(_ message: UniversalMessage) {
        guard settings.universalNowPlaying else { return }
        switch message {
        case let .track(track):
            universalTrack = track
            refreshSiteIcon()
        case let .artwork(identity, data):
            guard let image = NSImage(data: data) else { return }
            universalArtwork = (identity, image)
        }
        refresh()
    }

    private func refresh() {
        let current = universalTrack ?? scripted?.track
        if current != track {
            track = current
        }
        let stored = universalTrack != nil ? universalArtwork : scriptedArtwork
        let image = stored?.identity == current?.identity ? stored?.image : nil
        if image !== artwork {
            artwork = image
        }
        refreshLyrics()
    }

    private func refreshSiteIcon() {
        let identity = universalTrack?.identity
        guard identity != siteIconIdentity else { return }
        siteIconIdentity = identity
        siteIconTask?.cancel()
        siteIcon = nil
        guard let track = universalTrack, let bundleID = track.bundleID, BrowserPage.supports(bundleID) else { return }
        siteIconTask = Task { [weak self] in
            guard let page = await BrowserPage.activeURL(bundleID: bundleID, playing: track.title),
                  let image = await SiteIcon.image(for: page),
                  !Task.isCancelled, self?.siteIconIdentity == identity else { return }
            self?.siteIcon = image
        }
    }

    private func refreshLyrics() {
        let query = settings.lyricsLookup ? track.flatMap(LyricsQuery.init) : nil
        guard query != lyricsQuery else { return }
        lyricsQuery = query
        lyricsTask?.cancel()
        lyrics = query.flatMap { lyricsCache[$0] } ?? []
        guard let query, lyricsCache[query] == nil else { return }
        lyricsTask = Task { [weak self, lyricsClient] in
            // Players often publish a title before its artist and duration have settled.
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, let found = try? await lyricsClient.lyrics(for: query) else { return }
            guard !Task.isCancelled else { return }
            self?.lyricsCache[query] = found
            self?.lyrics = found
        }
    }

    // Only players the user has already allowed are queried, so polling never raises a consent prompt.
    private func pollScriptablePlayers() async {
        guard universalTrack == nil else {
            scripted = nil
            return
        }
        var found: [(ScriptablePlayer, ScriptablePlayer.State)] = []
        for player in ScriptablePlayer.allCases where player.isRunning {
            guard await player.permission(ask: false) == .granted,
                  let result = ScriptablePlayer.run(player.stateScript),
                  let state = player.state(from: result) else { continue }
            found.append((player, state))
        }
        guard universalTrack == nil, !Task.isCancelled else { return }
        let best = found.first { $0.1.track.isPlaying } ?? found.first
        scripted = best.map { ($0.0, $0.1.track) }
        refresh()
        if let (player, state) = best, scriptedArtwork?.identity != state.track.identity {
            await loadArtwork(from: player, state)
        }
    }

    private func loadArtwork(from player: ScriptablePlayer, _ state: ScriptablePlayer.State) async {
        let data: Data? = switch player {
        case .music: ScriptablePlayer.run(player.artworkDataScript)?.data
        case .spotify: await Self.download(state.artworkURL)
        }
        guard let image = data.flatMap(NSImage.init(data:)) else { return }
        scriptedArtwork = (state.track.identity, image)
        refresh()
    }

    private static func download(_ url: URL?) async -> Data? {
        guard let url else { return nil }
        return try? await URLSession.shared.data(from: url).0
    }
}
