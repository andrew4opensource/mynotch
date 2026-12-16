import AppKit
import SwiftUI

struct ClipboardSettingsView: View {
    let settings: AppSettings
    let store: ClipboardStore

    @State private var access: NSPasteboard.AccessBehavior = .default
    @State private var isConfirmingClear = false

    var body: some View {
        @Bindable var settings = settings
        Section("History") {
            Toggle("Keep clipboard history", isOn: $settings.clipboardEnabled)
            Text("Text, links and images are stored unencrypted on this Mac only, for 7 days or up to 200 items. Items that password managers mark as concealed or temporary are skipped.")
                .foregroundStyle(.secondary)
            LabeledContent("\(store.items.count) items stored") {
                if isConfirmingClear {
                    Button("Cancel") { isConfirmingClear = false }
                    Button("Clear Everything", role: .destructive) {
                        store.clear()
                        isConfirmingClear = false
                    }
                } else {
                    Button("Clear Clipboard History") { isConfirmingClear = true }
                        .disabled(store.items.isEmpty)
                }
            }
        }
        Section("Permission") {
            LabeledContent("Reading what other apps copy") { status }
        }
        .task {
            while !Task.isCancelled {
                access = store.accessBehavior
                try? await Task.sleep(for: .seconds(2))
            }
        }
        Section("Never save copies made in") {
            ForEach(settings.excludedClipboardApps, id: \.self) { id in
                LabeledContent {
                    Button {
                        settings.excludedClipboardApps.removeAll { $0 == id }
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Stop excluding \(name(id))")
                } label: {
                    HStack(spacing: 8) {
                        ProductIcon(bundleID: id, size: 20)
                        Text(name(id))
                    }
                }
            }
            Button("Add App…", action: addApp)
        }
    }

    @ViewBuilder private var status: some View {
        switch access {
        case .alwaysDeny:
            Label("Denied in System Settings", systemImage: "xmark.circle.fill").foregroundStyle(.red)
        case .ask:
            Label("macOS asks each time", systemImage: "questionmark.circle").foregroundStyle(.orange)
        default:
            Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        }
    }

    private func name(_ bundleID: String) -> String {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
            .map { FileManager.default.displayName(atPath: $0.path) }
            ?? Self.uninstalledNames[bundleID]
            ?? bundleID
    }

    private static let uninstalledNames = [
        "com.apple.Passwords": "Passwords",
        "com.apple.keychainaccess": "Keychain Access",
        "com.1password.1password": "1Password",
        "com.agilebits.onepassword7": "1Password 7",
        "com.bitwarden.desktop": "Bitwarden",
        "org.keepassxc.keepassxc": "KeePassXC",
    ]

    private func addApp() {
        FilePicker.choose(types: [.application], directories: false, message: "Choose apps to leave out of clipboard history") { urls in
            let ids = urls.compactMap { Bundle(url: $0)?.bundleIdentifier }
            settings.excludedClipboardApps += ids.filter { !settings.excludedClipboardApps.contains($0) }
        }
    }
}
