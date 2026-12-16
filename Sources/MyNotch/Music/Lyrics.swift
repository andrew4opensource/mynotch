import Foundation

struct LyricLine: Equatable, Sendable {
    var time: TimeInterval
    var text: String
}

struct LyricRow: Identifiable, Equatable {
    var id: Int
    var text: String?
    var slot: Int
}

enum LRC {
    static func parse(_ source: String) -> [LyricLine] {
        var lines: [LyricLine] = []
        for row in source.split(whereSeparator: \.isNewline) {
            var rest = Substring(row)
            var times: [TimeInterval] = []
            while let match = rest.prefixMatch(of: /\s*\[(\d+):(\d{1,2}(?:\.\d+)?)\]/) {
                if let minutes = Double(match.1), let seconds = Double(match.2) {
                    times.append(minutes * 60 + seconds)
                }
                rest = rest[match.range.upperBound...]
            }
            let text = rest.trimmingCharacters(in: .whitespaces)
            lines += times.map { LyricLine(time: $0, text: text) }
        }
        return lines.sorted { $0.time < $1.time }
    }

    static func window(at position: TimeInterval, in lines: [LyricLine]) -> [LyricRow] {
        let current = lines.lastIndex { $0.time <= position } ?? -1
        var rows: [LyricRow] = []
        if let previous = lines.indices.last(where: { $0 < current && !lines[$0].text.isEmpty }) {
            rows.append(LyricRow(id: previous, text: lines[previous].text, slot: -1))
        }
        let text = current >= 0 && !lines[current].text.isEmpty ? lines[current].text : nil
        rows.append(LyricRow(id: current, text: text, slot: 0))
        if let next = lines.indices.first(where: { $0 > current && !lines[$0].text.isEmpty }) {
            rows.append(LyricRow(id: next, text: lines[next].text, slot: 1))
        }
        return rows
    }

    static func text(at position: TimeInterval, in lines: [LyricLine]) -> String? {
        guard let line = lines.last(where: { $0.time <= position }), !line.text.isEmpty else { return nil }
        return line.text
    }
}

struct LyricsQuery: Hashable, Sendable {
    // Outside this range it is a clip, a podcast or a video, not something to send to a lyrics database.
    static let songDurations: ClosedRange<TimeInterval> = 30...1200

    var title: String
    var artist: String
    var album: String
    var duration: Int

    init?(track: Track) {
        let artist = track.artist.replacing(/\s+- Topic$/, with: "")
        let title = track.title.replacing(/(?i)\s*[\(\[][^\)\]]*(official|lyric|video|audio)[^\)\]]*[\)\]]/, with: "")
        guard !artist.isEmpty, !title.isEmpty, Self.songDurations.contains(track.duration) else { return nil }
        self.title = title
        self.artist = artist
        album = track.identity.album
        duration = Int(track.duration.rounded())
    }
}

struct LyricsClient: Sendable {
    private struct Record: Decodable {
        var duration: Double?
        var syncedLyrics: String?
    }

    enum Failure: Error {
        case badResponse(Int)
    }

    var load: @Sendable (URLRequest) async throws -> (Data, URLResponse) = {
        try await URLSession.shared.data(for: $0)
    }

    func lyrics(for query: LyricsQuery) async throws -> [LyricLine] {
        var exact = [
            URLQueryItem(name: "track_name", value: query.title),
            URLQueryItem(name: "artist_name", value: query.artist),
            URLQueryItem(name: "duration", value: String(query.duration)),
        ]
        if !query.album.isEmpty {
            exact.append(URLQueryItem(name: "album_name", value: query.album))
        }
        if let data = try await get("get", exact),
           let synced = try JSONDecoder().decode(Record.self, from: data).syncedLyrics {
            return LRC.parse(synced)
        }
        guard let data = try await get("search", Array(exact.prefix(2))) else { return [] }
        let match = try JSONDecoder().decode([Record].self, from: data).first {
            $0.syncedLyrics != nil && abs(($0.duration ?? 0) - Double(query.duration)) <= 3
        }
        return LRC.parse(match?.syncedLyrics ?? "")
    }

    private func get(_ path: String, _ items: [URLQueryItem]) async throws -> Data? {
        var components = URLComponents(string: "https://lrclib.net/api/\(path)")!
        // URLComponents leaves "+" alone, which the server would read as a space.
        components.percentEncodedQuery = items.map { item in
            let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
            return "\(item.name)=\(item.value?.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")"
        }.joined(separator: "&")
        var request = URLRequest(url: components.url!, timeoutInterval: 10)
        request.setValue("mynotch", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await load(request)
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200: return data
        case 404: return nil
        case let status: throw Failure.badResponse(status ?? 0)
        }
    }
}
