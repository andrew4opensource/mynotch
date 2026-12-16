import SwiftUI

struct TeleprompterReadingView: View {
    nonisolated static let controlsHeight: CGFloat = 34

    let store: TeleprompterStore
    let panel: TeleprompterPanelModel
    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: panel.notchHeight)
            TimelineView(.animation(paused: store.playback.state != .playing && store.playback.state != .countingDown)) { context in
                ZStack {
                    text(at: context.date)
                        .opacity(store.playback.state == .countingDown ? 0.25 : 1)
                    if let remaining = store.playback.countdownRemaining(at: context.date) {
                        Text("\(remaining)")
                            .font(.system(size: 44, weight: .bold, design: .rounded))
                            .monospacedDigit()
                    }
                }
            }
            .frame(height: store.textSize.rowHeight * CGFloat(TeleprompterLayout.visibleRows))
            .clipped()
            controls
                .frame(height: Self.controlsHeight)
                .opacity(isHovered || store.playback.state == .paused ? 1 : 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(.black, in: shape)
        .contentShape(shape)
        .onHover { isHovered = $0 }
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
    }

    private var shape: AnyShape {
        panel.notchHeight > 0
            ? AnyShape(NotchShape(topRadius: 10, bottomRadius: 20))
            : AnyShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func text(at date: Date) -> some View {
        let lines = store.lines
        let rowHeight = store.textSize.rowHeight
        let clamped = min(store.playback.progress(at: date) * Double(lines.count), Double(max(lines.count - 1, 0)))
        let position = reduceMotion ? clamped.rounded() : clamped
        let reach = TeleprompterLayout.visibleRows / 2 + 1
        let first = max(Int(position) - reach, 0)
        let last = min(Int(position) + reach + 1, lines.count)
        return ZStack {
            ForEach(Array(first..<max(first, last)), id: \.self) { index in
                let distance = Double(index) - position
                Text(lines[index])
                    .font(Font(store.textSize.font))
                    .lineLimit(1)
                    .opacity(max(0.3, min(1, 1.2 - abs(distance) * 0.8)))
                    .frame(height: rowHeight)
                    .offset(y: CGFloat(distance) * rowHeight)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var controls: some View {
        HStack(spacing: 8) {
            button("backward.fill", "Back one line") { store.skip(lines: -1) }
            button(store.playback.isRunning ? "pause.fill" : "play.fill", store.playback.isRunning ? "Pause" : "Play") {
                store.togglePlayPause()
            }
            button("forward.fill", "Forward one line") { store.skip(lines: 1) }
            button("stop.fill", "Stop") { store.stop() }
            Spacer()
            button("minus", "Slower") { store.changeSpeed(by: -1) }
            Text("\(store.playback.wordsPerMinute) wpm")
                .font(.system(size: 11, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.secondary)
            button("plus", "Faster") { store.changeSpeed(by: 1) }
        }
        .padding(.horizontal, TeleprompterStore.textInset)
        .buttonStyle(.plain)
    }

    private func button(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .bold))
                .frame(width: 24, height: 24)
                .background(.white.opacity(0.12), in: Circle())
                .contentShape(Circle())
        }
        .help(label)
        .accessibilityLabel(label)
    }
}
