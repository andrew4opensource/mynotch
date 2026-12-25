import Foundation

enum AntigravityAdapter {
    private static let rules: [String: ToolSummary.Rule] = [
        "run_command": ("CommandLine", .plain),
        "read_file": ("Path", .file("Reading")),
        "write_file": ("Path", .file("Writing")),
        "edit_file": ("Path", .file("Editing")),
        "search_web": ("query", .labelled("Searching")),
        "call_mcp_tool": ("ToolName", .labelled("Using")),
    ]

    static func parse(_ body: Data, host: AgentHost) -> AgentEvent? {
        guard
            let hook = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
            let name = hook["hookEventName"] as? String,
            let conversation = hook["conversationId"] as? String
        else { return nil }

        let reportedRoot = hook["rootConversationId"] as? String ?? ""
        let root = reportedRoot.isEmpty ? conversation : reportedRoot
        let isSubagent = root != conversation

        let kind: AgentEvent.Kind
        switch name {
        case "SessionStart":
            guard !isSubagent else { return nil }
            kind = .started
        case "PreInvocation", "PostToolUse":
            kind = .working(action: AgentStore.thinking)
        case "PreToolUse":
            let call = hook["toolCall"] as? [String: Any] ?? [:]
            let tool = call["name"] as? String ?? ""
            kind = tool == "ask_question"
                ? .waiting(action: "Waiting for your answer")
                : .working(action: ToolSummary.text(tool: tool, input: call["args"] as? [String: Any] ?? [:], rules: rules))
        case "Stop":
            // The main conversation is still running when one of its subagents stops.
            guard !isSubagent else { return nil }
            kind = .turnEnded
        default:
            return nil
        }

        let cwd = hook["cwd"] as? String ?? ""
        return AgentEvent(
            key: AgentSessionKey(agent: AgentIntegration.antigravity.name, id: root),
            cwd: cwd.isEmpty ? (hook["workspacePaths"] as? [String])?.first ?? "" : cwd,
            host: host,
            kind: kind,
            isSubagent: isSubagent
        )
    }
}
