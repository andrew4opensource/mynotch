import Foundation

struct HookInstaller {
    static let statusEvents = [
        "SessionStart", "SessionEnd", "UserPromptSubmit", "PreToolUse", "PostToolUse",
        "PostToolUseFailure", "Notification", "Stop", "StopFailure",
    ]
    static let approvalEvent = "PermissionRequest"
    static let approvalTimeout = 600
    private static let marker = "mynotch/agent.sock"

    enum Failure: LocalizedError {
        case unreadable

        var errorDescription: String? {
            "The settings file is not valid JSON, so mynotch left it unchanged."
        }
    }

    var settingsURL = URL.homeDirectory.appending(path: ".claude/settings.json")

    // `|| true` and the empty output keep Claude Code's normal behavior whenever mynotch is not running.
    static func command(maxTime: Int) -> String {
        "curl -sf --max-time \(maxTime) --unix-socket \"$HOME/Library/Application Support/\(marker)\" "
            + "-H 'Expect:' -H \"X-Bundle-Id: $__CFBundleIdentifier\" -H \"X-Term-Program: $TERM_PROGRAM\" "
            + "-H \"X-Agent-Pid: $PPID\" -H \"X-Tty: $(ps -o tty= -p $PPID | tr -d ' ')\" "
            + "--data-binary @- http://mynotch/v1/claude-code 2>/dev/null || true"
    }

    var isInstalled: Bool {
        guard let hooks = (try? read())?["hooks"] as? [String: Any] else { return false }
        return (Self.statusEvents + [Self.approvalEvent]).allSatisfy { event in
            (hooks[event] as? [[String: Any]])?.contains(where: Self.isOurs) == true
        }
    }

    func install() throws {
        var settings = try read()
        var hooks = Self.removingOurs(from: settings["hooks"] as? [String: Any] ?? [:])
        for event in Self.statusEvents + [Self.approvalEvent] {
            let isApproval = event == Self.approvalEvent
            let hook: [String: Any] = [
                "type": "command",
                "command": Self.command(maxTime: isApproval ? Self.approvalTimeout : 2),
                "timeout": isApproval ? Self.approvalTimeout : 5,
            ]
            hooks[event] = (hooks[event] as? [Any] ?? []) + [["hooks": [hook]]]
        }
        settings["hooks"] = hooks
        try write(settings)
    }

    func uninstall() throws {
        var settings = try read()
        guard let hooks = settings["hooks"] as? [String: Any] else { return }
        let remaining = Self.removingOurs(from: hooks)
        settings["hooks"] = remaining.isEmpty ? nil : remaining
        try write(settings)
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
