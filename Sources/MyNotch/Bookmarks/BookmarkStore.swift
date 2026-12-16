import Foundation
import Observation

struct Bookmark: Codable, Identifiable, Equatable {
    var id = UUID()
    var url: URL
    var title: String
    var fileBookmark: Data?
    var isAvailable = true

    private enum CodingKeys: String, CodingKey {
        case id, url, title, fileBookmark
    }

    var isLink: Bool { !url.isFileURL }
    var isApp: Bool { url.isFileURL && url.pathExtension.lowercased() == "app" }

    static func defaultTitle(_ url: URL) -> String {
        if url.isFileURL {
            let name = FileManager.default.displayName(atPath: url.path)
            return url.pathExtension.lowercased() == "app" ? name.replacingOccurrences(of: ".app", with: "") : name
        }
        guard let host = url.host() else { return url.absoluteString }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    static func link(from text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(where: \.isWhitespace) else { return nil }
        if trimmed.contains("://") || trimmed.lowercased().hasPrefix("mailto:") {
            guard let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(),
                  scheme != "file", scheme != "javascript" else { return nil }
            if ["http", "https"].contains(scheme), url.host()?.isEmpty != false { return nil }
            return url
        }
        guard let url = URL(string: "https://\(trimmed)"), let host = url.host(),
              host == "localhost" || host.contains(".") else { return nil }
        return url
    }
}

@MainActor
@Observable
final class BookmarkStore {
    private static let key = "bookmarks"

    private(set) var items: [Bookmark]
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        items = defaults.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode([Bookmark].self, from: $0) } ?? []
        refresh()
    }

    func add(_ urls: [URL]) {
        for url in urls {
            let url = url.isFileURL ? url.standardizedFileURL : url
            guard !items.contains(where: { $0.url.absoluteString == url.absoluteString }) else { continue }
            let data = url.isFileURL ? try? url.bookmarkData() : nil
            items.append(Bookmark(url: url, title: Bookmark.defaultTitle(url), fileBookmark: data))
        }
        save()
    }

    func rename(_ id: Bookmark.ID, to title: String) {
        guard let index = items.firstIndex(where: { $0.id == id }), items[index].title != title else { return }
        items[index].title = title
        save()
    }

    func remove(_ id: Bookmark.ID) {
        items.removeAll { $0.id == id }
        save()
    }

    func move(_ id: Bookmark.ID, by offset: Int) {
        guard let index = items.firstIndex(where: { $0.id == id }), items.indices.contains(index + offset) else { return }
        items.swapAt(index, index + offset)
        save()
    }

    func refresh() {
        let current = items.map(resolved)
        guard current != items else { return }
        items = current
        save()
    }

    // Unlike the Tray, a missing target stays listed: a bookmark is something the user set up on purpose.
    private func resolved(_ item: Bookmark) -> Bookmark {
        guard item.url.isFileURL else { return item }
        var item = item
        var isStale = false
        if let data = item.fileBookmark,
           let url = try? URL(resolvingBookmarkData: data, options: [.withoutUI, .withoutMounting], bookmarkDataIsStale: &isStale),
           !TrayStore.isMissing(url), !TrayStore.isInTrash(url) {
            if url.path != item.url.path || isStale { item.fileBookmark = (try? url.bookmarkData()) ?? data }
            item.url = url
            item.isAvailable = true
        } else {
            item.isAvailable = !TrayStore.isMissing(item.url)
        }
        return item
    }

    private func save() {
        defaults.set(try? JSONEncoder().encode(items), forKey: Self.key)
    }
}
