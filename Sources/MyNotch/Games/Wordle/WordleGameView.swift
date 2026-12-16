import SwiftUI

private enum WordlePalette {
    static let correct = Color(red: 0.29, green: 0.60, blue: 0.33)
    static let present = Color(red: 0.76, green: 0.62, blue: 0.18)
    static let absent = Color.white.opacity(0.14)
    static let empty = Color.white.opacity(0.06)

    static func fill(_ state: WordleLetterState?) -> Color {
        switch state {
        case .correct: correct
        case .present: present
        case .absent: absent
        case nil: empty
        }
    }
}

private struct ShakeEffect: GeometryEffect {
    var animatableData: CGFloat

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: 5 * sin(animatableData * .pi * 4), y: 0))
    }
}

struct WordleGameView: View {
    @State private var model = WordleModel()
    @State private var shake: CGFloat = 0

    var body: some View {
        HStack(alignment: .center, spacing: 22) {
            grid
            keyboard
            sidePanel
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(GameKeyCatcher(onKeyDown: { key, isRepeat in
            guard !isRepeat else { return }
            model.press(key)
        }))
        .onAppear { model.loadSystemWordsIfNeeded() }
        .onChange(of: model.shakeCount) {
            withAnimation(.linear(duration: 0.4)) { shake += 1 }
        }
        .animation(.easeOut(duration: 0.25), value: model.game.guesses)
    }

    private var grid: some View {
        VStack(spacing: 3) {
            ForEach(0..<WordleGame.maxGuesses, id: \.self) { row in
                HStack(spacing: 3) {
                    ForEach(0..<WordleGame.length, id: \.self) { column in
                        tile(row: row, column: column)
                    }
                }
                .modifier(ShakeEffect(animatableData: row == model.game.guesses.count ? shake : 0))
            }
        }
    }

    private func tile(row: Int, column: Int) -> some View {
        let game = model.game
        var letter: Character?
        var state: WordleLetterState?
        var typing = false
        if row < game.guesses.count {
            letter = Array(game.guesses[row])[column]
            state = game.scores(forRow: row)[column]
        } else if row == game.guesses.count, column < game.current.count {
            letter = Array(game.current)[column]
            typing = true
        }
        return ZStack {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(WordlePalette.fill(state))
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .strokeBorder(.white.opacity(typing ? 0.55 : 0.0), lineWidth: 1)
            if let letter {
                Text(String(letter).uppercased())
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: 21, height: 21)
        .scaleEffect(typing ? 1.06 : 1)
        .animation(.spring(duration: 0.15), value: typing)
    }

    private static let rows = ["qwertyuiop", "asdfghjkl", "zxcvbnm"]

    private var keyboard: some View {
        let states = model.keyboardStates
        return VStack(spacing: 4) {
            ForEach(Array(Self.rows.enumerated()), id: \.offset) { index, row in
                HStack(spacing: 4) {
                    if index == 2 {
                        actionKey(symbol: "return", width: 50) { model.press(.returnKey) }
                    }
                    ForEach(Array(row), id: \.self) { letter in
                        letterKey(letter, state: states[letter])
                    }
                    if index == 2 {
                        actionKey(symbol: "delete.left", width: 50) { model.press(.delete) }
                    }
                }
            }
        }
    }

    private func letterKey(_ letter: Character, state: WordleLetterState?) -> some View {
        Button { model.press(.character(letter)) } label: {
            Text(String(letter).uppercased())
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(state == .absent ? .white.opacity(0.35) : .white)
                .frame(width: 34, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(state.map { WordlePalette.fill($0) } ?? Color.white.opacity(0.18))
                )
        }
        .buttonStyle(.plain)
    }

    private func actionKey(symbol: String, width: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: width, height: 28)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(.white.opacity(0.1)))
        }
        .buttonStyle(.plain)
    }

    private var sidePanel: some View {
        VStack(alignment: .leading, spacing: 7) {
            statusLine
            statsRow
            distribution
            buttons
        }
        .frame(width: 190, alignment: .leading)
    }

    private var statusLine: some View {
        Group {
            if let message = model.message {
                Text(message)
            } else if model.game.status == .lost {
                Text("The word was \(model.game.answer.uppercased())")
            } else if model.game.status == .won {
                Text("Solved in \(model.game.guesses.count)")
            } else {
                Text(model.game.mode == .daily ? "Daily puzzle" : "Random puzzle")
                    .foregroundStyle(.white.opacity(0.5))
            }
        }
        .font(.system(size: 12, weight: .semibold, design: .rounded))
        .foregroundStyle(.white)
        .lineLimit(1)
        .frame(height: 16, alignment: .leading)
    }

    private var statsRow: some View {
        HStack(spacing: 14) {
            stat("Played", model.stats.played)
            stat("Win %", model.stats.winPercent)
            stat("Streak", model.currentStreak)
            stat("Best", model.stats.maxStreak)
        }
    }

    private func stat(_ title: String, _ value: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(value)")
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
            Text(title)
                .font(.system(size: 8, weight: .medium))
                .foregroundStyle(.white.opacity(0.45))
        }
    }

    private var distribution: some View {
        let counts = model.stats.distribution
        let peak = max(counts.max() ?? 1, 1)
        let highlight = model.game.status == .won && model.game.mode == .daily ? model.game.guesses.count - 1 : -1
        return HStack(alignment: .bottom, spacing: 5) {
            ForEach(counts.indices, id: \.self) { index in
                VStack(spacing: 2) {
                    Text("\(counts[index])")
                        .font(.system(size: 8, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.55))
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(index == highlight ? WordlePalette.correct : Color.white.opacity(0.25))
                        .frame(width: 20, height: max(3, 22 * CGFloat(counts[index]) / CGFloat(peak)))
                    Text("\(index + 1)")
                        .font(.system(size: 8, weight: .medium))
                        .foregroundStyle(.white.opacity(0.45))
                }
            }
        }
        .frame(height: 46, alignment: .bottom)
    }

    private var buttons: some View {
        HStack(spacing: 6) {
            pill("New random", symbol: "arrow.triangle.2.circlepath") { model.startRandom() }
            if model.game.mode == .random {
                pill("Daily", symbol: "calendar") { model.returnToDaily() }
            }
        }
    }

    private func pill(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 9, weight: .semibold))
                Text(title).font(.system(size: 10, weight: .semibold, design: .rounded))
            }
            .foregroundStyle(.white.opacity(0.9))
            .padding(.horizontal, 9)
            .frame(height: 22)
            .background(Capsule().fill(.white.opacity(0.12)))
        }
        .buttonStyle(.plain)
    }
}
