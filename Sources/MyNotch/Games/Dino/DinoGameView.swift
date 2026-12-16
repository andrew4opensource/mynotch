import SwiftUI

@MainActor
final class DinoModel {
    var engine: DinoEngine
    var isPaused = false
    private var lastDate: Date?
    private var active = false
    private var savedBest: Int

    init() {
        savedBest = GameScores.int("dino", "best")
        engine = DinoEngine(random: DinoSplitMix64(seed: UInt64.random(in: 1...UInt64.max)))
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

    func jumpPressed() {
        if isPaused {
            isPaused = false
            return
        }
        engine.pressJump()
    }

    func keyDown(_ key: GameKey, isRepeat: Bool) {
        switch key {
        case .space, .up:
            if !isRepeat { jumpPressed() }
        case .down:
            engine.setDown(true)
        case .returnKey:
            if isPaused { isPaused = false } else if engine.phase == .over { engine.pressJump() }
        default:
            break
        }
    }

    func keyUp(_ key: GameKey) {
        switch key {
        case .space, .up: engine.releaseJump()
        case .down: engine.setDown(false)
        default: break
        }
    }

    private func persistBest() {
        guard engine.best > savedBest else { return }
        savedBest = engine.best
        GameScores.set(savedBest, "dino", "best")
    }
}

struct DinoGameView: View {
    @State private var model = DinoModel()

    var body: some View {
        GeometryReader { proxy in
            let scale = proxy.size.height / DinoEngine.worldHeight
            let worldWidth = scale > 0 ? proxy.size.width / scale : 920
            TimelineView(.animation) { timeline in
                let _ = model.tick(timeline.date, width: worldWidth)
                let snapshot = model.engine
                let paused = model.isPaused
                Canvas { context, size in
                    DinoRenderer.draw(snapshot, in: &context, size: size, paused: paused)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { model.jumpPressed() }
        }
        .background(Color.black)
        .background(
            GameKeyCatcher(
                onKeyDown: { key, isRepeat in model.keyDown(key, isRepeat: isRepeat) },
                onKeyUp: { key in model.keyUp(key) }
            )
        )
        .onAppear { model.activate() }
        .onDisappear { model.deactivate() }
        .preferredColorScheme(.dark)
    }
}
