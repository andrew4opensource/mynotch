import AppKit
import Observation
import SwiftUI

@MainActor
@Observable
final class MinesweeperModel {
    private(set) var engine: MinesweeperEngine
    var flagMode = false

    private var accumulated: TimeInterval = 0
    private var runStart: Date?
    private var isVisible = false

    init() {
        engine = Self.makeEngine(.easy)
    }

    func restart(_ difficulty: MinesweeperDifficulty? = nil) {
        engine = Self.makeEngine(difficulty ?? engine.difficulty)
        accumulated = 0
        runStart = nil
    }

    func appear() {
        isVisible = true
        syncClock()
    }

    func disappear() {
        isVisible = false
        syncClock()
    }

    func elapsed(at date: Date) -> TimeInterval {
        accumulated + (runStart.map { date.timeIntervalSince($0) } ?? 0)
    }

    func best(for difficulty: MinesweeperDifficulty) -> TimeInterval? {
        let milliseconds = GameScores.int(GameID.minesweeper.rawValue, Self.bestKey(difficulty))
        return milliseconds > 0 ? TimeInterval(milliseconds) / 1000 : nil
    }

    func cellIndex(at point: CGPoint, cell: CGFloat) -> Int? {
        guard point.x >= 0, point.y >= 0, cell > 0 else { return nil }
        let column = Int(point.x / cell)
        let row = Int(point.y / cell)
        guard column < engine.columns, row < engine.rows else { return nil }
        return engine.cellIndex(column: column, row: row)
    }

    func primaryClick(_ index: Int) {
        if flagMode {
            engine.toggleFlag(index)
        } else {
            switch engine.cells[index].state {
            case .hidden: engine.reveal(index)
            case .revealed: engine.chord(index)
            case .flagged: break
            }
        }
        finishAction()
    }

    func secondaryClick(_ index: Int) {
        engine.toggleFlag(index)
        finishAction()
    }

    private static func makeEngine(_ difficulty: MinesweeperDifficulty) -> MinesweeperEngine {
        MinesweeperEngine(
            difficulty: difficulty,
            random: MinesweeperSplitMix64(seed: UInt64.random(in: 1...UInt64.max))
        )
    }

    private static func bestKey(_ difficulty: MinesweeperDifficulty) -> String {
        "best.\(difficulty.rawValue)"
    }

    private func finishAction() {
        syncClock()
        guard engine.status == .won else { return }
        let milliseconds = Int((accumulated * 1000).rounded())
        let key = Self.bestKey(engine.difficulty)
        let current = GameScores.int(GameID.minesweeper.rawValue, key)
        if current == 0 || milliseconds < current {
            GameScores.set(milliseconds, GameID.minesweeper.rawValue, key)
        }
    }

    private func syncClock() {
        let now = Date.now
        let shouldRun = isVisible && engine.status == .playing
        if shouldRun {
            if runStart == nil { runStart = now }
        } else if let start = runStart {
            accumulated += now.timeIntervalSince(start)
            runStart = nil
        }
    }
}

struct MinesweeperGameView: View {
    @State private var model = MinesweeperModel()

    var body: some View {
        HStack(spacing: 12) {
            GeometryReader { proxy in
                board(in: proxy.size)
            }
            sidebar
                .frame(width: 150)
        }
        .padding(.vertical, 6)
        .padding(.trailing, 10)
        .background(Color.black)
        .onAppear { model.appear() }
        .onDisappear { model.disappear() }
        .preferredColorScheme(.dark)
    }

    private func board(in size: CGSize) -> some View {
        let engine = model.engine
        let columns = CGFloat(engine.columns)
        let rows = CGFloat(engine.rows)
        let cell = max(1, min(18, floor(min(size.width / columns, size.height / rows))))
        return Canvas { context, _ in
            Self.draw(engine, cell: cell, in: &context)
        }
        .frame(width: cell * columns, height: cell * rows)
        .overlay(
            MinesweeperPointerCatcher(
                onPrimary: { point in
                    if let index = model.cellIndex(at: point, cell: cell) { model.primaryClick(index) }
                },
                onSecondary: { point in
                    if let index = model.cellIndex(at: point, cell: cell) { model.secondaryClick(index) }
                }
            )
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var sidebar: some View {
        let engine = model.engine
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("\(engine.minesLeft)", systemImage: "flag.fill")
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Spacer()
                TimelineView(.periodic(from: .now, by: 0.1)) { timeline in
                    Text(Self.format(model.elapsed(at: timeline.date)))
                        .font(.system(size: 13, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 8) {
                Button {
                    model.restart()
                } label: {
                    Image(systemName: faceSymbol(for: engine.status))
                        .font(.system(size: 16))
                }
                .buttonStyle(.plain)
                .help("New game")
                Spacer()
                Button {
                    model.flagMode.toggle()
                } label: {
                    Label("Flag", systemImage: "flag.fill")
                        .font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(.bordered)
                .tint(model.flagMode ? .orange : .secondary)
                .controlSize(.small)
            }
            Picker("Difficulty", selection: Binding(
                get: { model.engine.difficulty },
                set: { model.restart($0) }
            )) {
                ForEach(MinesweeperDifficulty.allCases) { difficulty in
                    Text(difficulty.title).tag(difficulty)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .controlSize(.small)
            Text("Best " + (model.best(for: engine.difficulty).map(Self.format) ?? "--:--.--"))
                .font(.system(size: 11))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }

    private func faceSymbol(for status: MinesweeperStatus) -> String {
        switch status {
        case .ready, .playing: "face.smiling"
        case .won: "face.smiling.inverse"
        case .lost: "face.dashed"
        }
    }

    private static func format(_ interval: TimeInterval) -> String {
        let hundredths = Int(interval * 100)
        return String(format: "%d:%02d.%02d", hundredths / 6000, (hundredths / 100) % 60, hundredths % 100)
    }

    private static func draw(_ engine: MinesweeperEngine, cell: CGFloat, in context: inout GraphicsContext) {
        let inset: CGFloat = 0.5
        let symbolSize = cell * 0.6
        let hiddenColor = Color(white: 0.24)
        let revealedColor = Color(white: 0.09)
        for index in engine.cells.indices {
            let value = engine.cells[index]
            let (column, row) = engine.coordinates(of: index)
            let rect = CGRect(
                x: CGFloat(column) * cell + inset,
                y: CGFloat(row) * cell + inset,
                width: cell - 2 * inset,
                height: cell - 2 * inset
            )
            let body = Path(roundedRect: rect, cornerRadius: 2)
            let center = CGPoint(x: rect.midX, y: rect.midY)
            switch value.state {
            case .hidden:
                context.fill(body, with: .color(hiddenColor))
            case .flagged:
                context.fill(body, with: .color(hiddenColor))
                if engine.isWrongFlag(index) {
                    context.draw(symbol("xmark", size: symbolSize, color: .red), at: center)
                } else {
                    context.draw(symbol("flag.fill", size: symbolSize, color: .orange), at: center)
                }
            case .revealed:
                let exploded = engine.explodedIndex == index
                context.fill(body, with: .color(exploded ? .red.opacity(0.85) : revealedColor))
                if value.hasMine {
                    let name = exploded ? "burst.fill" : "circle.fill"
                    context.draw(symbol(name, size: symbolSize, color: .white), at: center)
                } else if value.adjacentMines > 0 {
                    context.draw(number(value.adjacentMines, size: cell * 0.75), at: center)
                }
            }
        }
    }

    private static func symbol(_ name: String, size: CGFloat, color: Color) -> Text {
        Text(Image(systemName: name))
            .font(.system(size: size, weight: .bold))
            .foregroundStyle(color)
    }

    private static func number(_ value: Int, size: CGFloat) -> Text {
        Text("\(value)")
            .font(.system(size: size, weight: .heavy))
            .foregroundStyle(numberColor(value))
    }

    private static func numberColor(_ value: Int) -> Color {
        switch value {
        case 1: Color(red: 0.36, green: 0.62, blue: 1.0)
        case 2: Color(red: 0.35, green: 0.85, blue: 0.45)
        case 3: Color(red: 1.0, green: 0.36, blue: 0.36)
        case 4: Color(red: 0.62, green: 0.52, blue: 1.0)
        case 5: Color(red: 1.0, green: 0.42, blue: 0.72)
        case 6: Color(red: 0.25, green: 0.85, blue: 0.85)
        case 7: .white
        default: Color(white: 0.6)
        }
    }
}

private struct MinesweeperPointerCatcher: NSViewRepresentable {
    var onPrimary: (CGPoint) -> Void
    var onSecondary: (CGPoint) -> Void

    func makeNSView(context: Context) -> MinesweeperPointerNSView {
        let view = MinesweeperPointerNSView()
        view.onPrimary = onPrimary
        view.onSecondary = onSecondary
        return view
    }

    func updateNSView(_ view: MinesweeperPointerNSView, context: Context) {
        view.onPrimary = onPrimary
        view.onSecondary = onSecondary
    }
}

final class MinesweeperPointerNSView: NSView {
    var onPrimary: (CGPoint) -> Void = { _ in }
    var onSecondary: (CGPoint) -> Void = { _ in }

    override var isFlipped: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if event.modifierFlags.contains(.control) {
            onSecondary(point)
        } else {
            onPrimary(point)
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        onSecondary(convert(event.locationInWindow, from: nil))
    }
}
