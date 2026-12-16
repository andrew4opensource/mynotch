import AppKit
import SwiftUI

// Brand icons are read from the installed app at run time, so no brand artwork ships in this repository.
@MainActor
enum InstalledAppIcon {
    static let claude = "com.anthropic.claudefordesktop"
    static let calendar = "com.apple.iCal"

    private static var cache: [String: NSImage] = [:]

    static func image(bundleID: String) -> NSImage? {
        if let image = cache[bundleID] { return image }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        let image = NSWorkspace.shared.icon(forFile: url.path)
        cache[bundleID] = image
        return image
    }

    static func bundleID(forAgent agent: String) -> String? {
        agent == ClaudeCodeAdapter.agent ? claude : nil
    }
}

struct ProductIcon: View {
    let bundleID: String?
    var fallback = "app.dashed"
    let size: CGFloat

    var body: some View {
        Group {
            if let image = bundleID.flatMap(InstalledAppIcon.image(bundleID:)) {
                Image(nsImage: image)
                    .resizable()
            } else {
                Image(systemName: fallback)
                    .resizable()
                    .scaledToFit()
                    .padding(size * 0.1)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct AgentIcon: View {
    let agent: String
    let size: CGFloat

    var body: some View {
        ProductIcon(bundleID: InstalledAppIcon.bundleID(forAgent: agent), fallback: "sparkles", size: size)
    }
}

struct ShortcutLabel: View {
    let hotKey: HotKey

    var body: some View {
        HStack(spacing: 1) {
            Image(systemName: "control")
            Image(systemName: "option")
            Text(hotKey.key)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Control Option \(hotKey.key)")
    }
}
