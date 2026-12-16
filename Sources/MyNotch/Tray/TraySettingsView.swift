import AppKit
import SwiftUI

struct TraySettingsView: View {
    let settings: AppSettings
    let store: TrayStore

    var body: some View {
        @Bindable var settings = settings
        Section("Dragging") {
            Toggle("Open the Tray when something is dragged to the notch", isOn: $settings.openTrayOnDrag)
            Toggle("Remove items after dragging them out", isOn: $settings.removeAfterDragOut)
        }
        Section("Items") {
            LabeledContent("In the Tray: \(store.items.count)") {
                Button("Clear Tray") { store.clear() }
                    .disabled(store.items.isEmpty)
            }
            Text("The Tray remembers where your files are and never copies them. Removing an item leaves the file alone. Dragging a file out to a folder may move it, as in Finder.")
                .foregroundStyle(.secondary)
        }
        .onAppear { store.refresh() }
        Section("Link downloads") {
            ToolRow(name: "yt-dlp")
            ToolRow(name: "ffmpeg")
            Text("Pasted links are downloaded with yt-dlp and ffmpeg, which you install yourself: brew install yt-dlp ffmpeg. Changes apply after restarting mynotch.")
                .foregroundStyle(.secondary)
        }
    }
}

private struct ToolRow: View {
    let name: String

    @State private var found: URL?
    @State private var hasOverride = false

    var body: some View {
        LabeledContent(name) {
            HStack {
                Text(found?.path ?? "Not found")
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Button("Choose") { choose() }
                if hasOverride {
                    Button("Reset") {
                        UserDefaults.standard.removeObject(forKey: Tools.overrideKey(name))
                        refresh()
                    }
                }
            }
        }
        .onAppear(perform: refresh)
    }

    private func refresh() {
        found = Tools.locate(name)
        hasOverride = UserDefaults.standard.string(forKey: Tools.overrideKey(name)) != nil
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.message = "Choose the \(name) program"
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        UserDefaults.standard.set(url.path, forKey: Tools.overrideKey(name))
        refresh()
    }
}
