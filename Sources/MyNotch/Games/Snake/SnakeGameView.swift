import SwiftUI

@MainActor
@Observable
final class SnakeModel {
    private(set) var engine: SnakeEngine
    private var savedBest: Int

    init() {
        savedBest = GameScores.int("snake", "best")
        engine = SnakeEngine(random: SnakeSplitMix64(seed: UInt64.random(in: 1...UInt64.max)))
        engine.best = savedBest
    }

    var isRunning: Bool { engine.phase == .running }

    func advance() {
        engine.step()
        if engine.phase == .over { persistBest() }
    }

    func deactivate() {
        engine.pauseIfRunning()
        persistBest()
    }

    func keyDown(_ key: GameKey, isRepeat: Bool) {
        switch key {
        case .left: engine.turn(.left)
        case .right: engine.turn(.right)
        case .up: engine.turn(.up)
        case .down: engine.turn(.down)
        case .space:
            if !isRepeat { engine.togglePause() }
        case .returnKey:
            engine.restart()
        default:
            break
        }
    }

    private func persistBest() {
        guard engine.best > savedBest else { return }
        savedBest = engine.best
        GameScores.set(savedBest, "snake", "best")
    }
}

struct SnakeGameView: View {
    @State private var model = SnakeModel()

    var body: some View {
        let engine = model.engine
        let running = model.isRunning
        GeometryReader { proxy in
            let cell = min(
                proxy.size.width / CGFloat(SnakeEngine.columns),
                proxy.size.height / CGFloat(SnakeEngine.rows)
            )
            Canvas { context, _ in
                SnakeBoardRenderer.draw(engine, cell: cell, in: &context)
            }
            .frame(width: cell * CGFloat(SnakeEngine.columns), height: cell * CGFloat(SnakeEngine.rows))
            .frame(width: proxy.size.width, height: proxy.size.height)
            .overlay { SnakeStatusBadge(phase: engine.phase) }
            .overlay(alignment: .topTrailing) {
                Text("\(engine.score)   best \(engine.best)")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.6))
                    .padding(8)
            }
        }
        .background(Color.black)
        .background(
            GameKeyCatcher(
                onKeyDown: { key, isRepeat in model.keyDown(key, isRepeat: isRepeat) }
            )
        )
        .task(id: running) {
            while model.isRunning {
                try? await Task.sleep(for: .seconds(model.engine.stepInterval))
                if Task.isCancelled { break }
                model.advance()
            }
        }
        .onDisappear { model.deactivate() }
        .preferredColorScheme(.dark)
    }
}

private enum SnakeBoardRenderer {
    static func draw(_ engine: SnakeEngine, cell: CGFloat, in context: inout GraphicsContext) {
        let count = max(engine.body.count, 1)
        let body = Color(red: 0.42, green: 0.95, blue: 0.55)
        for (index, point) in engine.body.enumerated() {
            let fade = index == 0 ? 1 : 1 - 0.45 * Double(index) / Double(count)
            context.fill(
                Path(roundedRect: cellRect(point, cell: cell), cornerRadius: cell * 0.3),
                with: .color(body.opacity(fade))
            )
        }
        if let food = engine.food {
            let rect = cellRect(food, cell: cell).insetBy(dx: cell * 0.15, dy: cell * 0.15)
            context.fill(Path(ellipseIn: rect), with: .color(Color(red: 1, green: 0.38, blue: 0.32)))
        }
    }

    private static func cellRect(_ point: SnakePoint, cell: CGFloat) -> CGRect {
        CGRect(x: CGFloat(point.x) * cell, y: CGFloat(point.y) * cell, width: cell, height: cell)
            .insetBy(dx: cell * 0.1, dy: cell * 0.1)
    }
}

private struct SnakeStatusBadge: View {
    let phase: SnakeEngine.Phase

    var body: some View {
        Text(message)
            .font(.system(size: 13, weight: .medium, design: .rounded))
            .foregroundStyle(.white.opacity(0.85))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Capsule().fill(Color.black.opacity(0.6)))
            .opacity(phase == .running ? 0 : 1)
    }

    private var message: String {
        switch phase {
        case .ready: "Press an arrow key"
        case .running: ""
        case .paused: "Paused. Space to resume"
        case .over: "Game over. Return to restart"
        }
    }
}
