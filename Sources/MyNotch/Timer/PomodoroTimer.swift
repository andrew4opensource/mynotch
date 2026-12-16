import Foundation

enum TimerPhase: String, Codable {
    case focus, shortBreak, longBreak

    var title: String {
        switch self {
        case .focus: "Focus"
        case .shortBreak: "Short Break"
        case .longBreak: "Long Break"
        }
    }
}

struct TimerPlan: Equatable {
    var focus: TimeInterval = 25 * 60
    var shortBreak: TimeInterval = 5 * 60
    var longBreak: TimeInterval = 15 * 60
    var sessionsPerCycle = 4

    func length(of phase: TimerPhase) -> TimeInterval {
        switch phase {
        case .focus: focus
        case .shortBreak: shortBreak
        case .longBreak: longBreak
        }
    }
}

// Time is kept as a wall-clock end date, so sleeping or quitting does not stop the countdown.
struct PomodoroTimer: Codable, Equatable {
    private(set) var phase = TimerPhase.focus
    private(set) var completedFocus = 0
    private(set) var endDate: Date?
    private(set) var pausedRemaining: TimeInterval?
    private(set) var startedLength: TimeInterval?

    var isRunning: Bool { endDate != nil }
    var isUntouched: Bool { startedLength == nil }

    func length(_ plan: TimerPlan) -> TimeInterval {
        startedLength ?? plan.length(of: phase)
    }

    func remaining(at now: Date, _ plan: TimerPlan) -> TimeInterval {
        if let endDate { return max(0, endDate.timeIntervalSince(now)) }
        return pausedRemaining ?? length(plan)
    }

    func progress(at now: Date, _ plan: TimerPlan) -> Double {
        let total = length(plan)
        return total > 0 ? min(1, max(0, 1 - remaining(at: now, plan) / total)) : 0
    }

    func label(_ plan: TimerPlan) -> String {
        guard phase == .focus else { return phase.title }
        let total = max(plan.sessionsPerCycle, 1)
        return "Focus \(min(completedFocus + 1, total)) of \(total)"
    }

    mutating func start(at now: Date, _ plan: TimerPlan) {
        guard !isRunning else { return }
        let left = remaining(at: now, plan)
        startedLength = length(plan)
        pausedRemaining = nil
        endDate = now.addingTimeInterval(left)
    }

    mutating func pause(at now: Date) {
        guard let endDate else { return }
        pausedRemaining = max(0, endDate.timeIntervalSince(now))
        self.endDate = nil
    }

    mutating func reset() {
        if isUntouched {
            phase = .focus
            completedFocus = 0
        }
        clearCountdown()
    }

    mutating func skip(_ plan: TimerPlan) {
        switch phase {
        case .focus:
            completedFocus += 1
            phase = completedFocus >= plan.sessionsPerCycle ? .longBreak : .shortBreak
        case .shortBreak:
            phase = .focus
        case .longBreak:
            phase = .focus
            completedFocus = 0
        }
        clearCountdown()
    }

    mutating func finishIfDue(at now: Date, _ plan: TimerPlan) -> TimerPhase? {
        guard let endDate, endDate <= now else { return nil }
        let finished = phase
        skip(plan)
        return finished
    }

    private mutating func clearCountdown() {
        endDate = nil
        pausedRemaining = nil
        startedLength = nil
    }

    static func clockText(_ remaining: TimeInterval) -> String {
        let seconds = Int(remaining.rounded(.up))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}
