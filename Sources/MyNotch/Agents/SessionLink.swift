import Foundation

enum SessionLink {
    static func url(for session: AgentSession, runsInApp: Bool, claudeSessions: URL = claudeSessionsFolder) -> URL? {
        guard UUID(uuidString: session.key.id) != nil else { return nil }
        switch AgentIntegration(agent: session.key.agent) {
        case .claudeCode:
            if let id = claudeAppID(cliSession: session.key.id, in: claudeSessions) {
                return URL(string: "claude://claude.ai/epitaxy/\(id)")
            }
            // Resuming imports a copy, so a session that runs in the app must never get here.
            return runsInApp ? nil : URL(string: "claude://resume?session=\(session.key.id)")
        case .codex:
            return URL(string: "codex://threads/\(session.key.id)")
        case .antigravity, .geminiCLI, .openCode, nil:
            return nil
        }
    }

    static var claudeSessionsFolder: URL {
        URL.applicationSupportDirectory.appending(path: "Claude/claude-code-sessions")
    }

    private struct ClaudeRecord: Decodable {
        var sessionId: String
        var cliSessionId: String?
    }

    static func claudeAppID(cliSession: String, in folder: URL) -> String? {
        let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)
        while let file = files?.nextObject() as? URL {
            guard file.lastPathComponent.hasPrefix("local_"), file.pathExtension == "json",
                  let data = try? Data(contentsOf: file), data.range(of: Data(cliSession.utf8)) != nil,
                  let record = try? JSONDecoder().decode(ClaudeRecord.self, from: data),
                  record.cliSessionId == cliSession,
                  record.sessionId.wholeMatch(of: /local_[A-Za-z0-9-]{1,64}/) != nil
            else { continue }
            return record.sessionId
        }
        return nil
    }
}

// Orca hosts many agents in one window, so bringing it forward does not show the right one.
enum OrcaWorkspace {
    static let bundleID = "com.stablyai.orca"

    struct Place: Decodable, Equatable {
        var worktreeId: String
    }

    private struct Reply: Decodable {
        struct Result: Decodable {
            var places: [Place]?
        }

        var result: Result?
    }

    static func show(_ session: AgentSession, app: URL) {
        let cli = app.appending(path: "Contents/Resources/bin/orca")
        let environment = session.host.pid.map { run(URL(filePath: "/bin/ps"), ["-Eww", "-o", "command=", "-p", "\($0)"]) } ?? Data()
        let text = String(decoding: environment, as: UTF8.self)
        if let handle = value(of: "ORCA_TERMINAL_HANDLE", in: text) {
            _ = run(cli, ["terminal", "switch", "--terminal", handle, "--json"])
            return
        }
        guard let id = value(of: "ORCA_AGENT_SESSION_ID", in: text) else { return }
        if let place = places(run(cli, ["agent", "show", id, "--json"])).first {
            _ = run(cli, ["worktree", "activate", "--worktree", "id:\(place.worktreeId)", "--json"])
        }
    }

    static func places(_ reply: Data) -> [Place] {
        (try? JSONDecoder().decode(Reply.self, from: reply))?.result?.places ?? []
    }

    static func value(of name: String, in environment: String) -> String? {
        environment.split(separator: " ")
            .first { $0.hasPrefix("\(name)=") }
            .map { String($0.dropFirst(name.count + 1)) }
            .flatMap { $0.wholeMatch(of: /[A-Za-z0-9_:-]+/) == nil ? nil : $0 }
    }

    private static func run(_ tool: URL, _ arguments: [String]) -> Data {
        let process = Process()
        let output = Pipe()
        process.executableURL = tool
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return Data() }
        let timeout = DispatchWorkItem { [pid = process.processIdentifier] in kill(pid, SIGTERM) }
        DispatchQueue.global().asyncAfter(deadline: .now() + 10, execute: timeout)
        defer { timeout.cancel() }
        let data = (try? output.fileHandleForReading.readToEnd()) ?? Data()
        process.waitUntilExit()
        return data
    }
}
