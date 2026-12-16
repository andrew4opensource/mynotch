import AppKit
import SwiftUI

struct PlayerSettingsView: View {
    let settings: AppSettings

    @State private var permissions: [ScriptablePlayer: AutomationPermission] = [:]

    var body: some View {
        @Bindable var settings = settings
        Section("Now Playing") {
            Toggle("Read what any app is playing, including browsers", isOn: $settings.universalNowPlaying)
            Text("Uses an unofficial macOS interface that an update could break. Apple Music and Spotify keep working through the permissions below.")
                .foregroundStyle(.secondary)
            Toggle("Show music in the closed notch", isOn: $settings.musicActivity)
            Toggle("Move the wave with the audio", isOn: $settings.audioWave)
                .disabled(!settings.musicActivity)
            Text("Needs System Audio Recording, and macOS shows its recording indicator while the wave is on screen. The sound is only measured, never saved. Without permission the wave animates on its own.")
                .foregroundStyle(.secondary)
            Button("Open System Settings") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
            }
        }
        Section("Lyrics") {
            Toggle("Look up synced lyrics online", isOn: $settings.lyricsLookup)
            Text("Sends the title, artist, album and length of what is playing to lrclib.net. This can include browser videos that name an artist.")
                .foregroundStyle(.secondary)
            Toggle("Show the current line in the closed notch", isOn: $settings.closedLyrics)
                .disabled(!settings.lyricsLookup || !settings.musicActivity)
        }
        Section("Permissions") {
            ForEach(ScriptablePlayer.allCases, id: \.self) { player in
                row(player)
            }
        }
        .task {
            while !Task.isCancelled {
                for player in ScriptablePlayer.allCases {
                    permissions[player] = await player.permission(ask: false)
                }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func row(_ player: ScriptablePlayer) -> some View {
        LabeledContent {
            if InstalledAppIcon.image(bundleID: player.rawValue) == nil {
                Text("Not installed").foregroundStyle(.secondary)
            } else {
                status(player)
            }
        } label: {
            HStack(spacing: 8) {
                ProductIcon(bundleID: player.rawValue, fallback: "music.note", size: 20)
                Text(player.name)
            }
        }
    }

    @ViewBuilder private func status(_ player: ScriptablePlayer) -> some View {
        switch permissions[player] {
        case .granted:
            Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .denied:
            Label("Denied", systemImage: "xmark.circle.fill").foregroundStyle(.red)
            Button("Open System Settings") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
            }
        case .notDetermined:
            Button("Allow…") {
                Task { permissions[player] = await player.permission(ask: true) }
            }
        case .notRunning:
            Text("Open \(player.name) to check").foregroundStyle(.secondary)
        case nil:
            ProgressView().controlSize(.small)
        }
    }
}
