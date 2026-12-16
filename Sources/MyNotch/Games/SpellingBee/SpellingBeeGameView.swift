import SwiftUI

struct SpellingBeeGameView: View {
    @State private var model = SpellingBeeModel()

    var body: some View {
        Group {
            switch model.phase {
            case .loading:
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failed:
                Text("Word list unavailable")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .ready:
                board
            }
        }
        .background(GameKeyCatcher(onKeyDown: handle))
        .task { await model.start() }
    }

    private func handle(_ key: GameKey, isRepeat: Bool) {
        switch key {
        case .character(let letter): model.type(letter)
        case .delete: model.deleteLast()
        case .returnKey: if !isRepeat { model.submit() }
        case .space: if !isRepeat { model.shuffle() }
        default: break
        }
    }

    private var board: some View {
        HStack(spacing: 18) {
            Honeycomb(model: model)
                .frame(width: 126)
            controls
                .frame(width: 270)
            progress
                .frame(maxWidth: .infinity)
        }
        .padding(.vertical, 10)
        .padding(.trailing, 6)
    }

    private var controls: some View {
        VStack(spacing: 6) {
            wordDisplay
                .frame(height: 38)
            feedbackLine
                .frame(height: 16)
            HStack(spacing: 6) {
                ActionPill(title: "Delete", symbol: "delete.left") { model.deleteLast() }
                ActionPill(title: "Shuffle", symbol: "shuffle") { model.shuffle() }
                ActionPill(title: "Enter", symbol: "return", prominent: true) { model.submit() }
            }
            HStack(spacing: 6) {
                SmallPill(title: "Daily", symbol: "calendar", active: model.isDaily) { model.showDaily() }
                SmallPill(title: "New puzzle", symbol: "dice", active: !model.isDaily) { model.newRandomPuzzle() }
            }
            .padding(.top, 2)
        }
    }

    private var wordDisplay: some View {
        let center = model.puzzle?.center
        return ZStack {
            if model.input.isEmpty {
                Text("Type or tap letters")
                    .font(.system(size: 13))
                    .foregroundStyle(.tertiary)
            } else {
                HStack(spacing: 0) {
                    ForEach(Array(model.input.enumerated()), id: \.offset) { _, letter in
                        Text(String(letter).uppercased())
                            .foregroundStyle(letter == center ? Color.yellow : .white)
                    }
                }
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .minimumScaleFactor(0.5)
                .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var feedbackLine: some View {
        Text(model.feedback?.text ?? " ")
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(feedbackColor)
            .contentTransition(.opacity)
            .animation(.easeOut(duration: 0.15), value: model.feedback)
    }

    private var feedbackColor: Color {
        switch model.feedback?.tone {
        case .good: .white
        case .pangram: .yellow
        case .bad: .white.opacity(0.55)
        case nil: .clear
        }
    }

    private var progress: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(model.rank.name)
                    .font(.system(size: 14, weight: .bold))
                Spacer(minLength: 8)
                Text("\(model.score) pts")
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            RankBar(progress: model.rankProgress)
            Text(summary)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            ScrollView(.vertical) {
                FlowLayout(spacing: 5) {
                    ForEach(model.found, id: \.self) { word in
                        foundChip(word)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.never)
        }
    }

    private var summary: String {
        let words = model.found.count == 1 ? "1 word" : "\(model.found.count) words"
        return "\(words) of \(model.validCount)  ·  \(model.pangramCount) pangram\(model.pangramCount == 1 ? "" : "s")"
    }

    private func foundChip(_ word: String) -> some View {
        let isPangram = model.puzzle.map { SpellingBeeScoring.isPangram(word, puzzle: $0) } ?? false
        return Text(word)
            .font(.system(size: 11, weight: isPangram ? .bold : .medium))
            .foregroundStyle(isPangram ? Color.yellow : .white)
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(isPangram ? Color.yellow.opacity(0.18) : .white.opacity(0.1), in: Capsule())
    }
}

private struct Honeycomb: View {
    let model: SpellingBeeModel

    private let radius: CGFloat = 22
    private let gap: CGFloat = 3

    var body: some View {
        let step = radius * 3.0.squareRoot() + gap
        GeometryReader { proxy in
            let origin = CGPoint(x: proxy.size.width / 2, y: proxy.size.height / 2)
            ZStack {
                if let puzzle = model.puzzle {
                    cell(puzzle.center, isCenter: true)
                        .position(origin)
                    ForEach(Array(model.outerOrder.enumerated()), id: \.element) { index, letter in
                        let angle = Double(index) * .pi / 3 - .pi / 2 + .pi / 6
                        cell(letter, isCenter: false)
                            .position(x: origin.x + step * cos(angle), y: origin.y + step * sin(angle))
                    }
                }
            }
            .animation(.snappy(duration: 0.25), value: model.outerOrder)
        }
    }

    private func cell(_ letter: Character, isCenter: Bool) -> some View {
        Button { model.type(letter) } label: {
            ZStack {
                HexagonShape()
                    .fill(isCenter ? Color.yellow : .white.opacity(0.14))
                Text(String(letter).uppercased())
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(isCenter ? Color.black : .white)
            }
            .frame(width: radius * 3.0.squareRoot(), height: radius * 2)
            .contentShape(HexagonShape())
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityLabel(String(letter).uppercased())
    }
}

private struct HexagonShape: Shape {
    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.height / 2, rect.width / 3.0.squareRoot())
        var path = Path()
        for index in 0..<6 {
            let angle = Double(index) * .pi / 3 - .pi / 2
            let point = CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
            index == 0 ? path.move(to: point) : path.addLine(to: point)
        }
        path.closeSubpath()
        return path.strokedPath(StrokeStyle(lineWidth: 3, lineJoin: .round)).union(path)
    }
}

private struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}

private struct ActionPill: View {
    let title: String
    let symbol: String
    var prominent = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 11, weight: .semibold))
                Text(title).font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(prominent ? Color.black : .white)
            .frame(maxWidth: .infinity)
            .frame(height: 28)
            .background(prominent ? Color.yellow : .white.opacity(0.12), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(PressScaleStyle())
    }
}

private struct SmallPill: View {
    let title: String
    let symbol: String
    let active: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 9, weight: .semibold))
                Text(title).font(.system(size: 10, weight: .medium))
            }
            .foregroundStyle(active ? Color.white : .white.opacity(0.55))
            .padding(.horizontal, 9)
            .frame(height: 20)
            .background(.white.opacity(active ? 0.14 : 0.06), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(PressScaleStyle())
    }
}

private struct RankBar: View {
    let progress: Double

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.12))
                Capsule().fill(Color.yellow)
                    .frame(width: max(5, proxy.size.width * progress))
                    .animation(.easeOut(duration: 0.25), value: progress)
            }
        }
        .frame(height: 5)
    }
}

private struct FlowLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(width: proposal.width ?? .infinity, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let layout = arrange(width: bounds.width, subviews: subviews)
        for (subview, origin) in zip(subviews, layout.origins) {
            subview.place(at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y), proposal: .unspecified)
        }
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> (size: CGSize, origins: [CGPoint]) {
        var origins: [CGPoint] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var maxX: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            origins.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            maxX = max(maxX, x - spacing)
        }
        return (CGSize(width: maxX, height: y + rowHeight), origins)
    }
}
