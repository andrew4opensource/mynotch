import SwiftUI

extension AgentState {
    var color: Color {
        switch self {
        case .needsApproval, .waiting: .orange
        case .working: .green
        case .idle: Color(white: 0.45)
        }
    }

    var label: String {
        switch self {
        case .needsApproval: "Needs approval"
        case .waiting: "Waiting for you"
        case .working: "Working"
        case .idle: "Idle"
        }
    }

    var symbol: String {
        switch self {
        case .needsApproval, .waiting: "hand.raised.fill"
        case .working: "sparkles"
        case .idle: "moon.zzz.fill"
        }
    }
}

struct AgentsTabView: View {
    let store: AgentStore
    let usage: [UsageStore]
    let open: (AgentSession) -> Void

    var body: some View {
        HStack(spacing: 12) {
            sessions
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
                .padding(.vertical, 14)
            AgentUsageView(stores: usage)
                .frame(width: 240)
        }
    }

    @ViewBuilder private var sessions: some View {
        if store.activeSessions.isEmpty {
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    ForEach(AgentIntegration.allCases) { integration in
                        AgentIcon(agent: integration.name, size: 26)
                    }
                }
                Text("No agents working")
                if store.sessions.isEmpty {
                    Text("Connect your agents in Settings \(Image(systemName: "arrow.right")) Agents")
                        .font(.system(size: 11))
                }
            }
            .font(.system(size: 12))
            .foregroundStyle(Color(white: 0.56))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(store.activeSessions) { session in
                        row(session)
                    }
                }
                .padding(.vertical, 10)
            }
        }
    }

    private func row(_ session: AgentSession) -> some View {
        Button {
            open(session)
        } label: {
            HStack(spacing: 10) {
                Circle()
                    .fill(session.state.color)
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)
                Text(session.project)
                    .fontWeight(.semibold)
                    .frame(width: 180, alignment: .leading)
                Text(session.state.label)
                    .foregroundStyle(session.state.color)
                    .frame(width: 110, alignment: .leading)
                Text(session.action)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                AgentIcon(agent: session.key.agent, size: 16)
                Text(session.key.agent)
                    .foregroundStyle(.tertiary)
                Image(systemName: "arrow.up.forward")
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .font(.system(size: 12))
            .lineLimit(1)
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
            .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .help(session.cwd)
    }
}

private struct AgentUsageView: View {
    let stores: [UsageStore]
    @AppStorage("usageAgent") private var selected = AgentIntegration.claudeCode
    @State private var available: [UsageStore] = []

    var body: some View {
        Group {
            if let usage = available.first(where: { $0.integration == selected }) ?? available.first {
                UsageMetersView(usage: usage, choices: available.map(\.integration)) { selected = $0 }
                    .id(usage.integration)
            } else {
                Text("Plan usage appears here once Claude Code, Codex or Antigravity's command line tool is installed.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxHeight: .infinity)
        .onAppear { available = stores.filter { UsageCLI.path($0.integration) != nil } }
    }
}

private struct UsageMetersView: View {
    let usage: UsageStore
    let choices: [AgentIntegration]
    let choose: (AgentIntegration) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                if choices.count > 1 {
                    ForEach(choices) { choice in
                        Button { choose(choice) } label: {
                            AgentIcon(agent: choice.name, size: 16)
                                .padding(3)
                                .background(.white.opacity(choice == usage.integration ? 0.2 : 0), in: RoundedRectangle(cornerRadius: 6))
                                .opacity(choice == usage.integration ? 1 : 0.5)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("\(choice.name) usage")
                        .accessibilityLabel("\(choice.name) usage")
                        .accessibilityAddTraits(choice == usage.integration ? .isSelected : [])
                    }
                } else {
                    AgentIcon(agent: usage.integration.name, size: 14)
                }
                Text(usage.integration.name)
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                if usage.isLoading {
                    ProgressView()
                        .controlSize(.mini)
                        .accessibilityLabel("Checking usage")
                } else {
                    Button {
                        Task { await usage.refresh() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11, weight: .semibold))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(usage.updatedAt.map { "Checked at \($0.formatted(date: .omitted, time: .shortened))" } ?? "Check usage")
                    .accessibilityLabel("Check usage again")
                }
            }
            ForEach(usage.windows.prefix(4)) { window in
                meter(window)
            }
            if let problem = usage.problem {
                Text(problem)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }
        }
        .padding(.top, 8)
        .frame(maxHeight: .infinity, alignment: .top)
        .task {
            while !Task.isCancelled {
                await usage.refreshIfStale()
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }

    // Drawn by hand because ProgressView turns grey in a panel that is not the key window.
    private func meter(_ window: UsageWindow) -> some View {
        let color: Color = window.percentUsed >= 90 ? .red : window.percentUsed >= 70 ? .orange : .green
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Text(window.title)
                    .font(.system(size: 11, weight: .medium))
                if let resets = window.resets {
                    Text("resets \(resets)")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                Text("\(Int(window.percentUsed.rounded()))%")
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()
                    .layoutPriority(1)
            }
            .lineLimit(1)
            GeometryReader { proxy in
                Capsule()
                    .fill(color)
                    .frame(width: proxy.size.width * min(window.percentUsed, 100) / 100)
            }
            .frame(height: 5)
            .background(.white.opacity(0.12), in: Capsule())
        }
        .help(window.resets.map { "Resets \($0)" } ?? window.title)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(window.title): \(Int(window.percentUsed.rounded())) percent used")
    }
}

struct ClosedAgentStatusView: View {
    let agent: String
    let state: AgentState
    let sessionCount: Int
    let notchWidth: CGFloat?

    var body: some View {
        HStack(spacing: 0) {
            AgentIcon(agent: agent, size: 18)
                .frame(width: NotchGeometry.wingWidth)
            if let notchWidth {
                Color.clear.frame(width: notchWidth)
            } else {
                Text(state.label)
                    .frame(maxWidth: .infinity)
            }
            HStack(spacing: 3) {
                Image(systemName: state.symbol)
                    .symbolEffect(.pulse, isActive: state == .working)
                Text("\(sessionCount)")
            }
            .frame(width: NotchGeometry.wingWidth)
        }
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(state.color)
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(state.label), \(sessionCount) agent sessions")
    }
}
