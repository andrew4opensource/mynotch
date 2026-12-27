import Foundation
import Observation

@MainActor
@Observable
final class AgentStore {
    typealias Reply = (ApprovalDecision?) -> Void

    private(set) var sessions: [AgentSession] = []
    private(set) var approvals: [ApprovalRequest] = []

    @ObservationIgnored var onApprovalsChange: () -> Void = {}
    @ObservationIgnored private var replies: [UUID: Reply] = [:]
    @ObservationIgnored private let now: () -> Date

    init(now: @escaping () -> Date = Date.init) {
        self.now = now
    }

    var currentApproval: ApprovalRequest? { approvals.first }

    var activeSessions: [AgentSession] {
        sessions.filter { $0.state != .idle }.sorted { ($0.state, $0.updatedAt) > ($1.state, $1.updatedAt) }
    }

    var busiestState: AgentState {
        sessions.map(\.state).max() ?? .idle
    }

    func apply(_ event: AgentEvent) {
        switch event.kind {
        case .started:
            update(event.key, event.cwd, event.host) { $0.state = .idle; $0.action = "" }
        case let .working(action):
            // A new prompt means the user has already dealt with anything still pending in the main thread.
            if action == Self.thinking, !event.isSubagent {
                release { $0.key == event.key && !$0.isSubagent }
            }
            update(event.key, event.cwd, event.host) { $0.state = .working; $0.action = action }
        case let .toolFinished(fingerprint):
            release(first: true) { $0.key == event.key && $0.fingerprint == fingerprint }
            update(event.key, event.cwd, event.host) { $0.state = .working; $0.action = Self.thinking }
        case let .waiting(action):
            update(event.key, event.cwd, event.host) { $0.state = .waiting; $0.action = action }
        case .turnEnded:
            if !event.isSubagent {
                release { $0.key == event.key && !$0.isSubagent }
            }
            update(event.key, event.cwd, event.host) { $0.state = .idle; $0.action = "" }
        case .ended:
            release { $0.key == event.key }
            sessions.removeAll { $0.key == event.key }
        }
    }

    func request(_ approval: ApprovalRequest, reply: @escaping Reply) {
        replies[approval.id] = reply
        approvals.append(approval)
        update(approval.key, approval.cwd, approval.host) { _ in }
        onApprovalsChange()
    }

    func decide(_ id: UUID, _ decision: ApprovalDecision) {
        finish(id, decision)
    }

    // The agent stopped waiting, usually because the user answered in its own prompt.
    func abandon(_ id: UUID) {
        finish(id, nil)
    }

    func releaseAll() {
        release { _ in true }
    }

    func removeSessions(where isDead: (AgentSession) -> Bool) {
        for session in sessions where isDead(session) {
            apply(AgentEvent(key: session.key, cwd: session.cwd, host: session.host, kind: .ended))
        }
    }

    nonisolated static let thinking = "Thinking"

    private func release(first: Bool = false, where matches: (ApprovalRequest) -> Bool) {
        let matching = approvals.filter(matches)
        for approval in first ? Array(matching.prefix(1)) : matching {
            finish(approval.id, nil)
        }
    }

    private func finish(_ id: UUID, _ decision: ApprovalDecision?) {
        guard let index = approvals.firstIndex(where: { $0.id == id }) else { return }
        let approval = approvals.remove(at: index)
        replies.removeValue(forKey: id)?(decision)
        update(approval.key, approval.cwd, approval.host) {
            $0.state = .working
            $0.action = Self.thinking
        }
        onApprovalsChange()
    }

    private func update(_ key: AgentSessionKey, _ cwd: String, _ host: AgentHost, _ change: (inout AgentSession) -> Void) {
        let index = sessions.firstIndex { $0.key == key } ?? {
            sessions.append(AgentSession(key: key, cwd: cwd, updatedAt: now()))
            return sessions.count - 1
        }()
        var session = sessions[index]
        if !cwd.isEmpty, session.cwd.isEmpty { session.cwd = cwd }
        if host != AgentHost() { session.host = host }
        change(&session)
        if let pending = approvals.first(where: { $0.key == key }) {
            session.state = .needsApproval
            session.action = pending.summary
        }
        session.updatedAt = now()
        sessions[index] = session
    }
}
