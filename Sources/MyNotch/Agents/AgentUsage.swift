import Foundation
import Observation

struct UsageWindow: Identifiable, Equatable {
    var title: String
    var percentUsed: Double
    var resets: String?

    var id: String { title }

    static func parseClaude(_ report: String) -> [UsageWindow] {
        report.split(separator: "\n").compactMap { line in
            guard let match = line.wholeMatch(of: #/Current (.+?): (\d+(?:\.\d+)?)% used(?: · (?!resets ).+?)?(?: · resets (.+?))?(?: \([^()]*/[^()]*\))?/#),
                  let percent = Double(match.2) else { return nil }
            let name = String(match.1).replacingOccurrences(of: " (all models)", with: "")
            return UsageWindow(
                title: name.prefix(1).uppercased() + name.dropFirst(),
                percentUsed: percent,
                resets: match.3.map(String.init)
            )
        }
    }

    static func parseAntigravity(_ report: String, format: (Date) -> String = shortDate) -> [UsageWindow] {
        report.split(separator: "\n").compactMap { line in
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard fields.count >= 3, fields[2].hasSuffix("%"), let remaining = Double(fields[2].dropLast()) else { return nil }
            let group = fields[0].replacing(/\ models$/.ignoresCase(), with: "")
            let period = switch fields[1] {
            case "Weekly Limit Remaining": "Week"
            case "Five Hour Limit Remaining": "5 hours"
            default: fields[1].replacing(" Limit Remaining", with: "")
            }
            let resets = fields.count > 3 ? try? Date(fields[3], strategy: .iso8601) : nil
            return UsageWindow(title: "\(group) · \(period)", percentUsed: 100 - remaining, resets: resets.map(format))
        }
    }

    static func parseCodex(_ reply: CodexReply, format: (Date) -> String = shortDate) -> [UsageWindow] {
        let main = "codex"
        let others = (reply.result.rateLimitsByLimitId ?? [:]).filter { $0.key != main }.sorted { $0.key < $1.key }
        let limits = [(name: String?.none, limit: reply.result.rateLimitsByLimitId?[main] ?? reply.result.rateLimits)]
            + others.map { (name: $0.value.limitName ?? $0.key, limit: $0.value) }
        return limits.flatMap { name, limit in
            [limit.primary, limit.secondary].compactMap { $0 }.map { window in
                let period = period(minutes: window.windowDurationMins)
                return UsageWindow(
                    title: name.map { "\($0) · \(period)" } ?? period,
                    percentUsed: window.usedPercent,
                    resets: window.resetsAt.map { format(Date(timeIntervalSince1970: $0)) }
                )
            }
        }
    }

    private static func period(minutes: Int?) -> String {
        switch minutes {
        case nil: "Limit"
        case 10080: "Week"
        case 43200: "Month"
        case let minutes? where minutes >= 1440: "\(minutes / 1440) days"
        case let minutes?: "\(max(minutes / 60, 1)) hours"
        }
    }

    static func shortDate(_ date: Date) -> String {
        date.timeIntervalSinceNow < 24 * 60 * 60
            ? date.formatted(date: .omitted, time: .shortened)
            : date.formatted(.dateTime.month(.abbreviated).day())
    }
}

@MainActor
@Observable
final class UsageStore: Identifiable {
    nonisolated static let supported: [AgentIntegration] = [.claudeCode, .codex, .antigravity]

    static let staleAfter: TimeInterval = 5 * 60

    private(set) var windows: [UsageWindow] = []
    private(set) var problem: String?
    private(set) var updatedAt: Date?
    private(set) var isLoading = false

    let integration: AgentIntegration
    @ObservationIgnored private let load: @Sendable () async throws -> [UsageWindow]

    init(_ integration: AgentIntegration, load: (@Sendable () async throws -> [UsageWindow])? = nil) {
        self.integration = integration
        self.load = load ?? { try await UsageCLI.windows(integration) }
    }

    nonisolated var id: AgentIntegration { integration }

    func refreshIfStale(now: Date = .now) async {
        if let updatedAt, now.timeIntervalSince(updatedAt) < Self.staleAfter { return }
        await refresh()
    }

    func refresh() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let found = try await load()
            problem = found.isEmpty ? "No plan limits reported. They need a \(integration.name) subscription." : nil
            windows = found
        } catch {
            problem = error.localizedDescription
        }
        updatedAt = .now
    }
}
