import SwiftUI

@MainActor
@Observable
final class TetrisModel {
    enum Phase { case playing, paused, over }

    private(set) var engine = TetrisEngine()
    private(set) var phase = Phase.playing
    private(set) var best = GameScores.int("tetris", "best")
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var lastTick = Date()

    func start() {
        guard phase == .playing, timer == nil else { return }
        lastTick = Date()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        if phase == .playing { phase = .paused }
    }

    func restart() {
        timer?.invalidate()
        timer = nil
        engine = TetrisEngine()
        phase = .playing
        start()
    }

    func togglePause() {
        switch phase {
        case .playing:
            timer?.invalidate()
            timer = nil
            phase = .paused
        case .paused:
            phase = .playing
            start()
        case .over:
            break
        }
    }

    func handle(_ key: GameKey, isRepeat: Bool) {
        switch key {
        case .character("p"), .escape:
            if !isRepeat { togglePause() }
            return
        case .returnKey:
            if phase == .over { restart() }
            return
        default:
            break
        }
        guard phase == .playing else { return }
        switch key {
        case .up: engine.shift(-1)
        case .down: engine.shift(1)
        case .right: engine.softDrop()
        case .left where !isRepeat, .character("x") where !isRepeat: engine.rotate(clockwise: true)
        case .character("z") where !isRepeat: engine.rotate(clockwise: false)
        case .space where !isRepeat: engine.hardDrop()
        case .character("c") where !isRepeat: engine.holdPiece()
        default: break
        }
        settle()
    }

    private func tick() {
        let now = Date()
        let dt = min(now.timeIntervalSince(lastTick), 0.25)
        lastTick = now
        engine.advance(by: dt)
        settle()
    }

    private func settle() {
        if engine.score > best {
            best = engine.score
            GameScores.set(best, "tetris", "best")
        }
        if engine.isGameOver {
            timer?.invalidate()
            timer = nil
            phase = .over
        }
    }
}

enum TetrisPalette {
    static func color(_ kind: TetrisKind) -> Color {
        switch kind {
        case .i: Color(red: 0.0, green: 0.85, blue: 0.9)
        case .o: Color(red: 0.98, green: 0.85, blue: 0.1)
        case .t: Color(red: 0.7, green: 0.3, blue: 0.9)
        case .s: Color(red: 0.25, green: 0.85, blue: 0.35)
        case .z: Color(red: 0.95, green: 0.25, blue: 0.25)
        case .j: Color(red: 0.2, green: 0.4, blue: 0.95)
        case .l: Color(red: 1.0, green: 0.6, blue: 0.15)
        }
    }
}

struct TetrisGameView: View {
    @State private var model = TetrisModel()

    var body: some View {
        GeometryReader { geo in
            let cell = max(8, floor(min((geo.size.height - 8) / CGFloat(TetrisEngine.rows), 16)))
            HStack(spacing: 16) {
                board(cell: cell)
                panel(cell: cell)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(GameKeyCatcher(onKeyDown: model.handle))
        .onAppear { model.start() }
        .onDisappear { model.stop() }
        .preferredColorScheme(.dark)
    }

    private func board(cell: CGFloat) -> some View {
        let width = cell * CGFloat(TetrisEngine.columns)
        let height = cell * CGFloat(TetrisEngine.rows)
        return Canvas { context, _ in
            let engine = model.engine
            let gap: CGFloat = 1
            func rect(_ x: Int, _ y: Int) -> CGRect {
                CGRect(x: CGFloat(x) * cell + gap / 2, y: CGFloat(y) * cell + gap / 2, width: cell - gap, height: cell - gap)
            }
            for y in 0..<TetrisEngine.rows {
                for x in 0..<TetrisEngine.columns {
                    let path = Path(roundedRect: rect(x, y), cornerRadius: 2)
                    if let kind = engine.board[y][x] {
                        context.fill(path, with: .color(TetrisPalette.color(kind)))
                    } else {
                        context.fill(path, with: .color(.white.opacity(0.06)))
                    }
                }
            }
            if let ghost = engine.ghost, !engine.isGameOver {
                for point in ghost.cells {
                    context.stroke(
                        Path(roundedRect: rect(point.x, point.y).insetBy(dx: 0.5, dy: 0.5), cornerRadius: 2),
                        with: .color(TetrisPalette.color(ghost.kind).opacity(0.7)),
                        lineWidth: 1
                    )
                }
            }
            if let piece = engine.current, !engine.isGameOver {
                for point in piece.cells {
                    context.fill(Path(roundedRect: rect(point.x, point.y), cornerRadius: 2), with: .color(TetrisPalette.color(piece.kind)))
                }
            }
        }
        .frame(width: width, height: height)
        .overlay { overlay }
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .accessibilityLabel("Tetris board")
    }

    @ViewBuilder
    private var overlay: some View {
        switch model.phase {
        case .playing:
            EmptyView()
        case .paused:
            banner("Paused", "P or Esc to resume")
        case .over:
            banner("Game over", "Return to restart")
        }
    }

    private func banner(_ title: String, _ hint: String) -> some View {
        VStack(spacing: 2) {
            Text(title).font(.system(size: 15, weight: .bold))
            Text(hint).font(.system(size: 10)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black.opacity(0.72))
    }

    private func panel(cell: CGFloat) -> some View {
        let mini = max(6, floor(cell * 0.65))
        let engine = model.engine
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                preview("HOLD", [engine.hold].compactMap { $0 }, slots: 1, mini: mini, dimmed: !engine.canHold)
                preview("NEXT", engine.upcoming(3), slots: 3, mini: mini, dimmed: false)
            }
            HStack(alignment: .top, spacing: 14) {
                stat("SCORE", engine.score)
                stat("BEST", model.best)
                stat("LEVEL", engine.level)
                stat("LINES", engine.lines)
            }
            Text("Z X rotate  C hold  Space drop")
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
        }
    }

    private func preview(_ title: String, _ kinds: [TetrisKind], slots: Int, mini: CGFloat, dimmed: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
            Canvas { context, _ in
                for (index, kind) in kinds.enumerated() {
                    let origin = CGFloat(index) * mini * 4.5
                    let cells = kind.cells(rotation: 0)
                    let minX = cells.map(\.x).min() ?? 0
                    let maxX = cells.map(\.x).max() ?? 0
                    let minY = cells.map(\.y).min() ?? 0
                    let maxY = cells.map(\.y).max() ?? 0
                    let dx = origin + (mini * 4 - CGFloat(maxX - minX + 1) * mini) / 2
                    let dy = (mini * 4 - CGFloat(maxY - minY + 1) * mini) / 2
                    for point in cells {
                        let rect = CGRect(x: dx + CGFloat(point.x - minX) * mini, y: dy + CGFloat(point.y - minY) * mini, width: mini - 1, height: mini - 1)
                        context.fill(Path(roundedRect: rect, cornerRadius: 1.5), with: .color(TetrisPalette.color(kind).opacity(dimmed ? 0.35 : 1)))
                    }
                }
            }
            .frame(width: mini * 4.5 * CGFloat(slots) - mini * 0.5, height: mini * 4)
        }
    }

    private func stat(_ title: String, _ value: Int) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
            Text("\(value)").font(.system(size: 15, weight: .bold, design: .rounded)).monospacedDigit()
        }
    }
}
