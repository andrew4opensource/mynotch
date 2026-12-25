import Foundation
import Testing
@testable import MyNotch

@MainActor
struct AgentHookTests {
    // Unix socket paths are limited to 104 bytes, which the default temporary directory exceeds.
    private let home = URL(filePath: "/private/tmp/mn-\(UUID().uuidString.prefix(8))")

    private var socketPath: String {
        home.appending(path: "Library/Application Support/mynotch/agent.sock").path(percentEncoded: false)
    }

    private let permissionRequest = """
    {"hook_event_name":"PermissionRequest","session_id":"s1","cwd":"/work/app",\
    "tool_name":"Bash","tool_input":{"command":"ls"}}
    """

    private func startHook(_ body: String, for integration: AgentIntegration = .claudeCode) throws -> (Process, Pipe) {
        let process = Process()
        let input = Pipe()
        let output = Pipe()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = ["-c", HookInstaller.command(integration, maxTime: 20)]
        process.environment = ["HOME": home.path(percentEncoded: false), "PATH": "/usr/bin:/bin"]
        process.standardInput = input
        process.standardOutput = output
        try process.run()
        input.fileHandleForWriting.write(Data(body.utf8))
        try input.fileHandleForWriting.close()
        return (process, output)
    }

    private func finish(_ hook: (Process, Pipe)) async throws -> String {
        try await wait { !hook.0.isRunning }
        #expect(hook.0.terminationStatus == 0)
        return String(decoding: hook.1.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    }

    private func wait(until condition: () -> Bool) async throws {
        for _ in 0..<500 where !condition() {
            try await Task.sleep(for: .milliseconds(20))
        }
        try #require(condition())
    }

    private func withService(
        approvals: Bool = true,
        _ body: (AgentStore) async throws -> Void
    ) async throws {
        let store = AgentStore()
        let service = AgentService(store: store, server: AgentServer(path: socketPath)) { approvals }
        try service.start()
        defer {
            service.stop()
            try? FileManager.default.removeItem(at: home)
        }
        try await body(store)
    }

    @Test func installedHookReturnsTheDecision() async throws {
        try await withService { store in
            for decision in [ApprovalDecision.allow, .deny] {
                let hook = try startHook(permissionRequest)
                try await wait { store.currentApproval != nil }
                #expect(store.sessions.first?.host.pid != nil)
                store.decide(store.currentApproval!.id, decision)
                let output = try await finish(hook)
                #expect(output.contains("\"behavior\":\"\(decision.rawValue)\""))
            }
        }
    }

    @Test func hookPrintsNothingWhenTheAppIsNotRunning() async throws {
        let output = try await finish(startHook(permissionRequest))
        #expect(output == "")
    }

    @Test func quittingReleasesAWaitingHookWithoutADecision() async throws {
        let store = AgentStore()
        let service = AgentService(store: store, server: AgentServer(path: socketPath)) { true }
        try service.start()
        defer { try? FileManager.default.removeItem(at: home) }
        let hook = try startHook(permissionRequest)
        try await wait { store.currentApproval != nil }
        service.stop()
        let output = try await finish(hook)
        #expect(output == "")
    }

    @Test func hookThatGoesAwayRemovesItsCard() async throws {
        try await withService { store in
            let hook = try startHook(permissionRequest)
            try await wait { store.currentApproval != nil }
            // Claude Code kills the whole hook process group when the user answers its own prompt.
            let pkill = try Process.run(URL(filePath: "/usr/bin/pkill"), arguments: ["-P", "\(hook.0.processIdentifier)", "curl"])
            pkill.waitUntilExit()
            hook.0.terminate()
            try await wait { store.currentApproval == nil }
        }
    }

    @Test func codexCardThatTimesOutLeavesTheSessionWaiting() async throws {
        try await withService { store in
            let hook = try startHook(permissionRequest, for: .codex)
            try await wait { store.currentApproval != nil }
            #expect(store.currentApproval?.key.agent == "Codex")
            let pkill = try Process.run(URL(filePath: "/usr/bin/pkill"), arguments: ["-P", "\(hook.0.processIdentifier)", "curl"])
            pkill.waitUntilExit()
            try await wait { store.currentApproval == nil }
            #expect(store.sessions.first?.state == .waiting)
        }
    }

    @Test func turnedOffCardsLeaveTheRequestToClaudeCode() async throws {
        try await withService(approvals: false) { store in
            let output = try await finish(startHook(permissionRequest))
            #expect(output == "")
            #expect(store.approvals.isEmpty)
            #expect(store.sessions.first?.state == .waiting)
        }
    }

    @Test func secondServerDoesNotStealTheSocket() async throws {
        try await withService { _ in
            #expect(throws: AgentServer.Failure.alreadyRunning) {
                try AgentServer(path: socketPath).start { _, _ in }
            }
        }
    }

    @Test func installingKeepsOtherSettingsAndUninstallingRestoresThem() throws {
        let url = home.appending(path: "settings.json")
        defer { try? FileManager.default.removeItem(at: home) }
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let original = """
        {"model":"x","permissions":{"allow":["Read"]},"hooks":{"PermissionRequest":[{"matcher":"*","hooks":[{"type":"command","command":"other"}]}]}}
        """
        try Data(original.utf8).write(to: url)
        let installer = HookInstaller(settingsURL: url)
        func settings() throws -> NSDictionary {
            try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? NSDictionary)
        }
        let before = try settings()

        try installer.install()
        try installer.install()
        #expect(installer.isInstalled)
        let hooks = try #require(try settings()["hooks"] as? [String: [Any]])
        #expect(hooks["PermissionRequest"]?.count == 2)
        #expect(hooks["Stop"]?.count == 1)
        #expect(try settings()["permissions"] as? NSDictionary == before["permissions"] as? NSDictionary)

        try installer.uninstall()
        #expect(!installer.isInstalled)
        #expect(try settings() == before)
    }

    @Test func installerLeavesAnInvalidFileAlone() throws {
        let url = home.appending(path: "settings.json")
        defer { try? FileManager.default.removeItem(at: home) }
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        try Data("{ not json".utf8).write(to: url)

        #expect(throws: HookInstaller.Failure.self) { try HookInstaller(settingsURL: url).install() }
        #expect(try String(contentsOf: url, encoding: .utf8) == "{ not json")
    }
}
