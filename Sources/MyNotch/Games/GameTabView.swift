import SwiftUI

struct GameTabView: View {
    let games: [GameID]
    let holdOpen: (Bool) -> Void
    @State private var selected: GameID?

    var body: some View {
        Group {
            if let selected, games.contains(selected) {
                playing(selected)
            } else {
                picker
            }
        }
        .onChange(of: selected) { _, game in holdOpen(game != nil) }
        .onDisappear {
            selected = nil
            holdOpen(false)
        }
    }

    private var picker: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 5), spacing: 10) {
            ForEach(games) { game in
                Button { selected = game } label: {
                    HStack(spacing: 10) {
                        Image(systemName: game.symbol)
                            .font(.system(size: 22, weight: .semibold))
                            .frame(width: 30)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(game.title).font(.system(size: 13, weight: .semibold))
                            Text(game.subtitle).font(.system(size: 10)).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(game.title)
            }
        }
        .padding(.vertical, 14)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func playing(_ game: GameID) -> some View {
        ZStack(alignment: .topLeading) {
            gameView(game)
                .padding(.leading, 40)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Button { selected = nil } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 12, weight: .bold))
                    .frame(width: 28, height: 28)
                    .background(.white.opacity(0.1), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .padding(.top, 8)
            .help("Back to games")
            .accessibilityLabel("Back to games")
        }
    }

    @ViewBuilder private func gameView(_ game: GameID) -> some View {
        switch game {
        case .wordle: WordleGameView()
        case .spellingBee: SpellingBeeGameView()
        case .dino: DinoGameView()
        case .tetris: TetrisGameView()
        case .snake: SnakeGameView()
        case .flappy: FlappyGameView()
        case .game2048: Game2048View()
        case .minesweeper: MinesweeperGameView()
        case .pong: PongGameView()
        }
    }
}
