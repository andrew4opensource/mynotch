import AppKit

enum BrowserPage {
    private enum Kind {
        case safari
        case chromium

        init?(bundleID: String) {
            switch bundleID {
            case "com.apple.Safari": self = .safari
            case "com.google.Chrome", "com.google.Chrome.canary", "com.brave.Browser", "com.microsoft.edgemac",
                 "company.thebrowser.Browser", "com.vivaldi.Vivaldi", "com.operasoftware.Opera":
                self = .chromium
            default: return nil
            }
        }

        var query: String {
            switch self {
            case .safari: "{URL of current tab of front window, name of current tab of front window}"
            case .chromium: "{URL of active tab of front window, title of active tab of front window}"
            }
        }
    }

    static func supports(_ bundleID: String) -> Bool {
        Kind(bundleID: bundleID) != nil
    }

    // Asking shows the Automation consent prompt the first time and blocks, so this stays off the main actor.
    @concurrent
    static func activeURL(bundleID: String, playing title: String) async -> URL? {
        guard let kind = Kind(bundleID: bundleID),
              !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty else { return nil }
        let source = """
        tell application id "\(bundleID)"
        return \(kind.query)
        end tell
        """
        var error: NSDictionary?
        guard let result = NSAppleScript(source: source)?.executeAndReturnError(&error), error == nil,
              result.numberOfItems == 2,
              let url = result.atIndex(1)?.stringValue.flatMap(URL.init(string:)),
              result.atIndex(2)?.stringValue?.localizedCaseInsensitiveContains(title) == true else { return nil }
        return url
    }
}

@MainActor
enum SiteIcon {
    private static var cache: [String: NSImage] = [:]

    static func image(for page: URL) async -> NSImage? {
        guard let host = page.host(percentEncoded: false), page.scheme == "https" || page.scheme == "http" else {
            return nil
        }
        if let image = cache[host] { return image }
        guard let url = URL(string: "\(page.scheme ?? "https")://\(host)/favicon.ico"),
              let (data, response) = try? await URLSession.shared.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let image = NSImage(data: data) else { return nil }
        cache[host] = image
        return image
    }
}
