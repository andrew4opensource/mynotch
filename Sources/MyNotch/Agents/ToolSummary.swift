import Foundation

enum ToolSummary {
    enum Style {
        case plain
        case labelled(String)
        case file(String)
    }

    typealias Rule = (key: String, style: Style)

    static func text(tool: String, input: [String: Any], rules: [String: Rule]) -> String {
        guard let rule = rules[tool], let value = input[rule.key] as? String else { return line(tool, fallback: tool) }
        let text = switch rule.style {
        case .plain: value
        case let .labelled(verb): "\(verb) \(value)"
        case let .file(verb): "\(verb) \(URL(filePath: value).lastPathComponent)"
        }
        return line(text, fallback: tool)
    }

    static func line(_ text: String, fallback: String) -> String {
        let first = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? fallback
        return DisplayText.revealingHiddenCharacters(String(first.prefix(120)))
    }
}
