import Foundation

enum AgentMessage: Equatable {
    case event(AgentEvent)
    case approval(ApprovalRequest)
}

enum ClaudeCodeAdapter {
    static let agent = "Claude Code"

    // Allow and Deny cannot express an answer to these, so Claude Code's own UI has to handle them.
    static let interactiveTools: Set<String> = ["AskUserQuestion", "ExitPlanMode"]

    static func parse(_ body: Data, host: AgentHost) -> AgentMessage? {
        guard
            let hook = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
            let name = hook["hook_event_name"] as? String,
            let sessionID = hook["session_id"] as? String
        else { return nil }

        let key = AgentSessionKey(agent: agent, id: sessionID)
        let cwd = hook["cwd"] as? String ?? ""
        let tool = hook["tool_name"] as? String ?? ""
        let input = hook["tool_input"] as? [String: Any] ?? [:]
        let isSubagent = hook["agent_id"] != nil

        func event(_ kind: AgentEvent.Kind) -> AgentMessage {
            .event(AgentEvent(key: key, cwd: cwd, host: host, kind: kind, isSubagent: isSubagent))
        }

        switch name {
        case "SessionStart":
            return event(.started)
        case "UserPromptSubmit":
            return event(.working(action: AgentStore.thinking))
        case "PreToolUse":
            if interactiveTools.contains(tool) {
                return event(.waiting(action: "Waiting for your answer"))
            }
            return event(.working(action: summary(tool: tool, input: input)))
        case "PostToolUse", "PostToolUseFailure":
            return event(.toolFinished(fingerprint: fingerprint(tool: tool, input: input)))
        case "PermissionRequest":
            if interactiveTools.contains(tool) {
                return event(.waiting(action: "Waiting for your answer"))
            }
            return .approval(ApprovalRequest(
                key: key,
                cwd: cwd,
                host: host,
                tool: tool,
                summary: summary(tool: tool, input: input),
                detail: detail(tool: tool, input: input),
                fingerprint: fingerprint(tool: tool, input: input),
                isSubagent: isSubagent
            ))
        case "Notification":
            switch hook["notification_type"] as? String {
            case "permission_prompt", "elicitation_dialog", "elicitation_url_dialog":
                return event(.waiting(action: hook["message"] as? String ?? "Waiting for you"))
            case "idle_prompt":
                return event(.turnEnded)
            default:
                return nil
            }
        case "Stop", "StopFailure":
            return event(.turnEnded)
        case "SessionEnd":
            return event(.ended)
        default:
            return nil
        }
    }

    static func reply(_ decision: ApprovalDecision?) -> Data {
        guard let decision else { return Data() }
        var body: [String: Any] = ["behavior": decision.rawValue]
        if decision == .deny {
            body["message"] = "Denied by the user in mynotch."
        }
        let output: [String: Any] = [
            "hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": body]
        ]
        return (try? JSONSerialization.data(withJSONObject: output)) ?? Data()
    }

    static func summary(tool: String, input: [String: Any]) -> String {
        func file(_ verb: String) -> String? {
            (input["file_path"] as? String).map { "\(verb) \(URL(filePath: $0).lastPathComponent)" }
        }
        let text: String? = switch tool {
        case "Bash": input["command"] as? String
        case "Read": file("Reading")
        case "Edit", "NotebookEdit": file("Editing")
        case "Write": file("Writing")
        case "Grep", "Glob": (input["pattern"] as? String).map { "Searching \($0)" }
        case "WebFetch": (input["url"] as? String).map { "Fetching \($0)" }
        default: nil
        }
        let line = (text ?? tool).split(whereSeparator: \.isNewline).first.map(String.init) ?? tool
        return DisplayText.revealingHiddenCharacters(String(line.prefix(120)))
    }

    // Everything the agent is asking to do stays visible; nothing is silently left out of the card.
    static func detail(tool: String, input: [String: Any]) -> String {
        var remaining = input
        var lines: [String] = []
        func take(_ key: String) -> String? {
            guard let value = remaining[key] as? String else { return nil }
            remaining.removeValue(forKey: key)
            return value
        }

        switch tool {
        case "Bash":
            if let command = take("command") { lines.append(command) }
            remaining.removeValue(forKey: "description")
        case "Write":
            if let path = take("file_path") { lines.append(path) }
            if let content = take("content") { lines.append(content) }
        case "Edit":
            if let path = take("file_path") { lines.append(path) }
            if let old = take("old_string") { lines.append("--- replace ---\n\(old)") }
            if let new = take("new_string") { lines.append("--- with ---\n\(new)") }
        default:
            break
        }
        for key in remaining.keys.sorted() {
            lines.append("\(key): \(describe(remaining[key]!))")
        }
        return DisplayText.revealingHiddenCharacters(lines.joined(separator: "\n"))
    }

    static func fingerprint(tool: String, input: [String: Any]) -> String {
        tool + " " + describe(input)
    }

    private static func describe(_ value: Any) -> String {
        if let string = value as? String { return string }
        let data = try? JSONSerialization.data(
            withJSONObject: value,
            options: [.sortedKeys, .fragmentsAllowed, .withoutEscapingSlashes]
        )
        return data.flatMap { String(data: $0, encoding: .utf8) } ?? "\(value)"
    }
}
