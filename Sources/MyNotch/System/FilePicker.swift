import AppKit
import UniformTypeIdentifiers

@MainActor
enum FilePicker {
    private static var current: NSOpenPanel?

    static func choose(
        types: [UTType],
        directories: Bool,
        message: String,
        completion: @escaping @MainActor ([URL]) -> Void
    ) {
        if let current {
            NSApp.activate()
            current.makeKeyAndOrderFront(nil)
            completion([])
            return
        }
        let panel = NSOpenPanel()
        panel.message = message
        panel.allowedContentTypes = types
        panel.canChooseDirectories = directories
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(filePath: "/Applications")
        // Above the notch panel, which would otherwise cover the top of the picker.
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 4)
        current = panel
        NSApp.activate()
        panel.begin { response in
            let urls = response == .OK ? panel.urls : []
            MainActor.assumeIsolated {
                current = nil
                completion(urls)
            }
        }
    }
}
