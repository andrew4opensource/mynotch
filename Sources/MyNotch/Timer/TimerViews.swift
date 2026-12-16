import SwiftUI

struct TimerWidget: View {
    let store: TimerStore

    var body: some View {
        // Ticks line up with whole seconds left, and a schedule that starts in the future would not tick until then.
        let origin = store.timer.endDate?.addingTimeInterval(-store.timer.length(store.plan))
        TimelineView(.periodic(from: origin ?? .now, by: 1)) { _ in
            // The timeline's own date can lag behind a button press, which would show a stale second.
            let now = Date.now
            let timer = store.timer
            let remaining = timer.remaining(at: now, store.plan)
            VStack(spacing: 8) {
                Text(timer.label(store.plan))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text(PomodoroTimer.clockText(remaining))
                    .font(.system(size: 34, weight: .semibold, design: .rounded).monospacedDigit())
                    .contentTransition(.numericText(countsDown: true))
                    .accessibilityLabel("Time left \(PomodoroTimer.clockText(remaining))")
                ProgressView(value: timer.progress(at: now, store.plan))
                    .progressViewStyle(.linear)
                    .tint(timer.phase == .focus ? .orange : .green)
                    .accessibilityHidden(true)
                HStack(spacing: 10) {
                    button("arrow.counterclockwise", "Reset") { store.reset() }
                    button(timer.isRunning ? "pause.fill" : "play.fill", timer.isRunning ? "Pause" : "Start", size: 32) {
                        store.toggle()
                    }
                    button("forward.end.fill", "Skip") { store.skip() }
                }
            }
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func button(_ symbol: String, _ label: String, size: CGFloat = 26, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.42, weight: .bold))
                .frame(width: size, height: size)
                .background(.white.opacity(0.12), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }
}

struct ClosedTimerView: View {
    let notice: TimerNotice
    let phase: TimerPhase
    let notchWidth: CGFloat?
    let barHeight: CGFloat

    private var endingPhase: TimerPhase {
        if case let .finished(done) = notice { done } else { phase }
    }

    private var message: String {
        if case .finished = notice {
            endingPhase == .focus ? "Focus done. Time for a break." : "Break over. Back to focus."
        } else {
            "\(endingPhase.title) ending"
        }
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    Image(systemName: "timer")
                        .foregroundStyle(endingPhase == .focus ? .orange : .green)
                        .frame(width: NotchGeometry.wingWidth)
                    if let notchWidth {
                        Color.clear.frame(width: notchWidth)
                    } else {
                        Text("Timer")
                            .frame(maxWidth: .infinity)
                    }
                    countdown
                        .frame(width: NotchGeometry.wingWidth)
                }
                .frame(height: barHeight)
                Text(message)
                    .padding(.horizontal, 16)
                    .frame(height: NotchGeometry.meetingRowHeight, alignment: .top)
            }
            .font(.system(size: 11, weight: .semibold))
            .lineLimit(1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(message)
        }
    }

    @ViewBuilder private var countdown: some View {
        if case let .ending(end) = notice {
            Text(PomodoroTimer.clockText(max(0, end.timeIntervalSince(.now))))
                .monospacedDigit()
        } else {
            Image(systemName: "checkmark")
        }
    }
}

struct TimerSettingsView: View {
    let settings: AppSettings

    var body: some View {
        @Bindable var settings = settings
        Section("Pomodoro") {
            minutes("Focus", $settings.focusMinutes)
            minutes("Short break", $settings.shortBreakMinutes)
            minutes("Long break", $settings.longBreakMinutes)
            Stepper(value: $settings.sessionsPerCycle, in: AppSettings.sessionRange) {
                LabeledContent("Focus sessions before a long break", value: "\(settings.sessionsPerCycle)")
            }
            Text("A running or paused countdown keeps its length. New lengths apply from the next one.")
                .foregroundStyle(.secondary)
        }
        Section("When time is up") {
            Toggle("Show the last minute and the end in the closed notch", isOn: $settings.timerNotice)
            Toggle("Play a sound", isOn: $settings.timerSound)
        }
    }

    private func minutes(_ title: String, _ value: Binding<Int>) -> some View {
        Stepper(value: value, in: AppSettings.timerMinuteRange) {
            LabeledContent(title, value: "\(value.wrappedValue) min")
        }
    }
}
