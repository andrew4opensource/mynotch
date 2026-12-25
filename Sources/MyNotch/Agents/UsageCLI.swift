import Foundation

// Each tool is asked for its own limits, so mynotch never reads a sign-in token.
enum UsageCLI {
    struct Failure: LocalizedError {
        let errorDescription: String?
    }

    static func path(_ integration: AgentIntegration) -> String? {
        let home = URL.homeDirectory.path(percentEncoded: false)
        let candidates: [String] = switch integration {
        case .claudeCode:
            ["\(home)/.local/bin/claude", "\(home)/.claude/local/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
        case .codex:
            [
                "\(home)/.local/bin/codex", "/opt/homebrew/bin/codex", "/usr/local/bin/codex",
                "/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex",
            ]
        case .antigravity:
            ["\(home)/.local/bin/agy", "/opt/homebrew/bin/agy", "/usr/local/bin/agy"]
        case .geminiCLI, .openCode:
            []
        }
        return candidates.first(where: FileManager.default.isExecutableFile)
    }

    static func windows(_ integration: AgentIntegration) async throws -> [UsageWindow] {
        switch integration {
        case .claudeCode:
            // Safe mode keeps this call away from hooks, which would otherwise list it as an agent session.
            let arguments = ["-p", "/usage", "--output-format", "json", "--safe-mode", "--strict-mcp-config", "--no-session-persistence"]
            return UsageWindow.parseClaude(try decode(ClaudeReply.self, try run(integration, arguments), integration).result)
        case .antigravity:
            return UsageWindow.parseAntigravity(try decode(AntigravityReply.self, try run(integration, ["usage", "--json"]), integration).response)
        case .codex:
            let requests = [
                #"{"id":1,"method":"initialize","params":{"clientInfo":{"name":"mynotch","version":"1"}}}"#,
                #"{"method":"initialized"}"#,
                #"{"id":2,"method":"account/rateLimits/read"}"#,
            ]
            let reply = try run(integration, ["app-server"], input: requests.joined(separator: "\n") + "\n") { CodexReply.isAnswer($0) }
            return UsageWindow.parseCodex(try decode(CodexReply.self, reply, integration))
        case .geminiCLI, .openCode:
            return []
        }
    }

    private struct ClaudeReply: Decodable {
        let result: String
    }

    private struct AntigravityReply: Decodable {
        let response: String
    }

    private static func decode<Reply: Decodable>(_ type: Reply.Type, _ data: Data, _ integration: AgentIntegration) throws -> Reply {
        guard let reply = try? JSONDecoder().decode(type, from: data) else {
            throw Failure(errorDescription: "\(integration.name) did not report your usage. Are you signed in?")
        }
        return reply
    }

    // With `isAnswer`, input stays open and the tool is stopped at the first matching line. A server never exits by itself.
    private static func run(
        _ integration: AgentIntegration,
        _ arguments: [String],
        input: String? = nil,
        until isAnswer: ((Data) -> Bool)? = nil
    ) throws -> Data {
        guard let path = path(integration) else {
            throw Failure(errorDescription: "The \(integration.name) command line tool was not found")
        }
        let process = Process()
        let output = Pipe()
        let stdin = Pipe()
        process.executableURL = URL(filePath: path)
        process.arguments = arguments
        process.currentDirectoryURL = FileManager.default.temporaryDirectory
        process.standardInput = input == nil ? FileHandle.nullDevice : stdin
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        let timeout = DispatchWorkItem { [pid = process.processIdentifier] in kill(pid, SIGTERM) }
        DispatchQueue.global().asyncAfter(deadline: .now() + 30, execute: timeout)
        defer { timeout.cancel() }
        if let input {
            _ = fcntl(stdin.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
            try stdin.fileHandleForWriting.write(contentsOf: Data(input.utf8))
        }

        guard let isAnswer else {
            let data = try output.fileHandleForReading.readToEnd() ?? Data()
            process.waitUntilExit()
            return data
        }
        defer {
            process.terminate()
            process.waitUntilExit()
        }
        var buffer = Data()
        while true {
            let chunk = output.fileHandleForReading.availableData
            guard !chunk.isEmpty else { return Data() }
            buffer.append(chunk)
            while let end = buffer.firstIndex(of: UInt8(ascii: "\n")) {
                let line = Data(buffer[buffer.startIndex..<end])
                buffer = Data(buffer[buffer.index(after: end)...])
                if isAnswer(line) { return line }
            }
        }
    }
}

struct CodexReply: Decodable {
    struct Window: Decodable {
        var usedPercent: Double
        var windowDurationMins: Int?
        var resetsAt: TimeInterval?
    }

    struct Limit: Decodable {
        var limitName: String?
        var primary: Window?
        var secondary: Window?
    }

    struct Result: Decodable {
        var rateLimits: Limit
        var rateLimitsByLimitId: [String: Limit]?
    }

    var result: Result

    static func isAnswer(_ line: Data) -> Bool {
        (try? JSONSerialization.jsonObject(with: line) as? [String: Any])?["id"] as? Int == 2
    }
}
