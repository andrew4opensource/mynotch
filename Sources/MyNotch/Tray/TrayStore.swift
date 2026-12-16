import Foundation
import Observation

struct TrayItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var url: URL
    var bookmark: Data?
    var title: String?
    var isAvailable = true

    private enum CodingKeys: String, CodingKey {
        case id, url, bookmark, title
    }

    var isFile: Bool { url.isFileURL }

    var name: String {
        if isFile { return url.lastPathComponent }
        if let title, !title.isEmpty { return title }
        let path = url.path == "/" ? "" : url.path
        return url.host().map { $0 + path } ?? url.absoluteString
    }
}

@MainActor
@Observable
final class TrayStore {
    private static let key = "trayItems"

    private(set) var items: [TrayItem]
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        items = defaults.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode([TrayItem].self, from: $0) } ?? []
        refresh()
    }

    func add(_ urls: [URL], title: String? = nil) {
        refresh()
        let added = urls.compactMap { item(for: $0, title: urls.count == 1 ? title : nil) }
        var seen = Set<String>()
        let unique = added.filter { seen.insert(identity($0.url)).inserted }
        guard !unique.isEmpty else { return }
        items = unique + items.filter { !seen.contains(identity($0.url)) }
        save()
    }

    func remove(_ id: TrayItem.ID) {
        items.removeAll { $0.id == id }
        save()
    }

    func clear() {
        items = []
        save()
    }

    func refresh() {
        let current = items.compactMap(resolved)
        guard current != items else { return }
        items = current
        save()
    }

    private func item(for url: URL, title: String?) -> TrayItem? {
        guard url.isFileURL else {
            return url.scheme == nil ? nil : TrayItem(url: url, title: title)
        }
        let file = url.standardizedFileURL
        guard let bookmark = try? file.bookmarkData() else { return nil }
        return TrayItem(url: file, bookmark: bookmark)
    }

    private func resolved(_ item: TrayItem) -> TrayItem? {
        guard item.isFile else { return item }
        var item = item
        var isStale = false
        if let bookmark = item.bookmark,
           let url = try? URL(
               resolvingBookmarkData: bookmark,
               options: [.withoutUI, .withoutMounting],
               bookmarkDataIsStale: &isStale
           ),
           !Self.isMissing(url) {
            if Self.isInTrash(url) { return nil }
            let moved = url.path != item.url.path
            item.url = url
            if moved || isStale { item.bookmark = (try? url.bookmarkData()) ?? item.bookmark }
            item.isAvailable = true
            return item
        }
        if !Self.isMissing(item.url) {
            item.bookmark = (try? item.url.bookmarkData()) ?? item.bookmark
            item.isAvailable = true
            return item
        }
        // A file on a disconnected drive is not deleted, so it waits for the drive to come back.
        guard Self.isOnUnmountedVolume(item.url) else { return nil }
        item.isAvailable = false
        return item
    }

    private func identity(_ url: URL) -> String {
        url.isFileURL ? url.resolvingSymlinksInPath().path : url.absoluteString
    }

    private func save() {
        defaults.set(try? JSONEncoder().encode(items), forKey: Self.key)
    }

    // Only "no such file" counts as deleted: a permission error must not throw items away.
    nonisolated static func isMissing(_ url: URL) -> Bool {
        var info = stat()
        guard lstat(url.path, &info) != 0 else { return false }
        return errno == ENOENT || errno == ENOTDIR
    }

    nonisolated static func isInTrash(_ url: URL) -> Bool {
        url.pathComponents.contains { $0 == ".Trash" || $0 == ".Trashes" }
    }

    nonisolated static func isOnUnmountedVolume(_ url: URL) -> Bool {
        let parts = url.pathComponents
        guard parts.count > 2, parts[1] == "Volumes" else { return false }
        return isMissing(URL(filePath: "/Volumes/\(parts[2])"))
    }
}
