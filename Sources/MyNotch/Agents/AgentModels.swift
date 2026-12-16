import Foundation

struct AgentHost: Equatable, Sendable {
    var bundleID: String?
    var termProgram: String?
    var pid: Int32?
    var tty: String?
}

struct AgentSessionKey: Hashable, Sendable {
    var agent: String
    var id: String
}

enum AgentState: Int, Comparable, Sendable {
    case idle, working, waiting, needsApproval

    static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

struct AgentSession: Identifiable, Equatable, Sendable {
    let key: AgentSessionKey
    var cwd: String
    var state: AgentState = .idle
    var action = ""
    var host = AgentHost()
    var updatedAt: Date

    var id: AgentSessionKey { key }

    var project: String {
        cwd.isEmpty ? key.agent : URL(filePath: cwd).lastPathComponent
    }
}

struct AgentEvent: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case started
        case working(action: String)
        case toolFinished(fingerprint: String)
        case waiting(action: String)
        case turnEnded
        case ended
    }

    var key: AgentSessionKey
    var cwd: String
    var host: AgentHost
    var kind: Kind
    var isSubagent = false
}

struct ApprovalRequest: Identifiable, Equatable, Sendable {
    var id = UUID()
    var key: AgentSessionKey
    var cwd: String
    var host: AgentHost
    var tool: String
    var summary: String
    var detail: String
    var fingerprint: String
    var isSubagent = false

    var project: String {
        cwd.isEmpty ? key.agent : URL(filePath: cwd).lastPathComponent
    }
}

enum ApprovalDecision: String, Sendable {
    case allow, deny
}

enum DisplayText {
    // Invisible and direction-overriding characters could make an approved command differ from what was read.
    static func revealingHiddenCharacters(_ text: String) -> String {
        var result = ""
        for scalar in text.unicodeScalars {
            let category = scalar.properties.generalCategory
            if scalar != "\n", scalar != "\t", category == .control || category == .format {
                result += "⟨U+\(String(format: "%04X", scalar.value))⟩"
            } else {
                result.unicodeScalars.append(scalar)
            }
        }
        return result
    }
}
