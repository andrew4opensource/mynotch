import Foundation

struct HookInstaller {
    static let codexApprovalWait = 60
    private static let marker = "mynotch/agent.sock"
    private static let antigravityEntry = "mynotch"

    private struct Hook {
        var event: String
        var maxTime = 2
        var timeout = 5
    }

    enum Failure: LocalizedError {
        case unreadable

        var errorDescription: String? {
            "The settings file is not valid JSON, so mynotch left it unchanged."
        }
    }

    var integration = AgentIntegration.claudeCode
    var settingsURL: URL

    init(_ integration: AgentIntegration = .claudeCode, settingsURL: URL? = nil) {
        self.integration = integration
        self.settingsURL = settingsURL ?? integration.configURL
    }

    private var hooks: [Hook] {
        switch integration {
        case .claudeCode:
            [
                "SessionStart", "SessionEnd", "UserPromptSubmit", "PreToolUse", "PostToolUse",
                "PostToolUseFailure", "Notification", "Stop", "StopFailure",
            ].map { Hook(event: $0) } + [Hook(event: "PermissionRequest", maxTime: 600, timeout: 600)]
        case .codex:
            // Codex caps these two at 3 seconds. It also holds back its own prompt while the approval hook runs.
            ["SessionEnd", "Interrupt"].map { Hook(event: $0, timeout: 3) }
                + ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "Stop"].map { Hook(event: $0) }
                + [Hook(event: "PermissionRequest", maxTime: Self.codexApprovalWait, timeout: Self.codexApprovalWait + 5)]
        case .antigravity:
            ["SessionStart", "PreInvocation", "PreToolUse", "PostToolUse", "Stop"].map { Hook(event: $0) }
        case .geminiCLI:
            ["SessionStart", "SessionEnd", "BeforeAgent", "AfterAgent", "BeforeTool", "AfterTool", "Notification"]
                .map { Hook(event: $0, timeout: 5000) }
        case .openCode:
            []
        }
    }

    // `|| true` and the empty output keep the agent's normal behavior whenever mynotch is not running.
    static func command(_ integration: AgentIntegration = .claudeCode, event: String = "", maxTime: Int) -> String {
        let route = switch integration {
        case .claudeCode: "claude-code"
        case .codex: "codex"
        case .antigravity: "antigravity"
        case .geminiCLI: "gemini-cli"
        case .openCode: "events"
        }
        // These two expect JSON back. Before an Antigravity tool runs, silence is the only reply that decides nothing.
        let needsJSON = integration == .geminiCLI || integration == .antigravity && event != "PreToolUse"
        return "curl -sf --max-time \(maxTime) --unix-socket \"$HOME/Library/Application Support/\(marker)\" "
            + "-H 'Expect:' -H \"X-Bundle-Id: $__CFBundleIdentifier\" -H \"X-Term-Program: $TERM_PROGRAM\" "
            + "-H \"X-Agent-Pid: $PPID\" -H \"X-Tty: $(ps -o tty= -p $PPID | tr -d ' ')\" "
            + "--data-binary @- http://mynotch/v1/\(route) 2>/dev/null || true"
            + (needsJSON ? "; echo '{}'" : "")
    }

    var isInstalled: Bool {
        if integration == .openCode {
            guard let installed = try? Data(contentsOf: resolvedURL) else { return false }
            return installed == (try? Self.openCodePlugin())
        }
        guard let settings = try? read() else { return false }
        if integration == .antigravity {
            guard let entry = settings[Self.antigravityEntry] as? NSDictionary else { return false }
            return entry == antigravityHooks as NSDictionary
        }
        guard let installed = settings["hooks"] as? [String: Any] else { return false }
        return hooks.allSatisfy { hook in
            (installed[hook.event] as? [[String: Any]])?.contains(where: Self.isOurs) == true
        }
    }

    func install() throws {
        if integration == .openCode {
            let directory = resolvedURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            return try Self.openCodePlugin().write(to: resolvedURL, options: .atomic)
        }
        var settings = try read()
        if integration == .antigravity {
            settings[Self.antigravityEntry] = antigravityHooks
        } else {
            var installed = Self.removingOurs(from: settings["hooks"] as? [String: Any] ?? [:])
            for hook in hooks {
                installed[hook.event] = (installed[hook.event] as? [Any] ?? []) + [["hooks": [handler(hook)]]]
            }
            settings["hooks"] = installed
        }
        try write(settings)
    }

    func uninstall() throws {
        if integration == .openCode {
            return try FileManager.default.removeItem(at: settingsURL)
        }
        var settings = try read()
        if integration == .antigravity {
            settings[Self.antigravityEntry] = nil
        } else {
            guard let installed = settings["hooks"] as? [String: Any] else { return }
            let remaining = Self.removingOurs(from: installed)
            settings["hooks"] = remaining.isEmpty ? nil : remaining
        }
        try write(settings)
    }

    private func handler(_ hook: Hook) -> [String: Any] {
        [
            "type": "command",
            "command": Self.command(integration, event: hook.event, maxTime: hook.maxTime),
            "timeout": hook.timeout,
        ]
    }

    private var antigravityHooks: [String: Any] {
        Dictionary(uniqueKeysWithValues: hooks.map { hook in
            let isToolEvent = hook.event.hasSuffix("ToolUse")
            return (hook.event, isToolEvent ? [["matcher": "*", "hooks": [handler(hook)]]] : [handler(hook)])
        })
    }

    private static func openCodePlugin() throws -> Data {
        guard let url = Bundle.main.url(forResource: "opencode-plugin", withExtension: "js") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try Data(contentsOf: url)
    }

    private static func isOurs(_ group: [String: Any]) -> Bool {
        (group["hooks"] as? [[String: Any]])?.contains {
            ($0["command"] as? String)?.contains(marker) == true
        } == true
    }

    private static func removingOurs(from hooks: [String: Any]) -> [String: Any] {
        hooks.compactMapValues { value in
            guard let groups = value as? [Any] else { return value }
            let kept = groups.filter { !(($0 as? [String: Any]).map(isOurs) ?? false) }
            return kept.isEmpty ? nil : kept
        }
    }

    // A settings file kept in a dotfiles repository is a symlink that an atomic write would replace.
    private var resolvedURL: URL { settingsURL.resolvingSymlinksInPath() }

    private func read() throws -> [String: Any] {
        guard FileManager.default.fileExists(atPath: resolvedURL.path(percentEncoded: false)) else { return [:] }
        let data = try Data(contentsOf: resolvedURL)
        guard let settings = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw Failure.unreadable
        }
        return settings
    }

    private func write(_ settings: [String: Any]) throws {
        let files = FileManager.default
        let url = resolvedURL
        try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if files.fileExists(atPath: url.path(percentEncoded: false)) {
            let backup = url.appendingPathExtension("mynotch-backup")
            try? files.removeItem(at: backup)
            try files.copyItem(at: url, to: backup)
        }
        let data = try JSONSerialization.data(
            withJSONObject: settings,
            options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        )
        try data.write(to: url, options: .atomic)
    }
}
