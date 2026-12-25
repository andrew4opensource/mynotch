import Foundation

@MainActor
final class AgentService {
    private let store: AgentStore
    private let server: AgentServer
    private let approvalsEnabled: () -> Bool
    private var pruneTask: Task<Void, Never>?

    init(store: AgentStore, server: AgentServer = AgentServer(), approvalsEnabled: @escaping () -> Bool) {
        self.store = store
        self.server = server
        self.approvalsEnabled = approvalsEnabled
    }

    func start() throws {
        try server.start { [weak self] request, connection in
            guard let self else { return connection.respond() }
            handle(request, connection)
        }
        pruneTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                self?.store.removeSessions { Self.isOver($0) }
            }
        }
    }

    static let forgetIdleAfter: TimeInterval = 30 * 60

    static func isOver(_ session: AgentSession, now: Date = .now) -> Bool {
        if let pid = session.host.pid, pid > 1, kill(pid, 0) != 0, errno == ESRCH { return true }
        guard let integration = AgentIntegration(agent: session.key.agent), !integration.reportsEveryEnd else { return false }
        return session.state == .idle && now.timeIntervalSince(session.updatedAt) > forgetIdleAfter
    }

    func stop() {
        pruneTask?.cancel()
        store.releaseAll()
        server.stop()
    }

    private func handle(_ request: HTTPRequest, _ connection: AgentConnection) {
        guard request.method == "POST" else { return connection.respond(status: 405) }
        switch request.path {
        case "/v1/claude-code", "/v1/codex":
            let integration: AgentIntegration = request.path == "/v1/codex" ? .codex : .claudeCode
            switch ClaudeCodeAdapter.parse(request.body, host: request.host, agent: integration.name) {
            case let .event(event):
                store.apply(event)
                connection.respond()
            case let .approval(approval):
                ask(approval, connection, encode: ClaudeCodeAdapter.reply)
            case nil:
                connection.respond()
            }
        case "/v1/antigravity":
            if let event = AntigravityAdapter.parse(request.body, host: request.host) { store.apply(event) }
            connection.respond()
        case "/v1/gemini-cli":
            if let event = GeminiAdapter.parse(request.body, host: request.host) { store.apply(event) }
            connection.respond()
        case "/v1/events":
            guard let event = GenericAgentAdapter.parseEvent(request.body, host: request.host) else {
                return connection.respond(status: 400)
            }
            store.apply(event)
            connection.respond()
        case "/v1/approvals":
            guard let approval = GenericAgentAdapter.parseApproval(request.body, host: request.host) else {
                return connection.respond(status: 400)
            }
            ask(approval, connection, encode: GenericAgentAdapter.reply)
        default:
            connection.respond(status: 404)
        }
    }

    private func ask(
        _ approval: ApprovalRequest,
        _ connection: AgentConnection,
        encode: @escaping (ApprovalDecision?) -> Data
    ) {
        guard approvalsEnabled() else {
            leaveToAgent(approval)
            return connection.respond()
        }
        store.request(approval) { decision in connection.respond(encode(decision)) }
        connection.whenPeerCloses { [weak self] in
            self?.store.abandon(approval.id)
            // Codex shows its own prompt only after the hook gives up, so the user is still needed.
            if approval.key.agent == AgentIntegration.codex.name { self?.leaveToAgent(approval) }
        }
    }

    private func leaveToAgent(_ approval: ApprovalRequest) {
        store.apply(AgentEvent(
            key: approval.key, cwd: approval.cwd, host: approval.host,
            kind: .waiting(action: approval.summary)
        ))
    }
}
