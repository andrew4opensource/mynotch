import AppKit
import SwiftUI

struct BookmarkIcon: View {
    let bookmark: Bookmark
    let size: CGFloat

    var body: some View {
        Group {
            if bookmark.isLink {
                Image(systemName: bookmark.url.scheme == "mailto" ? "envelope" : "globe")
                    .font(.system(size: size * 0.62))
            } else if bookmark.isAvailable {
                Image(nsImage: NSWorkspace.shared.icon(forFile: bookmark.url.path))
                    .resizable()
            } else {
                Image(systemName: "questionmark.app.dashed")
                    .font(.system(size: size * 0.62))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct BookmarksWidget: View {
    let store: BookmarkStore
    let open: (Bookmark) -> Void
    let add: () -> Void

    private let columns = [GridItem(.adaptive(minimum: 30, maximum: 34), spacing: 4)]

    var body: some View {
        Group {
            if store.items.isEmpty {
                Button(action: add) {
                    VStack(spacing: 8) {
                        Image(systemName: "bookmark")
                            .font(.system(size: 24))
                        Text("Add")
                            .font(.system(size: 11))
                    }
                    .foregroundStyle(Color(white: 0.62))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel("Add bookmark")
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 6) {
                        ForEach(store.items) { bookmark in
                            Button {
                                open(bookmark)
                            } label: {
                                BookmarkIcon(bookmark: bookmark, size: 28)
                                    .opacity(bookmark.isAvailable ? 1 : 0.4)
                                    .contentShape(Rectangle())
                            }
                            .help(bookmark.title)
                            .accessibilityLabel(bookmark.title)
                        }
                        Button(action: add) {
                            Image(systemName: "plus")
                                .font(.system(size: 12, weight: .bold))
                                .frame(width: 28, height: 28)
                                .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
                                .contentShape(Rectangle())
                        }
                        .help("Add bookmark")
                        .accessibilityLabel("Add bookmark")
                    }
                }
                .scrollIndicators(.never)
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 6)
        .onAppear { store.refresh() }
    }
}

struct AddBookmarkView: View {
    let store: BookmarkStore
    let chooseFiles: () -> Void
    let done: () -> Void
    let holdOpen: (Bool) -> Void

    @State private var address = ""
    @FocusState private var isTyping: Bool

    private var link: URL? { Bookmark.link(from: address) }

    var body: some View {
        VStack(spacing: 12) {
            Text("Add a Bookmark")
                .font(.system(size: 13, weight: .semibold))
            HStack(spacing: 8) {
                TextField("Paste or type a link", text: $address)
                    .textFieldStyle(.plain)
                    .focused($isTyping)
                    .onSubmit(addLink)
                    .padding(.horizontal, 10)
                    .frame(width: 320, height: 28)
                    .background(.white.opacity(0.1), in: Capsule())
                    .accessibilityLabel("Link")
                capsule("Add Link", "link", action: addLink)
                    .disabled(link == nil)
                    .opacity(link == nil ? 0.4 : 1)
            }
            HStack(spacing: 8) {
                capsule("Choose App or Folder…", "folder", action: chooseFiles)
                capsule("Done", "checkmark", action: done)
            }
        }
        .font(.system(size: 12))
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            holdOpen(true)
            isTyping = true
        }
        .onDisappear { holdOpen(false) }
        .onExitCommand(perform: done)
    }

    private func addLink() {
        guard let link else { return }
        store.add([link])
        done()
    }

    private func capsule(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.system(size: 12, weight: .semibold))
                .padding(.horizontal, 12)
                .frame(height: 28)
                .background(.white.opacity(0.14), in: Capsule())
                .contentShape(Capsule())
        }
    }
}

struct BookmarkSettingsView: View {
    let store: BookmarkStore

    @State private var address = ""

    var body: some View {
        Section("Bookmarks") {
            if store.items.isEmpty {
                Text("No bookmarks yet.").foregroundStyle(.secondary)
            }
            ForEach(store.items) { bookmark in
                row(bookmark)
            }
        }
        .onAppear { store.refresh() }
        Section("Add") {
            HStack {
                TextField("Link", text: $address)
                    .onSubmit(addLink)
                Button("Add Link", action: addLink)
                    .disabled(Bookmark.link(from: address) == nil)
            }
            Button("Choose App or Folder…") {
                FilePicker.choose(types: [.application], directories: true, message: "Choose apps or folders to bookmark") {
                    store.add($0)
                }
            }
        }
    }

    private func row(_ bookmark: Bookmark) -> some View {
        HStack(spacing: 8) {
            BookmarkIcon(bookmark: bookmark, size: 20)
            TextField("Name", text: Binding(
                get: { bookmark.title },
                set: { store.rename(bookmark.id, to: $0) }
            ))
            .labelsHidden()
            .help(bookmark.isLink ? bookmark.url.absoluteString : bookmark.url.path)
            Spacer()
            control("chevron.up", "Move up") { store.move(bookmark.id, by: -1) }
                .disabled(store.items.first?.id == bookmark.id)
            control("chevron.down", "Move down") { store.move(bookmark.id, by: 1) }
                .disabled(store.items.last?.id == bookmark.id)
            control("minus.circle", "Remove") { store.remove(bookmark.id) }
        }
    }

    private func control(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
        }
        .buttonStyle(.borderless)
        .help(label)
        .accessibilityLabel(label)
    }

    private func addLink() {
        guard let link = Bookmark.link(from: address) else { return }
        store.add([link])
        address = ""
    }
}
