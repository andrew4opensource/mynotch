import AppKit
import Observation

enum TimerNotice: Equatable {
    case ending(Date)
    case finished(TimerPhase)
}

@MainActor
@Observable
final class TimerStore {
    static let endingWindow: TimeInterval = 60
    static let finishedDuration: TimeInterval = 10
    private static let key = "pomodoroTimer"

    private(set) var timer: PomodoroTimer
    private(set) var notice: TimerNotice?

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let playSound: () -> Void
    @ObservationIgnored private var finished: (phase: TimerPhase, until: Date)?
    @ObservationIgnored private var wakeTask: Task<Void, Never>?
    @ObservationIgnored private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    init(
        settings: AppSettings,
        defaults: UserDefaults = .standard,
        now: @escaping () -> Date = { .now },
        playSound: @escaping () -> Void = { NSSound(named: "Glass")?.play() }
    ) {
        self.settings = settings
        self.defaults = defaults
        self.now = now
        self.playSound = playSound
        var saved = defaults.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode(PomodoroTimer.self, from: $0) } ?? PomodoroTimer()
        // A phase that ran out while the app was closed moves on without a notice.
        _ = saved.finishIfDue(at: now(), settings.timerPlan)
        timer = saved
    }

    var plan: TimerPlan { settings.timerPlan }

    func start() {
        let workspace = NSWorkspace.shared.notificationCenter
        observers = [
            (workspace, observe(NSWorkspace.didWakeNotification, in: workspace)),
            (.default, observe(.NSSystemClockDidChange, in: .default)),
        ]
        update()
    }

    func stop() {
        observers.forEach { center, token in center.removeObserver(token) }
        observers = []
        wakeTask?.cancel()
    }

    func toggle() {
        change {
            if $0.isRunning {
                $0.pause(at: now())
            } else {
                $0.start(at: now(), plan)
            }
        }
    }

    func reset() {
        change { $0.reset() }
    }

    func skip() {
        change { $0.skip(plan) }
    }

    func update() {
        wakeTask?.cancel()
        let moment = now()
        var next = timer
        if let phase = next.finishIfDue(at: moment, plan) {
            timer = next
            save()
            finished = (phase, moment.addingTimeInterval(Self.finishedDuration))
            if settings.timerSound { playSound() }
        }
        if let finished, finished.until <= moment { self.finished = nil }

        let latest: TimerNotice? = if !settings.timerNotice {
            nil
        } else if let finished {
            .finished(finished.phase)
        } else if let end = timer.endDate, end.timeIntervalSince(moment) <= Self.endingWindow {
            .ending(end)
        } else {
            nil
        }
        if notice != latest { notice = latest }
        schedule(from: moment)
    }

    private func change(_ edit: (inout PomodoroTimer) -> Void) {
        edit(&timer)
        finished = nil
        save()
        update()
    }

    private func schedule(from moment: Date) {
        var dates = [finished?.until].compactMap { $0 }
        if let end = timer.endDate {
            let warning = end.addingTimeInterval(-Self.endingWindow)
            dates.append(warning > moment ? warning : end)
        }
        guard let next = dates.min() else { return }
        let wait = next.timeIntervalSince(moment)
        wakeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait + 0.05))
            guard !Task.isCancelled else { return }
            self?.update()
        }
    }

    private func save() {
        defaults.set(try? JSONEncoder().encode(timer), forKey: Self.key)
    }

    private func observe(_ name: Notification.Name, in center: NotificationCenter) -> NSObjectProtocol {
        center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
    }
}
