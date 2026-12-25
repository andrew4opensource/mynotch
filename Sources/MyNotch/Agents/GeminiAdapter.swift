import Foundation

enum GeminiAdapter {
    private static let rules: [String: ToolSummary.Rule] = [
        "run_shell_command": ("command", .plain),
        "read_file": ("file_path", .file("Reading")),
        "write_file": ("file_path", .file("Writing")),
        "replace": ("file_path", .file("Editing")),
        "glob": ("pattern", .labelled("Searching")),
        "grep_search": ("pattern", .labelled("Searching")),
        "google_web_search": ("query", .labelled("Searching")),
    ]

    static func parse(_ body: Data, host: AgentHost) -> AgentEvent? {
        guard
            let hook = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
            let name = hook["hook_event_name"] as? String,
            let sessionID = hook["session_id"] as? String
        else { return nil }

        let tool = hook["tool_name"] as? String ?? ""
        let input = hook["tool_input"] as? [String: Any] ?? [:]

        let kind: AgentEvent.Kind
        switch name {
        case "SessionStart":
            kind = .started
        case "BeforeAgent":
            kind = .working(action: AgentStore.thinking)
        case "BeforeTool":
            kind = tool == "ask_user"
                ? .waiting(action: "Waiting for your answer")
                : .working(action: ToolSummary.text(tool: tool, input: input, rules: rules))
        case "AfterTool":
            kind = .working(action: AgentStore.thinking)
        case "Notification":
            guard hook["notification_type"] as? String == "ToolPermission" else { return nil }
            kind = .waiting(action: ToolSummary.line(hook["message"] as? String ?? "", fallback: "Waiting for you"))
        case "AfterAgent":
            kind = .turnEnded
        case "SessionEnd":
            kind = .ended
        default:
            return nil
        }
        return AgentEvent(
            key: AgentSessionKey(agent: AgentIntegration.geminiCLI.name, id: sessionID),
            cwd: hook["cwd"] as? String ?? "",
            host: host,
            kind: kind
        )
    }
}
