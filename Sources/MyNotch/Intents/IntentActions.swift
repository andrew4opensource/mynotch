import Foundation

@MainActor
final class IntentActions {
    static var current: IntentActions?

    let coordinator: NotchCoordinator
    let music: MusicStore
    let widgets: WidgetStores
    let tray: TrayStore
    let openSettings: () -> Void

    init(coordinator: NotchCoordinator, music: MusicStore, widgets: WidgetStores, tray: TrayStore, openSettings: @escaping () -> Void) {
        self.coordinator = coordinator
        self.music = music
        self.widgets = widgets
        self.tray = tray
        self.openSettings = openSettings
    }

    // Spotlight launches a closed app and delivers the intent before applicationDidFinishLaunching has finished.
    static func resolve() async throws -> IntentActions {
        for _ in 0..<100 {
            if let current { return current }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw IntentError.notReady
    }
}

enum IntentError: Error, CustomLocalizedStringResourceConvertible {
    case notReady

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .notReady: "mynotch is still starting. Try again in a moment."
        }
    }
}
