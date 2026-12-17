import SwiftUI

struct FeaturesSettingsView: View {
    let settings: AppSettings

    private let toggleableTabs: [NotchTab] = [.tray, .agents, .clipboard, .teleprompter, .voice, .record]

    var body: some View {
        Section("Home") {
            ForEach(HomeWidget.allCases, id: \.self) { widget in
                Toggle(widget.title, isOn: Binding(
                    get: { settings.isShown(widget) },
                    set: { settings.setShown(widget, $0) }
                ))
            }
        }
        Section("Tabs") {
            ForEach(toggleableTabs) { tab in
                Toggle(tab.title, isOn: Binding(
                    get: { settings.isShown(tab) },
                    set: { settings.setShown(tab, $0) }
                ))
            }
        }
        Section("Games") {
            ForEach(GameID.allCases) { game in
                Toggle(game.title, isOn: Binding(
                    get: { settings.isShown(game) },
                    set: { settings.setShown(game, $0) }
                ))
            }
        }
        Section {
            Text("At least one feature stays on, so the notch always has something to show.")
                .foregroundStyle(.secondary)
        }
    }
}
