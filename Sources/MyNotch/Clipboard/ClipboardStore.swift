import AppKit
import CryptoKit
import Observation

enum ClipboardAccess {
    case allowed, asks, denied
}

@MainActor
@Observable
final class ClipboardStore {
    private(set) var items: [ClipboardItem] = []

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let directory: URL
    @ObservationIgnored private let pasteboard: NSPasteboard
    @ObservationIgnored private let frontmostApp: () -> String?
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var changeCount: Int
    @ObservationIgnored private var recentApps: Set<String> = []
    @ObservationIgnored private var poller: Task<Void, Never>?
    @ObservationIgnored private var activationObserver: NSObjectProtocol?

    private static let sourceType = NSPasteboard.PasteboardType("org.nspasteboard.source")

    nonisolated static var defaultDirectory: URL {
        URL.applicationSupportDirectory.appending(path: "mynotch/Clipboard", directoryHint: .isDirectory)
    }

    init(
        settings: AppSettings,
        directory: URL = ClipboardStore.defaultDirectory,
        pasteboard: NSPasteboard = .general,
        frontmostApp: @escaping () -> String? = { NSWorkspace.shared.frontmostApplication?.bundleIdentifier },
        now: @escaping () -> Date = { .now }
    ) {
        self.settings = settings
        self.directory = directory
        self.pasteboard = pasteboard
        self.frontmostApp = frontmostApp
        self.now = now
        changeCount = pasteboard.changeCount
        load()
    }

    var accessStatus: ClipboardAccess {
        guard #available(macOS 15.4, *) else { return .allowed }
        switch pasteboard.accessBehavior {
        case .alwaysDeny: return .denied
        case .ask: return .asks
        default: return .allowed
        }
    }

    func start() {
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let id = app?.bundleIdentifier
            MainActor.assumeIsolated { self?.noteActivation(id) }
        }
        applySettings()
    }

    func stop() {
        poller?.cancel()
        poller = nil
        if let activationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(activationObserver)
        }
        activationObserver = nil
    }

    func applySettings() {
        poller?.cancel()
        poller = nil
        // Whatever was copied while history was off stays out of it.
        changeCount = pasteboard.changeCount
        recentApps = Set([frontmostApp()].compactMap { $0 })
        guard settings.clipboardEnabled else { return }
        poller = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500), tolerance: .milliseconds(100))
                guard !Task.isCancelled else { return }
                self?.poll()
            }
        }
    }

    func noteActivation(_ bundleID: String?) {
        if let bundleID { recentApps.insert(bundleID) }
    }

    func poll() {
        prune()
        let current = frontmostApp()
        // The copy happened at some point since the last poll, so every app in front during that time is a suspect.
        let suspects = recentApps.union([current].compactMap { $0 })
        recentApps = Set([current].compactMap { $0 })
        guard pasteboard.changeCount != changeCount else { return }
        changeCount = pasteboard.changeCount
        guard settings.clipboardEnabled else { return }

        let types = Set((pasteboard.types ?? []) + (pasteboard.pasteboardItems ?? []).flatMap(\.types))
        guard types.allSatisfy({ !ClipboardPolicy.privateTypes.contains($0.rawValue) }) else { return }
        let declared = types.contains(Self.sourceType) ? pasteboard.string(forType: Self.sourceType) : nil
        let excluded = Set(settings.excludedClipboardApps)
        guard excluded.isDisjoint(with: suspects), declared.map({ !excluded.contains($0) }) ?? true else { return }
        capture(types: types, source: declared ?? current)
    }

    func copy(_ item: ClipboardItem) {
        let png = imageURL(item).flatMap { try? Data(contentsOf: $0) }
        if item.kind == .image, png == nil { return }
        pasteboard.clearContents()
        if let png {
            pasteboard.setData(png, forType: .png)
        } else if let text = item.text {
            pasteboard.setString(text, forType: .string)
        }
        changeCount = pasteboard.changeCount
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        var moved = items.remove(at: index)
        moved.date = now()
        items.insert(moved, at: 0)
        save()
    }

    func remove(_ id: ClipboardItem.ID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        deleteImage(items.remove(at: index))
        save()
    }

    func clear() {
        items = []
        changeCount = pasteboard.changeCount
        try? FileManager.default.removeItem(at: directory)
    }

    func prune() {
        let kept = ClipboardPolicy.pruned(items, at: now())
        guard kept.count != items.count else { return }
        let keptIDs = Set(kept.map(\.id))
        items.filter { !keptIDs.contains($0.id) }.forEach(deleteImage)
        items = kept
        save()
    }

    func imageURL(_ item: ClipboardItem) -> URL? {
        item.imageName.map { directory.appending(path: $0) }
    }

    private func capture(types: Set<NSPasteboard.PasteboardType>, source: String?) {
        // Copied files belong to the Tray, and their names and icons are not worth keeping here.
        guard !types.contains(.fileURL) else { return }
        let text = types.contains(.string) ? pasteboard.string(forType: .string) : nil
        let link = text.flatMap(TrayDrop.webLink)
        let imageType = [NSPasteboard.PasteboardType.png, .tiff].first(where: types.contains)

        // Office apps add a picture of copied text, while browsers add the address of a copied image.
        if let imageType, text == nil || link != nil, let png = pngData(imageType) {
            let digest = SHA256.hash(data: png).map { String(format: "%02x", $0) }.joined()
            add(ClipboardItem(kind: .image, imageDigest: digest, date: now(), sourceApp: source), image: png)
        } else if let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  text.utf8.count <= ClipboardPolicy.maxTextBytes {
            add(ClipboardItem(kind: link == nil ? .text : .link, text: text, date: now(), sourceApp: source))
        }
    }

    private func pngData(_ type: NSPasteboard.PasteboardType) -> Data? {
        guard let data = pasteboard.data(forType: type), data.count <= ClipboardPolicy.maxImageBytes else { return nil }
        if type == .png { return data }
        return NSBitmapImageRep(data: data)?.representation(using: .png, properties: [:])
    }

    private func add(_ item: ClipboardItem, image: Data? = nil) {
        var item = item
        if let index = items.firstIndex(where: { $0.hasSameContent(as: item) }) {
            item.id = items.remove(at: index).id
        }
        prepareDirectory()
        if let image, let url = imageURL(item) {
            guard write(image, to: url) else { return }
        }
        items.insert(item, at: 0)
        let kept = ClipboardPolicy.pruned(items, at: now())
        items.dropFirst(kept.count).forEach(deleteImage)
        items = kept
        save()
    }

    private func load() {
        guard let data = try? Data(contentsOf: indexURL),
              let saved = try? JSONDecoder().decode([ClipboardItem].self, from: data) else { return }
        items = saved
        prune()
        let wanted = Set(items.compactMap(\.imageName))
        let files = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        for file in files where file.hasSuffix(".png") && !wanted.contains(file) {
            try? FileManager.default.removeItem(at: directory.appending(path: file))
        }
    }

    private var indexURL: URL { directory.appending(path: "history.json") }

    private func prepareDirectory() {
        try? FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
        )
        var url = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }

    private func save() {
        prepareDirectory()
        guard let data = try? JSONEncoder().encode(items) else { return }
        _ = write(data, to: indexURL)
    }

    private func write(_ data: Data, to url: URL) -> Bool {
        do {
            try data.write(to: url, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            return true
        } catch {
            NSLog("mynotch could not save clipboard history: \(error.localizedDescription)")
            return false
        }
    }

    private func deleteImage(_ item: ClipboardItem) {
        if let url = imageURL(item) {
            try? FileManager.default.removeItem(at: url)
        }
    }
}
