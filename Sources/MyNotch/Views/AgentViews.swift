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
    let usage: ClaudeUsageStore
    let open: (AgentSession) -> Void

    var body: some View {
        HStack(spacing: 12) {
            sessions
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
                .padding(.vertical, 14)
            ClaudeUsageView(usage: usage)
                .frame(width: 240)
        }
    }

    @ViewBuilder private var sessions: some View {
        if store.sessions.isEmpty {
            VStack(spacing: 8) {
                AgentIcon(agent: ClaudeCodeAdapter.agent, size: 34)
                Text("No active agent sessions")
                Text("Install the Claude Code hooks in Settings \(Image(systemName: "arrow.right")) Agents")
                    .font(.system(size: 11))
            }
            .font(.system(size: 12))
            .foregroundStyle(Color(white: 0.56))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(store.orderedSessions) { session in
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

private struct ClaudeUsageView: View {
    let usage: ClaudeUsageStore

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 6) {
                AgentIcon(agent: ClaudeCodeAdapter.agent, size: 14)
                Text("Plan usage")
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
            ForEach(usage.windows.prefix(3)) { window in
                meter(window)
            }
            if let problem = usage.problem {
                Text(problem)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }
        }
        .frame(maxHeight: .infinity)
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
