import AppKit

enum AutomationPermission: Equatable, Sendable {
    case granted, denied, notDetermined, notRunning

    init(status: OSStatus) {
        self = switch status {
        case noErr: .granted
        case OSStatus(errAEEventNotPermitted): .denied
        case OSStatus(procNotFound): .notRunning
        default: .notDetermined
        }
    }
}

enum ScriptablePlayer: String, CaseIterable, Sendable {
    case music = "com.apple.Music"
    case spotify = "com.spotify.client"

    var name: String {
        switch self {
        case .music: "Apple Music"
        case .spotify: "Spotify"
        }
    }

    var isRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: rawValue).isEmpty
    }

    // Asking shows the system consent prompt and blocks, so this stays off the main actor.
    @concurrent
    func permission(ask: Bool) async -> AutomationPermission {
        let target = NSAppleEventDescriptor(bundleIdentifier: rawValue)
        guard let descriptor = target.aeDesc else { return .notDetermined }
        return AutomationPermission(status: AEDeterminePermissionToAutomateTarget(
            descriptor, typeWildCard, typeWildCard, ask
        ))
    }

    var stateScript: String {
        let duration = self == .spotify ? "(duration of current track) / 1000" : "duration of current track"
        let artwork = self == .spotify ? "artwork url of current track" : "\"\""
        return tell("""
        if player state is stopped then return {}
        return {name of current track, artist of current track, album of current track, \
        \(duration), player position, player state is playing, \(artwork)}
        """)
    }

    func script(for command: PlayerCommand) -> String {
        switch command {
        case .togglePlayPause: tell("playpause")
        case .next: tell("next track")
        case .previous: tell("previous track")
        case let .seek(position): tell("set player position to \(max(0, Int(position)))")
        }
    }

    var artworkDataScript: String {
        tell("return data of artwork 1 of current track")
    }

    private func tell(_ body: String) -> String {
        """
        tell application id "\(rawValue)"
        with timeout of 2 seconds
        \(body)
        end timeout
        end tell
        """
    }

    struct State: Equatable {
        var track: Track
        var artworkURL: URL?
    }

    func state(from result: NSAppleEventDescriptor, now: Date = .now) -> State? {
        guard result.numberOfItems >= 7,
              let title = result.atIndex(1)?.stringValue, !title.isEmpty else { return nil }
        let track = Track(
            identity: TrackIdentity(
                title: title,
                artist: result.atIndex(2)?.stringValue ?? "",
                album: result.atIndex(3)?.stringValue ?? ""
            ),
            duration: result.atIndex(4)?.doubleValue ?? 0,
            elapsed: result.atIndex(5)?.doubleValue ?? 0,
            timestamp: now,
            rate: result.atIndex(6)?.booleanValue == true ? 1 : 0,
            bundleID: rawValue
        )
        let artwork = result.atIndex(7)?.stringValue.flatMap { URL(string: $0) }
        return State(track: track, artworkURL: artwork?.scheme == "https" ? artwork : nil)
    }

    @MainActor
    @discardableResult
    static func run(_ source: String) -> NSAppleEventDescriptor? {
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        return error == nil ? result : nil
    }
}
