import Foundation
import Observation

struct UsageWindow: Identifiable, Equatable {
    var title: String
    var percentUsed: Double
    var resets: String?

    var id: String { title }

    static func parse(_ report: String) -> [UsageWindow] {
        report.split(separator: "\n").compactMap { line in
            guard let match = line.wholeMatch(of: #/Current (.+?): (\d+(?:\.\d+)?)% used(?: · resets (.+?))?(?: \([^()]*/[^()]*\))?/#),
                  let percent = Double(match.2) else { return nil }
            let name = String(match.1).replacingOccurrences(of: " (all models)", with: "")
            return UsageWindow(
                title: name.prefix(1).uppercased() + name.dropFirst(),
                percentUsed: percent,
                resets: match.3.map(String.init)
            )
        }
    }
}

@MainActor
@Observable
final class ClaudeUsageStore {
    static let staleAfter: TimeInterval = 5 * 60

    private(set) var windows: [UsageWindow] = []
    private(set) var problem: String?
    private(set) var updatedAt: Date?
    private(set) var isLoading = false

    @ObservationIgnored private let report: @Sendable () async throws -> String

    init(report: @escaping @Sendable () async throws -> String = { try await ClaudeUsageStore.askCLI() }) {
        self.report = report
    }

    func refreshIfStale(now: Date = .now) async {
        if let updatedAt, now.timeIntervalSince(updatedAt) < Self.staleAfter { return }
        await refresh()
    }

    func refresh() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let found = UsageWindow.parse(try await report())
            problem = found.isEmpty ? "No plan limits reported. They need a Claude subscription." : nil
            windows = found
        } catch {
            problem = error.localizedDescription
        }
        updatedAt = .now
    }

    struct Failure: LocalizedError {
        let errorDescription: String?
    }

    private struct Reply: Decodable {
        let result: String
    }

    // The CLI is asked, so mynotch never reads the sign-in token. Safe mode keeps this call away from hooks,
    // which would otherwise list it as an agent session, and nothing is saved to disk. It costs no tokens.
    nonisolated static func askCLI() async throws -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let candidates = ["\(home)/.local/bin/claude", "\(home)/.claude/local/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
        guard let path = candidates.first(where: FileManager.default.isExecutableFile) else {
            throw Failure(errorDescription: "The Claude Code command line tool was not found")
        }
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(filePath: path)
        process.arguments = ["-p", "/usage", "--output-format", "json", "--safe-mode", "--strict-mcp-config", "--no-session-persistence"]
        process.currentDirectoryURL = FileManager.default.temporaryDirectory
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        try process.run()
        let timeout = DispatchWorkItem { [pid = process.processIdentifier] in kill(pid, SIGTERM) }
        DispatchQueue.global().asyncAfter(deadline: .now() + 30, execute: timeout)
        defer { timeout.cancel() }
        let data = try pipe.fileHandleForReading.readToEnd() ?? Data()
        process.waitUntilExit()
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data) else {
            throw Failure(errorDescription: "Claude Code did not report your usage")
        }
        return reply.result
    }
}
