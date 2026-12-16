import Foundation

struct TeleprompterPlayback: Equatable {
    enum State: Equatable {
        case stopped, countingDown, playing, paused, ending
    }

    static let countdown: TimeInterval = 3
    static let endHold: TimeInterval = 3
    static let speedRange = 60...250
    static let speedStep = 10
    static let defaultSpeed = 130

    private(set) var state: State = .stopped
    private(set) var wordsPerMinute = defaultSpeed
    var wordCount = 0

    private var anchorProgress = 0.0
    private var anchorDate = Date.distantPast

    var isActive: Bool { state != .stopped }
    var isRunning: Bool { state == .countingDown || state == .playing }

    var duration: TimeInterval {
        Double(wordCount) / Double(wordsPerMinute) * 60
    }

    func progress(at now: Date) -> Double {
        guard state == .playing else { return anchorProgress }
        guard duration > 0 else { return 1 }
        return min(max(anchorProgress + now.timeIntervalSince(anchorDate) / duration, 0), 1)
    }

    func countdownRemaining(at now: Date) -> Int? {
        guard state == .countingDown else { return nil }
        return max(Int((Self.countdown - now.timeIntervalSince(anchorDate)).rounded(.up)), 1)
    }

    mutating func play(at now: Date) {
        guard wordCount > 0, !isRunning else { return }
        if anchorProgress >= 1 { anchorProgress = 0 }
        state = anchorProgress == 0 ? .countingDown : .playing
        anchorDate = now
    }

    mutating func pause(at now: Date) {
        guard isActive, state != .paused else { return }
        anchorProgress = progress(at: now)
        state = .paused
    }

    mutating func stop() {
        state = .stopped
        anchorProgress = 0
    }

    mutating func seek(to progress: Double, at now: Date) {
        guard isActive else { return }
        anchorProgress = min(max(progress, 0), 1)
        anchorDate = now
        if state == .ending, anchorProgress < 1 { state = .playing }
    }

    mutating func setSpeed(_ speed: Int, at now: Date) {
        if state == .playing {
            anchorProgress = progress(at: now)
            anchorDate = now
        }
        wordsPerMinute = min(max(speed, Self.speedRange.lowerBound), Self.speedRange.upperBound)
    }

    mutating func advance(to now: Date) {
        if state == .countingDown, now.timeIntervalSince(anchorDate) >= Self.countdown {
            state = .playing
            anchorDate = anchorDate.addingTimeInterval(Self.countdown)
        }
        if state == .playing, progress(at: now) >= 1 {
            state = .ending
            anchorProgress = 1
            anchorDate = now
        } else if state == .ending, now.timeIntervalSince(anchorDate) >= Self.endHold {
            stop()
        }
    }
}
