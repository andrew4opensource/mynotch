import Foundation

enum AgentIntegration: String, CaseIterable, Identifiable, Sendable {
    case claudeCode, codex, antigravity, geminiCLI, openCode

    var id: String { rawValue }

    init?(agent: String) {
        guard let match = Self.allCases.first(where: { $0.name == agent }) else { return nil }
        self = match
    }

    var name: String {
        switch self {
        case .claudeCode: "Claude Code"
        case .codex: "Codex"
        case .antigravity: "Antigravity"
        case .geminiCLI: "Gemini CLI"
        case .openCode: "OpenCode"
        }
    }

    var configPath: String {
        switch self {
        case .claudeCode: ".claude/settings.json"
        case .codex: ".codex/hooks.json"
        case .antigravity: ".gemini/config/hooks.json"
        case .geminiCLI: ".gemini/settings.json"
        case .openCode: ".config/opencode/plugins/mynotch.js"
        }
    }

    var configURL: URL { URL.homeDirectory.appending(path: configPath) }

    var appBundleIDs: [String] {
        switch self {
        case .claudeCode: ["com.anthropic.claudefordesktop"]
        case .codex: ["com.openai.codex", "com.openai.chat"]
        case .antigravity: ["com.google.antigravity"]
        case .geminiCLI: []
        case .openCode: ["ai.opencode.desktop"]
        }
    }

    var setupNote: String? {
        switch self {
        case .claudeCode:
            nil
        case .codex:
            "Works with the Codex command line and the ChatGPT app. Codex skips new hooks until you trust them: run /hooks, or open Settings > Hooks in the app. "
                + "A card waits \(HookInstaller.codexApprovalWait) seconds, then Codex asks in its own prompt."
        case .antigravity:
            "Shows status only. Antigravity does not tell hooks when it is asking for permission."
        case .geminiCLI:
            "Shows status and when a permission is needed. Gemini CLI does not let hooks answer it. Google has moved personal accounts to Antigravity."
        case .openCode:
            "Installs a small plugin instead of hooks."
        }
    }

    // Hosts such as the desktop apps keep one process for many conversations and never report that one is over.
    var reportsEveryEnd: Bool {
        switch self {
        case .claudeCode, .geminiCLI: true
        case .codex, .antigravity, .openCode: false
        }
    }
}
