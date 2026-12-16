import SwiftUI

struct TeleprompterTabView: View {
    let store: TeleprompterStore
    let play: () -> Void
    let holdOpen: (Bool) -> Void

    @FocusState private var isEditing: Bool
    @State private var pendingDeletion: UUID?

    var body: some View {
        HStack(spacing: 14) {
            sidebar
                .frame(width: 190)
            VStack(spacing: 8) {
                editor
                toolbar
            }
        }
        .padding(.vertical, 12)
        .buttonStyle(.plain)
        .onChange(of: isEditing) { holdOpen(isEditing) }
        .onChange(of: store.selectedID) { pendingDeletion = nil }
        .onDisappear { holdOpen(false) }
    }

    private var sidebar: some View {
        VStack(spacing: 6) {
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(store.scripts) { script in
                        Button {
                            store.selectedID = script.id
                        } label: {
                            Text(script.title)
                                .font(.system(size: 12))
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 8)
                                .frame(height: 24)
                                .background(.white.opacity(store.selectedID == script.id ? 0.14 : 0), in: RoundedRectangle(cornerRadius: 6))
                                .contentShape(Rectangle())
                        }
                        .accessibilityAddTraits(store.selectedID == script.id ? .isSelected : [])
                    }
                }
            }
            Button {
                store.addScript()
                isEditing = true
            } label: {
                Label("New script", systemImage: "plus")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 26)
                    .background(.white.opacity(0.1), in: Capsule())
                    .contentShape(Capsule())
            }
        }
    }

    private var editor: some View {
        TextEditor(text: Binding(get: { store.selected.text }, set: { store.updateSelectedText($0) }))
            .id(store.selectedID)
            .focused($isEditing)
            .font(.system(size: 13))
            .scrollContentBackground(.hidden)
            .padding(6)
            .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
            .overlay(alignment: .topLeading) {
                if store.selected.text.isEmpty {
                    Text("Type or paste your script")
                        .font(.system(size: 13))
                        .foregroundStyle(.tertiary)
                        .padding(.leading, 11)
                        .padding(.top, 6)
                        .allowsHitTesting(false)
                }
            }
            .accessibilityLabel("Script text")
    }

    private var toolbar: some View {
        HStack(spacing: 8) {
            capsuleButton(store.isSelectedPaused ? "Resume" : "Play", "play.fill", action: play)
                .disabled(store.selected.wordCount == 0)
                .opacity(store.selected.wordCount == 0 ? 0.4 : 1)
            if store.playback.isActive {
                capsuleButton("Stop", "stop.fill") { store.stop() }
            }

            Divider().frame(height: 16)

            iconButton("minus", "Slower") { store.changeSpeed(by: -1) }
            Text("\(store.playback.wordsPerMinute) wpm")
                .font(.system(size: 12, weight: .semibold))
                .monospacedDigit()
            iconButton("plus", "Faster") { store.changeSpeed(by: 1) }

            Text(duration)
                .font(.system(size: 11))
                .monospacedDigit()
                .foregroundStyle(.secondary)

            Spacer()

            ForEach(TeleprompterTextSize.allCases) { size in
                Button {
                    store.textSize = size
                } label: {
                    Image(systemName: "textformat.size")
                        .font(.system(size: size.points * 0.65, weight: .semibold))
                        .frame(width: 26, height: 24)
                        .background(.white.opacity(store.textSize == size ? 0.14 : 0), in: Capsule())
                        .contentShape(Capsule())
                }
                .help("\(size.rawValue.capitalized) text")
                .accessibilityLabel("\(size.rawValue.capitalized) text")
                .accessibilityAddTraits(store.textSize == size ? .isSelected : [])
            }

            Divider().frame(height: 16)

            if pendingDeletion == store.selectedID {
                capsuleButton("Delete script", "trash.fill") {
                    store.delete(store.selectedID)
                    pendingDeletion = nil
                }
                .foregroundStyle(.red)
            } else {
                iconButton("trash", "Delete script") { pendingDeletion = store.selectedID }
            }
        }
        .frame(height: 26)
    }

    private var duration: String {
        let seconds = Int((Double(store.selected.wordCount) / Double(store.playback.wordsPerMinute) * 60).rounded())
        return Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond))
    }

    private func capsuleButton(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.system(size: 12, weight: .semibold))
                .padding(.horizontal, 12)
                .frame(height: 26)
                .background(.white.opacity(0.14), in: Capsule())
                .contentShape(Capsule())
        }
    }

    private func iconButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .bold))
                .frame(width: 24, height: 24)
                .background(.white.opacity(0.1), in: Circle())
                .contentShape(Circle())
        }
        .help(label)
        .accessibilityLabel(label)
    }
}
