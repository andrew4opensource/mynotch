import Foundation

struct TranscriptSegment: Codable, Equatable, Sendable {
    var start: Double
    var end: Double
    var text: String
}

enum TranscriptionEngine: String, CaseIterable, Identifiable, Codable, Sendable {
    case apple, whisper

    var id: String { rawValue }

    var title: String {
        switch self {
        case .apple: "Apple"
        case .whisper: "Whisper"
        }
    }

    var other: TranscriptionEngine { self == .apple ? .whisper : .apple }
}

struct Transcript: Codable, Equatable, Sendable {
    var engine: TranscriptionEngine
    var language: String
    var segments: [TranscriptSegment]
    var createdAt: Date

    var text: String {
        segments.map(\.text).joined(separator: " ")
    }
}

enum SubtitleFormat: String, CaseIterable, Identifiable, Sendable {
    case srt, vtt, txt

    var id: String { rawValue }

    var title: String { rawValue.uppercased() }

    func render(_ segments: [TranscriptSegment]) -> String {
        switch self {
        case .txt:
            return segments.map(\.text).joined(separator: "\n") + "\n"
        case .srt:
            return SubtitleCues.make(from: segments).enumerated().map { index, cue in
                "\(index + 1)\n\(Self.stamp(cue.start, separator: ",")) --> \(Self.stamp(cue.end, separator: ","))\n\(cue.text)\n"
            }.joined(separator: "\n")
        case .vtt:
            let body = SubtitleCues.make(from: segments).map { cue in
                "\(Self.stamp(cue.start, separator: ".")) --> \(Self.stamp(cue.end, separator: "."))\n\(cue.text)\n"
            }.joined(separator: "\n")
            return "WEBVTT\n\n" + body
        }
    }

    static func stamp(_ seconds: Double, separator: String) -> String {
        let milliseconds = Int((max(0, seconds) * 1000).rounded())
        return String(format: "%02d:%02d:%02d%@%03d", milliseconds / 3_600_000, milliseconds / 60_000 % 60, milliseconds / 1000 % 60, separator, milliseconds % 1000)
    }
}

enum SubtitleCues {
    static let lineLength = 42
    static let cueLength = 84
    static let minimumDuration = 0.8

    struct Cue: Equatable {
        var start: Double
        var end: Double
        var text: String
    }

    static func make(from segments: [TranscriptSegment]) -> [Cue] {
        var cues: [Cue] = []
        for segment in segments {
            let words = segment.text.split(whereSeparator: \.isWhitespace).map(String.init)
            guard !words.isEmpty else { continue }
            let chunks = chunk(words)
            let totalCharacters = Double(chunks.reduce(0) { $0 + $1.joined(separator: " ").count })
            let span = max(segment.end - segment.start, minimumDuration)
            var cursor = segment.start
            for chunk in chunks {
                let share = Double(chunk.joined(separator: " ").count) / totalCharacters
                let end = cursor + span * share
                cues.append(Cue(start: cursor, end: end, text: wrap(chunk)))
                cursor = end
            }
        }
        for index in cues.indices.dropLast() where cues[index].end > cues[index + 1].start {
            cues[index].end = max(cues[index].start + 0.2, cues[index + 1].start)
        }
        return cues
    }

    private static func chunk(_ words: [String]) -> [[String]] {
        var chunks: [[String]] = [[]]
        var length = 0
        for word in words {
            let added = word.count + (chunks[chunks.count - 1].isEmpty ? 0 : 1)
            if length + added > cueLength, !chunks[chunks.count - 1].isEmpty {
                chunks.append([word])
                length = word.count
            } else {
                chunks[chunks.count - 1].append(word)
                length += added
            }
        }
        return chunks
    }

    private static func wrap(_ words: [String]) -> String {
        let single = words.joined(separator: " ")
        guard single.count > lineLength else { return single }
        var best = 1
        var bestBalance = Int.max
        for split in 1..<words.count {
            let first = words[..<split].joined(separator: " ").count
            let second = single.count - first - 1
            let balance = abs(first - second)
            if first <= lineLength, second <= lineLength, balance < bestBalance {
                best = split
                bestBalance = balance
            }
        }
        return words[..<best].joined(separator: " ") + "\n" + words[best...].joined(separator: " ")
    }
}
