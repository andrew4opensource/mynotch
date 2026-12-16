import SwiftUI

@MainActor
@Observable
final class PongModel {
    @ObservationIgnored private(set) var engine: PongEngine
    @ObservationIgnored private var lastDate: Date?
    @ObservationIgnored private var active = false
    @ObservationIgnored private var savedWins: Int
    @ObservationIgnored private var savedBestStreak: Int
    @ObservationIgnored private var heldKeys: [GameKey] = []

    init() {
        savedWins = GameScores.int("pong", "wins")
        savedBestStreak = GameScores.int("pong", "bestStreak")
        engine = PongEngine(
            random: PongSplitMix64(seed: UInt64.random(in: 1...UInt64.max)),
            wins: savedWins,
            bestStreak: savedBestStreak
        )
    }

    func activate() {
        active = true
        lastDate = nil
    }

    func deactivate() {
        active = false
        lastDate = nil
        heldKeys = []
        engine.setMovement(up: false, down: false)
        engine.setPointer(nil)
        engine.pause()
        persistScores()
    }

    func tick(_ date: Date, width: Double) {
        guard active else { return }
        defer { lastDate = date }
        guard let last = lastDate else { return }
        if engine.worldWidth != width { engine.worldWidth = width }
        engine.step(date.timeIntervalSince(last))
        persistScores()
    }

    func pointer(y: Double?) {
        engine.setPointer(y)
    }

    func keyDown(_ key: GameKey, isRepeat: Bool) {
        switch key {
        case .up, .down, .character("w"), .character("s"):
            if !heldKeys.contains(key) { heldKeys.append(key) }
            syncMovement()
        case .space:
            if !isRepeat { engine.primaryAction() }
        case .returnKey:
            if !isRepeat, engine.phase == .matchOver { engine.restartMatch() }
        default:
            break
        }
    }

    func keyUp(_ key: GameKey) {
        heldKeys.removeAll { $0 == key }
        syncMovement()
    }

    private func syncMovement() {
        let up = heldKeys.contains(.up) || heldKeys.contains(.character("w"))
        let down = heldKeys.contains(.down) || heldKeys.contains(.character("s"))
        engine.setMovement(up: up, down: down)
    }

    private func persistScores() {
        guard engine.wins != savedWins || engine.bestStreak != savedBestStreak else { return }
        savedWins = engine.wins
        savedBestStreak = engine.bestStreak
        GameScores.set(savedWins, "pong", "wins")
        GameScores.set(savedBestStreak, "pong", "bestStreak")
    }
}

struct PongGameView: View {
    @State private var model = PongModel()

    var body: some View {
        GeometryReader { proxy in
            let scale = proxy.size.height / PongEngine.worldHeight
            let worldWidth = scale > 0 ? proxy.size.width / scale : PongEngine.defaultWidth
            TimelineView(.animation) { timeline in
                let _ = model.tick(timeline.date, width: worldWidth)
                let snapshot = model.engine
                Canvas { context, size in
                    PongRenderer.draw(snapshot, in: &context, size: size)
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case let .active(point): model.pointer(y: point.y / scale)
                case .ended: model.pointer(y: nil)
                }
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { model.pointer(y: $0.location.y / scale) }
                    .onEnded { _ in model.pointer(y: nil) }
            )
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
