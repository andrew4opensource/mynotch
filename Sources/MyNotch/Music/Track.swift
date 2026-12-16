import Foundation

struct TrackIdentity: Hashable, Sendable {
    var title: String
    var artist: String
    var album: String
}

struct Track: Equatable, Sendable {
    var identity: TrackIdentity
    var duration: TimeInterval
    var elapsed: TimeInterval
    var timestamp: Date
    var rate: Double
    var bundleID: String?

    var title: String { identity.title }
    var artist: String { identity.artist }
    var isPlaying: Bool { rate > 0 }

    func position(at date: Date) -> TimeInterval {
        let position = elapsed + max(0, date.timeIntervalSince(timestamp)) * rate
        return max(0, duration > 0 ? min(position, duration) : position)
    }

    static func timeText(_ seconds: TimeInterval) -> String {
        let total = Int(max(0, seconds))
        let (hours, minutes, rest) = (total / 3600, total / 60 % 60, total % 60)
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, rest)
            : String(format: "%d:%02d", minutes, rest)
    }
}

enum PlayerCommand: Equatable {
    case togglePlayPause, next, previous
    case seek(TimeInterval)
}
