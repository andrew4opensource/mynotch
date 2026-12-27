import Foundation
import Testing
@testable import MyNotch

@MainActor
struct AgentIntegrationTests {
    private let home = URL(filePath: "/private/tmp/mn-\(UUID().uuidString.prefix(8))")

    private func json(_ object: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: object)
    }

    private func antigravity(_ hook: [String: Any]) throws -> AgentEvent? {
        let common: [String: Any] = ["conversationId": "c1", "rootConversationId": "c1", "cwd": "/work/app"]
        return AntigravityAdapter.parse(try json(common.merging(hook) { $1 }), host: AgentHost())
    }

    private func gemini(_ hook: [String: Any]) throws -> AgentEvent? {
        GeminiAdapter.parse(try json(["session_id": "g1", "cwd": "/work/app"].merging(hook) { $1 }), host: AgentHost())
    }

    @Test func antigravityTurnIsFollowed() throws {
        let call: [String: Any] = ["name": "run_command", "args": ["CommandLine": "echo hi"]]
        #expect(try antigravity(["hookEventName": "SessionStart"])?.kind == .started)
        #expect(try antigravity(["hookEventName": "PreInvocation"])?.kind == .working(action: "Thinking"))
        #expect(try antigravity(["hookEventName": "PreToolUse", "toolCall": call])?.kind == .working(action: "echo hi"))
        #expect(try antigravity(["hookEventName": "PreToolUse", "toolCall": ["name": "ask_question"]])?.kind
            == .waiting(action: "Waiting for your answer"))
        #expect(try antigravity(["hookEventName": "Stop"])?.kind == .turnEnded)
        #expect(try antigravity(["hookEventName": "PostInvocation"]) == nil)
    }

    @Test func antigravitySubagentsBelongToTheirRootConversation() throws {
        let event = try antigravity(["hookEventName": "PreInvocation", "conversationId": "child"])
        #expect(event?.key.id == "c1")
        #expect(event?.isSubagent == true)
        #expect(try antigravity(["hookEventName": "Stop", "conversationId": "child"]) == nil)
    }

    @Test func antigravityWithoutAFolderUsesTheWorkspace() throws {
        #expect(try antigravity(["hookEventName": "Stop", "cwd": "", "workspacePaths": ["/work/other"]])?.cwd == "/work/other")
    }

    @Test func geminiTurnIsFollowed() throws {
        #expect(try gemini(["hook_event_name": "BeforeAgent"])?.kind == .working(action: "Thinking"))
        #expect(try gemini(["hook_event_name": "BeforeTool", "tool_name": "read_file", "tool_input": ["file_path": "/a/b.txt"]])?.kind
            == .working(action: "Reading b.txt"))
        #expect(try gemini(["hook_event_name": "Notification", "notification_type": "ToolPermission", "message": "Run ls?"])?.kind
            == .waiting(action: "Run ls?"))
        #expect(try gemini(["hook_event_name": "AfterAgent"])?.kind == .turnEnded)
        #expect(try gemini(["hook_event_name": "SessionEnd"])?.kind == .ended)
    }

    @Test func codexIsReadUnderItsOwnName() throws {
        let body = try json(["hook_event_name": "Interrupt", "session_id": "x"])
        guard case let .event(event) = ClaudeCodeAdapter.parse(body, host: AgentHost(), agent: "Codex") else {
            return #expect(Bool(false), "expected an event")
        }
        #expect(event.key == AgentSessionKey(agent: "Codex", id: "x"))
        #expect(event.kind == .turnEnded)
    }

    @Test(arguments: [AgentIntegration.codex, .antigravity, .geminiCLI])
    func installingKeepsOtherHooks(integration: AgentIntegration) throws {
        defer { try? FileManager.default.removeItem(at: home) }
        let url = home.appending(path: "hooks.json")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let original: [String: Any] = [
            "other": ["Stop": [["command": "x"]]],
            "hooks": ["Stop": [["hooks": [["type": "command", "command": "other"]]]]],
        ]
        try json(original).write(to: url)
        let installer = HookInstaller(integration, settingsURL: url)
        #expect(!installer.isInstalled)
        try installer.install()
        try installer.install()
        #expect(installer.isInstalled)
        try installer.uninstall()
        #expect(!installer.isInstalled)
        #expect(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? NSDictionary == original as NSDictionary)
    }

    @Test func openCodePluginIsAddedAndRemoved() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        let url = home.appending(path: "plugins/mynotch.js")
        let installer = HookInstaller(.openCode, settingsURL: url)
        #expect(!installer.isInstalled)
        try installer.install()
        #expect(installer.isInstalled)
        try installer.uninstall()
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test func onlyJSONAgentsGetAReplyWhenTheAppIsNotRunning() throws {
        func output(_ integration: AgentIntegration, _ event: String) throws -> String {
            let process = Process()
            let pipe = Pipe()
            process.executableURL = URL(filePath: "/bin/sh")
            process.arguments = ["-c", HookInstaller.command(integration, event: event, maxTime: 2)]
            process.environment = ["HOME": home.path, "PATH": "/usr/bin:/bin"]
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = pipe
            try process.run()
            process.waitUntilExit()
            #expect(process.terminationStatus == 0)
            return String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        }
        #expect(try output(.codex, "PermissionRequest") == "")
        #expect(try output(.antigravity, "PreToolUse") == "")
        #expect(try output(.antigravity, "Stop") == "{}\n")
        #expect(try output(.geminiCLI, "BeforeTool") == "{}\n")
    }

    @Test func idleSessionsAreForgottenOnlyWhenTheAgentNeverEndsThem() {
        func isOver(_ agent: AgentIntegration, _ state: AgentState, minutes: Double) -> Bool {
            let now = Date.now
            let session = AgentSession(
                key: AgentSessionKey(agent: agent.name, id: "s"), cwd: "", state: state,
                updatedAt: now.addingTimeInterval(-minutes * 60)
            )
            return AgentService.isOver(session, now: now)
        }
        #expect(isOver(.antigravity, .idle, minutes: 31))
        #expect(!isOver(.antigravity, .idle, minutes: 29))
        #expect(!isOver(.antigravity, .working, minutes: 31))
        #expect(!isOver(.claudeCode, .idle, minutes: 31))
    }
}

@MainActor
struct SessionJumpTests {
    private let id = "a7d30c37-b3b4-4df5-b9d4-2a2a7ea9c252"

    private func session(_ agent: AgentIntegration, id: String? = nil, state: AgentState = .working) -> AgentSession {
        AgentSession(key: AgentSessionKey(agent: agent.name, id: id ?? self.id), cwd: "/work/app", state: state, updatedAt: .now)
    }

    @Test func sessionsOpenWhereTheyRunAndFallBackToTheAppThenTerminal() {
        func destination(_ host: String?, installed: String?) -> SessionJumper.Destination {
            SessionJumper.destination(agent: "Codex", hostBundleID: host, installedApp: installed)
        }
        #expect(destination("com.openai.codex", installed: "com.openai.codex") == .agentApp("com.openai.codex"))
        #expect(destination("com.apple.Terminal", installed: "com.openai.codex") == .host)
        #expect(destination(nil, installed: "com.openai.codex") == .agentApp("com.openai.codex"))
        #expect(destination(nil, installed: nil) == .terminal)
    }

    @Test func linksPointAtTheConversation() throws {
        let folder = URL(filePath: "/private/tmp/mn-\(UUID().uuidString.prefix(8))")
        defer { try? FileManager.default.removeItem(at: folder) }
        func link(_ session: AgentSession, runsInApp: Bool = false) -> String? {
            SessionLink.url(for: session, runsInApp: runsInApp, claudeSessions: folder)?.absoluteString
        }
        #expect(link(session(.codex)) == "codex://threads/\(id)")
        #expect(link(session(.claudeCode)) == "claude://resume?session=\(id)")
        #expect(link(session(.claudeCode), runsInApp: true) == nil)
        #expect(link(session(.antigravity)) == nil)
        #expect(link(session(.codex, id: "x?y=1")) == nil)

        let account = folder.appending(path: "account/org")
        try FileManager.default.createDirectory(at: account, withIntermediateDirectories: true)
        try Data(#"{"sessionId":"local_abc-1","cliSessionId":"\#(id)"}"#.utf8).write(to: account.appending(path: "local_abc-1.json"))
        #expect(link(session(.claudeCode)) == "claude://claude.ai/epitaxy/local_abc-1")
    }

    @Test func orcaWorkspaceIsReadFromTheAgentAndItsReply() {
        let environment = "claude --x HOME=/a ORCA_AGENT_SESSION_ID=fe88-1 ORCA_TERMINAL_HANDLE=$(bad) B=2"
        #expect(OrcaWorkspace.value(of: "ORCA_AGENT_SESSION_ID", in: environment) == "fe88-1")
        #expect(OrcaWorkspace.value(of: "ORCA_TERMINAL_HANDLE", in: environment) == nil)
        #expect(OrcaWorkspace.value(of: "ORCA_PANE_KEY", in: environment) == nil)
        let reply = Data(#"{"ok":true,"result":{"places":[{"worktreeId":"r::/work/app::workspace:1","state":"working"}]}}"#.utf8)
        #expect(OrcaWorkspace.places(reply).map(\.worktreeId) == ["r::/work/app::workspace:1"])
    }

    @Test func idleSessionsAreHidden() {
        let store = AgentStore()
        for (id, kind) in [("a", AgentEvent.Kind.working(action: "ls")), ("b", .started), ("c", .waiting(action: "?"))] {
            store.apply(AgentEvent(key: AgentSessionKey(agent: "Codex", id: id), cwd: "", host: AgentHost(), kind: kind))
        }
        #expect(store.activeSessions.map(\.key.id) == ["c", "a"])
        store.apply(AgentEvent(key: AgentSessionKey(agent: "Codex", id: "a"), cwd: "", host: AgentHost(), kind: .turnEnded))
        #expect(store.activeSessions.map(\.key.id) == ["c"])
    }
}
