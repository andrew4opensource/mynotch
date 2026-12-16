import Foundation

enum VoiceLanguage: String, CaseIterable, Identifiable, Sendable {
    case indonesian = "id"
    case english = "en"

    var id: String { rawValue }

    var code: String { rawValue.uppercased() }

    var name: String {
        switch self {
        case .indonesian: "Indonesian"
        case .english: "English"
        }
    }

    var locale: Locale {
        switch self {
        case .indonesian: Locale(identifier: "id-ID")
        case .english: Locale(identifier: "en-US")
        }
    }
}

enum TranscriptSource: String, Codable {
    case none, apple, whisper
}

struct VoiceNote: Identifiable, Codable, Equatable {
    var id = UUID()
    var createdAt = Date.now
    var duration: TimeInterval = 0
    var text = ""
    var source = TranscriptSource.none
    var isEdited = false

    var title: String {
        text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty }
            ?? "Voice note, \(createdAt.formatted(date: .abbreviated, time: .shortened))"
    }

    var fileName: String {
        let safe = title
            .components(separatedBy: CharacterSet(charactersIn: "/:\\").union(.controlCharacters))
            .joined(separator: " ")
        let trimmed = String(safe.prefix(60)).trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        return trimmed.isEmpty ? "Voice note" : trimmed
    }
}
