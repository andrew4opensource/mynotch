import Foundation
import Observation

@MainActor
@Observable
final class TeleprompterStore {
    private enum Key {
        static let scripts = "teleprompterScripts"
        static let selected = "teleprompterSelectedScript"
        static let speed = "teleprompterWordsPerMinute"
        static let textSize = "teleprompterTextSize"
    }

    nonisolated static let readingWidth: CGFloat = 420
    nonisolated static let textInset: CGFloat = 22

    private(set) var scripts: [TeleprompterScript]
    private(set) var playback = TeleprompterPlayback()
    private(set) var playingID: UUID?
    private(set) var lines: [String] = []
    private(set) var displayID: String?

    var selectedID: UUID {
        didSet { defaults.set(selectedID.uuidString, forKey: Key.selected) }
    }

    var textSize: TeleprompterTextSize {
        didSet {
            defaults.set(textSize.rawValue, forKey: Key.textSize)
            reflow()
            onChange()
        }
    }

    @ObservationIgnored var onChange: () -> Void = {}
    @ObservationIgnored var onActiveChange: (Bool) -> Void = { _ in }
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var ticker: Task<Void, Never>?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let saved = defaults.data(forKey: Key.scripts)
            .flatMap { try? JSONDecoder().decode([TeleprompterScript].self, from: $0) } ?? []
        let scripts = saved.isEmpty ? [TeleprompterScript()] : saved
        self.scripts = scripts
        let selected = defaults.string(forKey: Key.selected).flatMap(UUID.init)
        selectedID = scripts.first { $0.id == selected }?.id ?? scripts[0].id
        textSize = defaults.string(forKey: Key.textSize).flatMap(TeleprompterTextSize.init) ?? .medium
        let speed = defaults.integer(forKey: Key.speed)
        if speed > 0 {
            playback.setSpeed(speed, at: .now)
        }
    }

    var selected: TeleprompterScript {
        scripts.first { $0.id == selectedID } ?? scripts[0]
    }

    var isSelectedPaused: Bool {
        playingID == selectedID && playback.state == .paused
    }

    func addScript() {
        let script = TeleprompterScript()
        scripts.append(script)
        selectedID = script.id
        save()
    }

    func delete(_ id: UUID) {
        guard let index = scripts.firstIndex(where: { $0.id == id }) else { return }
        if playingID == id { stop() }
        scripts.remove(at: index)
        if scripts.isEmpty { scripts = [TeleprompterScript()] }
        if selectedID == id { selectedID = scripts[min(index, scripts.count - 1)].id }
        save()
    }

    func updateSelectedText(_ text: String) {
        guard let index = scripts.firstIndex(where: { $0.id == selectedID }), scripts[index].text != text else { return }
        scripts[index].text = text
        save()
        if playingID == selectedID {
            reflow()
            if lines.isEmpty { stop() }
        }
    }

    func play(on displayID: String, now: Date = .now) {
        guard selected.wordCount > 0 else { return }
        if playingID != selectedID {
            playback.stop()
            playingID = selectedID
        }
        self.displayID = displayID
        reflow()
        resume(now: now)
    }

    func resume(now: Date = .now) {
        transition { $0.play(at: now) }
    }

    func pause(now: Date = .now) {
        transition { $0.pause(at: now) }
    }

    func togglePlayPause(now: Date = .now) {
        if playback.isRunning {
            pause(now: now)
        } else {
            resume(now: now)
        }
    }

    func stop() {
        transition { $0.stop() }
    }

    func advance(to now: Date) {
        transition { $0.advance(to: now) }
    }

    func changeSpeed(by steps: Int, now: Date = .now) {
        playback.setSpeed(playback.wordsPerMinute + steps * TeleprompterPlayback.speedStep, at: now)
        defaults.set(playback.wordsPerMinute, forKey: Key.speed)
    }

    func skip(lines count: Double, now: Date = .now) {
        guard !lines.isEmpty else { return }
        let progress = playback.progress(at: now) + count / Double(lines.count)
        transition { $0.seek(to: progress, at: now) }
    }

    private func transition(_ change: (inout TeleprompterPlayback) -> Void) {
        var next = playback
        change(&next)
        guard next != playback else { return }
        let previous = playback.state
        let wasActive = playback.isActive
        playback = next
        if !next.isActive { playingID = nil }
        if next.isActive != wasActive {
            runTicker(next.isActive)
            onActiveChange(next.isActive)
        }
        if next.state != previous { onChange() }
    }

    private func runTicker(_ run: Bool) {
        ticker?.cancel()
        guard run else { return }
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                self?.advance(to: .now)
            }
        }
    }

    private func reflow() {
        guard let script = scripts.first(where: { $0.id == playingID }) else { return }
        lines = TeleprompterLayout.lines(script.text, width: Self.readingWidth - Self.textInset * 2, font: textSize.font)
        playback.wordCount = script.wordCount
    }

    private func save() {
        defaults.set(try? JSONEncoder().encode(scripts), forKey: Key.scripts)
    }
}
