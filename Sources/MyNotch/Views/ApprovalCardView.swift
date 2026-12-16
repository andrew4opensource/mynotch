import SwiftUI

struct ApprovalCardView: View {
    @Bindable var card: ApprovalCardModel

    var body: some View {
        if let request = card.request, let geometry = card.geometry {
            content(request, geometry)
                .background(.black, in: shape(geometry))
                .environment(\.colorScheme, .dark)
                .ignoresSafeArea()
        }
    }

    private func shape(_ geometry: NotchGeometry) -> AnyShape {
        geometry.hasNotch
            ? AnyShape(NotchShape(topRadius: 14, bottomRadius: 26))
            : AnyShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private func content(_ request: ApprovalRequest, _ geometry: NotchGeometry) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Color.clear
                .frame(height: geometry.hasNotch ? geometry.closedFrame.height - 8 : 4)

            HStack(spacing: 6) {
                AgentIcon(agent: request.key.agent, size: 18)
                Image(systemName: "hand.raised.fill").foregroundStyle(.orange)
                Text("\(request.key.agent) wants to use \(request.tool)")
                    .fontWeight(.semibold)
                Spacer()
                Label(request.project, systemImage: "folder")
                    .foregroundStyle(.secondary)
                if card.waitingCount > 0 {
                    Label("\(card.waitingCount) more", systemImage: "square.stack")
                        .foregroundStyle(.secondary)
                }
            }
            .font(.system(size: 12))
            .lineLimit(1)

            ScrollView {
                Text(request.detail)
                    .font(.system(size: 11, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .padding(8)
            }
            .frame(maxHeight: .infinity)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
            .scrollIndicators(.visible)
            .id(request.id)

            HStack(spacing: 8) {
                Button(card.isExpanded ? "Show less" : "Show more") {
                    card.isExpanded.toggle()
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .font(.system(size: 11))
                Spacer()
                button("Deny", HotKeyCenter.deny, tint: .white.opacity(0.14)) {
                    card.decide(.deny)
                }
                button("Allow once", HotKeyCenter.allow, tint: .accentColor) {
                    card.decide(.allow)
                }
                .opacity(card.isArmed ? 1 : 0.5)
            }
        }
        .padding(.horizontal, 26)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func button(_ title: String, _ shortcut: HotKey, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title).fontWeight(.semibold)
                ShortcutLabel(hotKey: shortcut).opacity(0.6)
            }
            .font(.system(size: 12))
            .padding(.horizontal, 14)
            .frame(height: 26)
            .background(tint, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}
