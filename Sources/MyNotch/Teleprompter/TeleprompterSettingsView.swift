import SwiftUI

struct TeleprompterSettingsView: View {
    let settings: AppSettings

    var body: some View {
        @Bindable var settings = settings
        Section("Privacy") {
            Toggle("Hide the script from screen sharing and recording", isOn: $settings.hideTeleprompterFromCapture)
            Text("Some capture tools can still record hidden windows. Check yours before relying on this.")
                .foregroundStyle(.secondary)
        }
        Section("Shortcuts, while a script is playing or paused") {
            LabeledContent("Play or pause") { ShortcutLabel(hotKey: HotKeyCenter.playPause) }
            LabeledContent("Faster") { ShortcutLabel(hotKey: HotKeyCenter.faster) }
            LabeledContent("Slower") { ShortcutLabel(hotKey: HotKeyCenter.slower) }
            LabeledContent("Back one line") { ShortcutLabel(hotKey: HotKeyCenter.lineBack) }
            LabeledContent("Forward one line") { ShortcutLabel(hotKey: HotKeyCenter.lineForward) }
        }
    }
}
