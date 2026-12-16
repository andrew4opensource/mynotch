import Foundation

struct HTTPRequest: Equatable, Sendable {
    static let maximumSize = 8 * 1024 * 1024

    var method: String
    var path: String
    var headers: [String: String]
    var body: Data

    enum ParseResult: Equatable {
        case incomplete
        case invalid
        case complete(HTTPRequest)
    }

    static func parse(_ data: Data) -> ParseResult {
        guard data.count <= maximumSize else { return .invalid }
        guard let separator = data.range(of: Data("\r\n\r\n".utf8)) else { return .incomplete }
        guard let head = String(data: data[data.startIndex..<separator.lowerBound], encoding: .utf8) else {
            return .invalid
        }
        var lines = head.components(separatedBy: "\r\n")
        let requestLine = lines.removeFirst().split(separator: " ")
        guard requestLine.count == 3 else { return .invalid }

        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { continue }
            headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }

        guard let length = Int(headers["content-length"] ?? "0"), (0...maximumSize).contains(length) else {
            return .invalid
        }
        let body = data[separator.upperBound...]
        guard body.count >= length else { return .incomplete }
        return .complete(HTTPRequest(
            method: String(requestLine[0]),
            path: String(requestLine[1]),
            headers: headers,
            body: Data(body.prefix(length))
        ))
    }

    var host: AgentHost {
        func value(_ name: String) -> String? {
            headers[name].flatMap { $0.isEmpty || $0 == "??" ? nil : $0 }
        }
        return AgentHost(
            bundleID: value("x-bundle-id"),
            termProgram: value("x-term-program"),
            pid: value("x-agent-pid").flatMap { Int32($0) },
            tty: value("x-tty")
        )
    }
}
