import Foundation

enum GenericAgentAdapter {
    private struct Event: Decodable {
        var agent: String
        var session: String
        var cwd: String?
        var state: String
        var action: String?
    }

    private struct Approval: Decodable {
        var agent: String
        var session: String
        var cwd: String?
        var tool: String
        var command: String
    }

    static func parseEvent(_ body: Data, host: AgentHost) -> AgentEvent? {
        guard let event = try? JSONDecoder().decode(Event.self, from: body) else { return nil }
        let action = DisplayText.revealingHiddenCharacters(event.action ?? "")
        let kind: AgentEvent.Kind? = switch event.state {
        case "working": .working(action: action)
        case "waiting": .waiting(action: action)
        case "idle": .turnEnded
        case "ended": .ended
        default: nil
        }
        return kind.map {
            AgentEvent(
                key: AgentSessionKey(agent: event.agent, id: event.session),
                cwd: event.cwd ?? "",
                host: host,
                kind: $0
            )
        }
    }

    static func parseApproval(_ body: Data, host: AgentHost) -> ApprovalRequest? {
        guard let approval = try? JSONDecoder().decode(Approval.self, from: body) else { return nil }
        let command = DisplayText.revealingHiddenCharacters(approval.command)
        return ApprovalRequest(
            key: AgentSessionKey(agent: approval.agent, id: approval.session),
            cwd: approval.cwd ?? "",
            host: host,
            tool: approval.tool,
            summary: String(command.prefix(120)),
            detail: command,
            fingerprint: "\(approval.tool) \(approval.command)"
        )
    }

    static func reply(_ decision: ApprovalDecision?) -> Data {
        guard let decision else { return Data() }
        return Data(#"{"decision":"\#(decision.rawValue)"}"#.utf8)
    }
}
