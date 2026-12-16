import Foundation
import Testing
@testable import MyNotch

@MainActor
struct AgentStoreTests {
    private let store = AgentStore()
    private let key = AgentSessionKey(agent: ClaudeCodeAdapter.agent, id: "s1")

    private func event(_ kind: AgentEvent.Kind, id: String = "s1", isSubagent: Bool = false) -> AgentEvent {
        AgentEvent(
            key: AgentSessionKey(agent: ClaudeCodeAdapter.agent, id: id),
            cwd: "/work/\(id)",
            host: AgentHost(),
            kind: kind,
            isSubagent: isSubagent
        )
    }

    private func approval(_ fingerprint: String = "Bash ls", isSubagent: Bool = false) -> ApprovalRequest {
        ApprovalRequest(
            key: key, cwd: "/work/s1", host: AgentHost(), tool: "Bash",
            summary: "ls", detail: "ls", fingerprint: fingerprint, isSubagent: isSubagent
        )
    }

    private final class Replies {
        var received: [ApprovalDecision?] = []
    }

    @Test func decisionReachesTheAgentOnce() {
        let replies = Replies()
        let request = approval()
        store.request(request) { replies.received.append($0) }
        #expect(store.sessions.first?.state == .needsApproval)

        store.decide(request.id, .allow)
        store.decide(request.id, .deny)
        store.abandon(request.id)

        #expect(replies.received == [.allow])
        #expect(store.approvals.isEmpty)
        #expect(store.sessions.first?.state == .working)
    }

    @Test func finishedToolDropsOnlyItsOwnRequestWithoutDeciding() {
        let replies = Replies()
        store.request(approval("Bash ls")) { replies.received.append($0) }
        store.request(approval("Bash pwd")) { replies.received.append($0) }

        store.apply(event(.toolFinished(fingerprint: "Bash pwd")))

        #expect(replies.received == [nil])
        #expect(store.approvals.map(\.fingerprint) == ["Bash ls"])
        #expect(store.sessions.first?.state == .needsApproval)
    }

    @Test func endingTheTurnKeepsSubagentRequests() {
        let replies = Replies()
        store.request(approval("main")) { replies.received.append($0) }
        store.request(approval("sub", isSubagent: true)) { replies.received.append($0) }

        store.apply(event(.turnEnded))
        #expect(store.approvals.map(\.fingerprint) == ["sub"])

        store.apply(event(.ended))
        #expect(store.approvals.isEmpty)
        #expect(store.sessions.isEmpty)
        #expect(replies.received == [nil, nil])
    }

    @Test func sessionsNeedingTheUserComeFirst() {
        store.apply(event(.started, id: "idle"))
        store.apply(event(.working(action: "x"), id: "busy"))
        store.apply(event(.waiting(action: "y"), id: "blocked"))

        #expect(store.orderedSessions.map(\.project) == ["blocked", "busy", "idle"])
        #expect(store.busiestState == .waiting)
    }

    @Test func closedNotchFollowsTheSpecPriority() {
        #expect(ClosedActivity.agentApproval > .timeSensitive)
        #expect(ClosedActivity.timeSensitive > .agentWorking)
        #expect(ClosedActivity.agentWorking > .music)
        #expect(ClosedActivity.shown(among: [.music, ClosedActivity.agent(.working), nil]) == .agentWorking)
        #expect(ClosedActivity.agent(.idle) == nil)
    }

    @Test func allowIsIgnoredRightAfterACardAppears() async throws {
        let card = ApprovalCardModel()
        var decisions: [ApprovalDecision] = []
        card.onDecision = { decisions.append($1) }
        card.show(approval(), waitingCount: 0)

        card.decide(.allow)
        #expect(decisions.isEmpty)

        try await Task.sleep(for: ApprovalCardModel.armingDelay + .milliseconds(400))
        card.decide(.allow)
        #expect(decisions == [.allow])
    }
}
