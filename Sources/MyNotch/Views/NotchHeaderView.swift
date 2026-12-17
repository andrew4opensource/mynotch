import SwiftUI

struct NotchHeaderView: View {
    let model: NotchModel

    var body: some View {
        HStack(spacing: 6) {
            ForEach(model.settings.visibleTabs) { tab in
                Button {
                    model.tab = tab
                } label: {
                    Image(systemName: tab.symbol)
                        .frame(width: 38, height: 26)
                        .background(.white.opacity(model.tab == tab ? 0.14 : 0), in: Capsule())
                        .contentShape(Capsule())
                }
                .foregroundStyle(model.tab == tab ? .primary : .secondary)
                .help(tab.title)
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(model.tab == tab ? .isSelected : [])
            }

            Spacer()

            if let status = model.battery.status {
                Label("\(status.percentage)%", systemImage: status.symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 10)
                    .frame(height: 26)
                    .background(.white.opacity(0.1), in: Capsule())
            }
            circleButton("gearshape.fill", "Settings") {
                model.send(.closeButton)
                model.openSettings()
            }
            circleButton("xmark", "Close") {
                model.send(.closeButton)
            }
        }
        .buttonStyle(.plain)
    }

    private func circleButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .bold))
                .frame(width: 26, height: 26)
                .background(.white.opacity(0.1), in: Circle())
                .contentShape(Circle())
        }
        .help(label)
        .accessibilityLabel(label)
    }
}
