import SwiftUI

@MainActor
@Observable
final class Game2048Model {
    private(set) var engine: Game2048Engine<Game2048SplitMix64>
    private(set) var best: Int

    init() {
        let random = Game2048SplitMix64(seed: UInt64.random(in: 1...UInt64.max))
        let restored = GameScores.data("game2048", "board")
            .flatMap { try? JSONDecoder().decode(Game2048Snapshot.self, from: $0) }
        let game: Game2048Engine<Game2048SplitMix64>
        if let restored {
            game = Game2048Engine(snapshot: restored, random: random)
        } else {
            game = Game2048Engine(random: random)
        }
        engine = game
        best = max(GameScores.int("game2048", "best"), game.score)
    }

    func keyDown(_ key: GameKey) {
        switch key {
        case .left, .character("a"): slide(.left)
        case .right, .character("d"): slide(.right)
        case .up, .character("w"): slide(.up)
        case .down, .character("s"): slide(.down)
        default: break
        }
    }

    func newGame() {
        withAnimation(.easeInOut(duration: 0.2)) {
            engine.reset()
        }
        save()
    }

    private func slide(_ direction: Game2048Direction) {
        let moved = withAnimation(.spring(response: 0.22, dampingFraction: 0.86)) {
            engine.move(direction)
        }
        guard moved else { return }
        if engine.score > best {
            best = engine.score
            GameScores.set(best, "game2048", "best")
        }
        save()
    }

    private func save() {
        GameScores.set(try? JSONEncoder().encode(engine.snapshot), "game2048", "board")
    }
}

private enum Game2048Layout {
    static let cells = 4
    static let tile: CGFloat = 34
    static let gap: CGFloat = 4
    static let inset: CGFloat = 4
    static var side: CGFloat { inset * 2 + CGFloat(cells) * tile + CGFloat(cells - 1) * gap }

    static func origin(row: Int, column: Int) -> CGSize {
        CGSize(width: inset + CGFloat(column) * (tile + gap), height: inset + CGFloat(row) * (tile + gap))
    }
}

private func game2048Color(_ hex: UInt32) -> Color {
    Color(
        red: Double((hex >> 16) & 0xFF) / 255,
        green: Double((hex >> 8) & 0xFF) / 255,
        blue: Double(hex & 0xFF) / 255
    )
}

private func game2048Fill(_ value: Int) -> Color {
    switch value {
    case 2: game2048Color(0xEEE4DA)
    case 4: game2048Color(0xEDE0C8)
    case 8: game2048Color(0xF2B179)
    case 16: game2048Color(0xF59563)
    case 32: game2048Color(0xF67C5F)
    case 64: game2048Color(0xF65E3B)
    case 128: game2048Color(0xEDCF72)
    case 256: game2048Color(0xEDCC61)
    case 512: game2048Color(0xEDC850)
    case 1024: game2048Color(0xEDC53F)
    case 2048: game2048Color(0xEDC22E)
    default: game2048Color(0x3C3A32)
    }
}

private func game2048Ink(_ value: Int) -> Color {
    value <= 4 ? game2048Color(0x776E65) : game2048Color(0xF9F6F2)
}

struct Game2048View: View {
    @State private var model = Game2048Model()

    var body: some View {
        HStack(spacing: 24) {
            board
                .frame(maxWidth: .infinity)
            panel
                .frame(width: 184)
        }
        .padding(.vertical, 5)
        .padding(.trailing, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
        .background(
            GameKeyCatcher(
                onKeyDown: { key, _ in model.keyDown(key) }
            )
        )
        .preferredColorScheme(.dark)
    }

    private var board: some View {
        let engine = model.engine
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 8)
                .fill(game2048Color(0x1C1C1E))
            ForEach(0..<Game2048Layout.cells * Game2048Layout.cells, id: \.self) { index in
                RoundedRectangle(cornerRadius: 5)
                    .fill(game2048Color(0x2C2C2E))
                    .frame(width: Game2048Layout.tile, height: Game2048Layout.tile)
                    .offset(Game2048Layout.origin(row: index / Game2048Layout.cells, column: index % Game2048Layout.cells))
            }
            ForEach(engine.tiles) { tile in
                Game2048TileView(tile: tile)
                    .offset(Game2048Layout.origin(row: tile.row, column: tile.column))
            }
        }
        .frame(width: Game2048Layout.side, height: Game2048Layout.side)
    }

    private var panel: some View {
        let engine = model.engine
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                scoreBadge("SCORE", engine.score)
                scoreBadge("BEST", model.best)
            }
            Button {
                model.newGame()
            } label: {
                Text("New game")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(game2048Color(0x8F7A66))
            Text(status(for: engine))
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(engine.isOver ? game2048Color(0xF65E3B) : Color.white.opacity(0.6))
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func status(for engine: Game2048Engine<Game2048SplitMix64>) -> String {
        if engine.isOver { return "Game over" }
        if engine.hasReachedGoal { return "You win! Keep going" }
        return "Arrows or WASD to slide"
    }

    private func scoreBadge(_ title: String, _ value: Int) -> some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(Color.white.opacity(0.55))
            Text("\(value)")
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .contentTransition(.numericText(value: Double(value)))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.08)))
    }
}

private struct Game2048TileView: View {
    let tile: Game2048Tile

    private var fontSize: CGFloat {
        switch String(tile.value).count {
        case 1, 2: 16
        case 3: 13
        default: 10
        }
    }

    var body: some View {
        RoundedRectangle(cornerRadius: 5)
            .fill(game2048Fill(tile.value))
            .frame(width: Game2048Layout.tile, height: Game2048Layout.tile)
            .overlay {
                Text("\(tile.value)")
                    .font(.system(size: fontSize, weight: .heavy, design: .rounded))
                    .foregroundStyle(game2048Ink(tile.value))
                    .minimumScaleFactor(0.4)
                    .lineLimit(1)
                    .padding(3)
            }
            .keyframeAnimator(initialValue: 1.0, trigger: tile.value) { content, scale in
                content.scaleEffect(scale)
            } keyframes: { _ in
                KeyframeTrack {
                    CubicKeyframe(1.14, duration: 0.12)
                    SpringKeyframe(1.0, duration: 0.25)
                }
            }
            .transition(.scale(scale: 0.4).combined(with: .opacity))
    }
}
