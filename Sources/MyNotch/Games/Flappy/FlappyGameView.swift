import SwiftUI

@MainActor
@Observable
final class FlappyModel {
    @ObservationIgnored var engine: FlappyEngine
    var isPaused = false
    @ObservationIgnored private var lastDate: Date?
    @ObservationIgnored private var active = false
    @ObservationIgnored private var savedBest: Int

    init() {
        savedBest = GameScores.int("flappy", "best")
        engine = FlappyEngine(random: FlappySplitMix64(seed: UInt64.random(in: 1...UInt64.max)))
        engine.best = savedBest
    }

    func activate() {
        active = true
        lastDate = nil
    }

    func deactivate() {
        active = false
        lastDate = nil
        if engine.phase == .running { isPaused = true }
        persistBest()
    }

    func tick(_ date: Date, width: Double) {
        guard active else { return }
        defer { lastDate = date }
        guard let last = lastDate else { return }
        if engine.worldWidth != width { engine.worldWidth = width }
        guard !isPaused else { return }
        let wasRunning = engine.phase == .running
        engine.step(date.timeIntervalSince(last))
        if wasRunning, engine.phase == .over { persistBest() }
    }

    func flapPressed() {
        if isPaused {
            isPaused = false
            return
        }
        engine.pressFlap()
    }

    func keyDown(_ key: GameKey, isRepeat: Bool) {
        switch key {
        case .space, .up:
            if !isRepeat { flapPressed() }
        case .returnKey:
            if isPaused {
                isPaused = false
            } else if engine.phase == .over {
                engine.pressFlap()
            }
        default:
            break
        }
    }

    private func persistBest() {
        guard engine.best > savedBest else { return }
        savedBest = engine.best
        GameScores.set(savedBest, "flappy", "best")
    }
}

struct FlappyGameView: View {
    @State private var model = FlappyModel()

    var body: some View {
        GeometryReader { proxy in
            let scale = proxy.size.height / FlappyEngine.worldHeight
            let worldWidth = scale > 0 ? proxy.size.width / scale : FlappyEngine.defaultWorldWidth
            TimelineView(.animation) { timeline in
                let _ = model.tick(timeline.date, width: worldWidth)
                let snapshot = model.engine
                let paused = model.isPaused
                Canvas { context, size in
                    FlappyRenderer.draw(snapshot, in: &context, size: size, paused: paused)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { model.flapPressed() }
        }
        .background(Color.black)
        .background(
            GameKeyCatcher(
                onKeyDown: { key, isRepeat in model.keyDown(key, isRepeat: isRepeat) }
            )
        )
        .onAppear { model.activate() }
        .onDisappear { model.deactivate() }
        .preferredColorScheme(.dark)
    }
}
