import AppKit
import SwiftUI

struct ClipboardTabView: View {
    let store: ClipboardStore
    let settings: AppSettings
    let holdOpen: (Bool) -> Void

    @State private var query = ""
    @State private var isConfirmingClear = false
    @State private var copiedID: ClipboardItem.ID?
    @FocusState private var isSearching: Bool

    var body: some View {
        VStack(spacing: 10) {
            toolbar
            cards
        }
        .padding(.vertical, 12)
        .buttonStyle(.plain)
        .onChange(of: isSearching) { holdOpen(isSearching) }
        .onAppear { store.prune() }
        .onDisappear { holdOpen(false) }
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField("Search", text: $query)
                    .textFieldStyle(.plain)
                    .focused($isSearching)
                    .accessibilityLabel("Search clipboard history")
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .accessibilityLabel("Clear search")
                }
            }
            .font(.system(size: 12))
            .padding(.horizontal, 10)
            .frame(width: 260, height: 26)
            .background(.white.opacity(0.08), in: Capsule())

            if !settings.clipboardEnabled {
                Label("History is off", systemImage: "pause.circle")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if !store.items.isEmpty {
                if isConfirmingClear {
                    capsule("Cancel", "xmark") { isConfirmingClear = false }
                    capsule("Clear Everything", "trash.fill") {
                        store.clear()
                        isConfirmingClear = false
                    }
                    .foregroundStyle(.red)
                } else {
                    capsule("Clear Clipboard History", "trash") { isConfirmingClear = true }
                }
            }
        }
    }

    @ViewBuilder private var cards: some View {
        let found = store.items.filter { $0.matches(query) }
        if found.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: store.items.isEmpty ? "list.clipboard" : "magnifyingglass")
                    .font(.system(size: 26))
                    .accessibilityHidden(true)
                Text(store.items.isEmpty ? "Clipboard history is empty" : "No matches")
                    .font(.system(size: 12))
            }
            .foregroundStyle(Color(white: 0.56))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            TimelineView(.periodic(from: .now, by: 15)) { context in
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 8) {
                        ForEach(found) { item in
                            ClipboardCard(
                                item: item,
                                imageURL: store.imageURL(item),
                                now: context.date,
                                isCopied: copiedID == item.id,
                                copy: { copy(item) },
                                remove: { store.remove(item.id) }
                            )
                        }
                    }
                }
                .scrollIndicators(.never)
            }
        }
    }

    private func copy(_ item: ClipboardItem) {
        store.copy(item)
        copiedID = item.id
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            if copiedID == item.id { copiedID = nil }
        }
    }

    private func capsule(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.system(size: 12, weight: .semibold))
                .padding(.horizontal, 12)
                .frame(height: 26)
                .background(.white.opacity(0.1), in: Capsule())
                .contentShape(Capsule())
        }
    }
}

private struct ClipboardCard: View {
    let item: ClipboardItem
    let imageURL: URL?
    let now: Date
    let isCopied: Bool
    let copy: () -> Void
    let remove: () -> Void

    @State private var image: NSImage?
    @State private var isHovered = false

    var body: some View {
        Button(action: copy) {
            VStack(alignment: .leading, spacing: 6) {
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .clipped()
                HStack(spacing: 4) {
                    if isCopied {
                        Label("Copied", systemImage: "checkmark")
                            .foregroundStyle(.green)
                    } else {
                        source
                        Text(age)
                    }
                }
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            }
            .padding(9)
            .frame(width: 150)
            .frame(maxHeight: .infinity)
            .background(.white.opacity(isHovered ? 0.14 : 0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
        }
        .overlay(alignment: .topTrailing) {
            if isHovered {
                Button(action: remove) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(.white, Color(white: 0.3))
                        .padding(4)
                }
                .accessibilityLabel("Remove from history")
            }
        }
        .onHover { isHovered = $0 }
        .help("Click to copy")
        .accessibilityLabel(item.text.map { String($0.prefix(200)) } ?? "Image")
        .accessibilityHint("Copies it again")
        .accessibilityAction(named: "Remove from history", remove)
        .task(id: item.imageDigest) { image = imageURL.flatMap { NSImage(contentsOf: $0) } }
    }

    @ViewBuilder private var content: some View {
        if item.kind == .image {
            if let image {
                Color.clear.overlay {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFit()
                }
            } else {
                Image(systemName: "photo").font(.system(size: 24))
            }
        } else {
            Text(String((item.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(300)))
                .font(.system(size: 11))
                .foregroundStyle(item.kind == .link ? Color.accentColor : .primary)
                .multilineTextAlignment(.leading)
        }
    }

    @ViewBuilder private var source: some View {
        if let id = item.sourceApp, InstalledAppIcon.image(bundleID: id) != nil {
            ProductIcon(bundleID: id, size: 12)
        } else {
            Image(systemName: item.kind == .link ? "link" : item.kind == .image ? "photo" : "text.alignleft")
        }
    }

    private var age: String {
        now.timeIntervalSince(item.date) < 60
            ? "Just now"
            : item.date.formatted(.relative(presentation: .numeric, unitsStyle: .abbreviated))
    }
}
