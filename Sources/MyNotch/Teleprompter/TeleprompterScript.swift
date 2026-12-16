import AppKit
import CoreText

struct TeleprompterScript: Identifiable, Codable, Equatable {
    var id = UUID()
    var text = ""

    var title: String {
        text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty } ?? "New script"
    }

    var wordCount: Int {
        text.split(whereSeparator: \.isWhitespace).count
    }
}

enum TeleprompterTextSize: String, CaseIterable, Identifiable {
    case small, medium, large

    var id: String { rawValue }

    var points: CGFloat {
        switch self {
        case .small: 13
        case .medium: 16
        case .large: 20
        }
    }

    var rowHeight: CGFloat { (points * 1.4).rounded() }

    var font: NSFont { .systemFont(ofSize: points, weight: .semibold) }
}

enum TeleprompterLayout {
    static let visibleRows = 5

    static func lines(_ text: String, width: CGFloat, font: NSFont) -> [String] {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: .newlines)
            .flatMap { wrap($0, width: width, font: font) }
    }

    private static func wrap(_ paragraph: String, width: CGFloat, font: NSFont) -> [String] {
        guard !paragraph.isEmpty else { return [""] }
        let string = NSAttributedString(string: paragraph, attributes: [.font: font])
        let typesetter = CTTypesetterCreateWithAttributedString(string)
        var lines: [String] = []
        var start = 0
        while start < string.length {
            let count = max(CTTypesetterSuggestLineBreak(typesetter, start, Double(width)), 1)
            let line = string.attributedSubstring(from: NSRange(location: start, length: count)).string
            lines.append(line.trimmingCharacters(in: .whitespaces))
            start += count
        }
        return lines
    }
}
