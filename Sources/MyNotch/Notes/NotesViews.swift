import AppKit
import SwiftUI

enum NotesTextSize: String, CaseIterable, Identifiable {
    case small, medium, large

    var id: String { rawValue }

    var points: CGFloat {
        switch self {
        case .small: 11
        case .medium: 13
        case .large: 15
        }
    }
}

struct NotesWidget: View {
    let store: NotesStore
    let textSize: NotesTextSize
    let holdOpen: (Bool) -> Void

    @FocusState private var isEditing: Bool

    var body: some View {
        @Bindable var store = store
        TextEditor(text: $store.text)
            .focused($isEditing)
            .font(.system(size: textSize.points))
            .scrollContentBackground(.hidden)
            .scrollIndicators(.never)
            .padding(.vertical, 6)
            .padding(.horizontal, 2)
            .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
            .overlay(alignment: .topLeading) {
                if store.text.isEmpty {
                    Text("Notes")
                        .font(.system(size: textSize.points))
                        .foregroundStyle(.tertiary)
                        .padding(.leading, 7)
                        .padding(.top, 6)
                        .allowsHitTesting(false)
                }
            }
            .accessibilityLabel("Notes")
            .padding(.horizontal, 10)
            .onChange(of: isEditing) { holdOpen(isEditing) }
            .onDisappear { holdOpen(false) }
    }
}

struct NotesSettingsView: View {
    let settings: AppSettings
    let store: NotesStore

    @State private var isConfirmingClear = false

    var body: some View {
        @Bindable var settings = settings
        Section("Scratchpad") {
            Picker("Text size", selection: $settings.notesTextSize) {
                ForEach(NotesTextSize.allCases) { size in
                    Text(size.rawValue.capitalized).tag(size)
                }
            }
            Text("One note, saved on this Mac as you type.")
                .foregroundStyle(.secondary)
            LabeledContent("\(store.text.count) characters") {
                Button("Copy All") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(store.text, forType: .string)
                }
                if isConfirmingClear {
                    Button("Cancel") { isConfirmingClear = false }
                    Button("Erase Note", role: .destructive) {
                        store.text = ""
                        isConfirmingClear = false
                    }
                } else {
                    Button("Erase…") { isConfirmingClear = true }
                        .disabled(store.text.isEmpty)
                }
            }
        }
    }
}
