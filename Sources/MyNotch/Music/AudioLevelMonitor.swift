import Foundation
import Observation

@MainActor
@Observable
final class AudioLevelMonitor {
    // Restarting the tap is slow and flashes the recording indicator, so brief absences keep it running.
    private static let stopDelay: Duration = .seconds(2)
    private static let silenceLimit: TimeInterval = 3

    private(set) var levels = [Float](repeating: 0, count: AudioSpectrum.bandCount)
    private(set) var isReceivingAudio = false

    @ObservationIgnored private var tap: SystemAudioTap?
    @ObservationIgnored private var viewers = 0
    @ObservationIgnored private var stopTask: Task<Void, Never>?
    @ObservationIgnored private var lastSound = Date.distantPast

    func follow() async {
        addViewer()
        defer { removeViewer() }
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(60))
        }
    }

    func receive(_ next: [Float], isSilent: Bool, at date: Date = .now) {
        if !isSilent {
            lastSound = date
        }
        let receiving = date.timeIntervalSince(lastSound) < Self.silenceLimit
        if receiving != isReceivingAudio {
            isReceivingAudio = receiving
        }
        // Rises at once and falls gently, so beats stay sharp without flickering.
        levels = zip(levels, next).map { max($1, $0 * 0.75) }
    }

    private func addViewer() {
        viewers += 1
        stopTask?.cancel()
        guard tap == nil else { return }
        let tap = SystemAudioTap { [weak self] levels, isSilent in
            Task { @MainActor in self?.receive(levels, isSilent: isSilent) }
        }
        self.tap = tap
        tap.start()
    }

    private func removeViewer() {
        viewers -= 1
        guard viewers == 0 else { return }
        stopTask = Task { [weak self] in
            try? await Task.sleep(for: Self.stopDelay)
            guard !Task.isCancelled else { return }
            self?.stop()
        }
    }

    private func stop() {
        tap?.stop()
        tap = nil
        isReceivingAudio = false
        lastSound = .distantPast
        levels = levels.map { _ in 0 }
    }
}
