import AppKit
import QuickLookThumbnailing
import SwiftUI

struct TrayTabView: View {
    let model: NotchModel

    var body: some View {
        Group {
            if model.converter.isPresented {
                ConverterView(model: model)
            } else {
                tray
            }
        }
        .task {
            while !Task.isCancelled {
                model.tray.refresh()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private var tray: some View {
        HStack(spacing: 0) {
            AirDropColumn(
                isTargeted: model.dropTarget == .airDrop,
                canSend: model.tray.items.contains(where: \.isAvailable)
            ) {
                model.sendWithAirDrop(model.tray.items.filter(\.isAvailable).map(\.url))
            }
            .frame(width: TrayDropZone.airDropColumnWidth)
            Divider()
            ConvertColumn(store: model.converter, isTargeted: model.dropTarget == .convert)
                .frame(width: TrayDropZone.convertColumnWidth)
            Divider()
            shelf
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(
                    .white.opacity(model.dropTarget == .tray ? 0.08 : 0),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                )
                .padding(.leading, 10)
        }
        .padding(.vertical, 14)
    }

    @ViewBuilder private var shelf: some View {
        if model.tray.items.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "tray.and.arrow.down")
                    .font(.system(size: 30))
                    .accessibilityHidden(true)
                Text("Drop Files, Folders and Links Here")
                    .font(.system(size: 12))
            }
            .foregroundStyle(Color(white: 0.56))
        } else {
            HStack(spacing: 8) {
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 6) {
                        ForEach(model.tray.items) { item in
                            TrayItemTile(model: model, item: item)
                        }
                    }
                }
                .scrollIndicators(.never)
                Button {
                    model.tray.clear()
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 26, height: 26)
                        .background(.white.opacity(0.1), in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Clear Tray")
                .accessibilityLabel("Clear Tray")
            }
        }
    }
}

private struct AirDropColumn: View {
    let isTargeted: Bool
    let canSend: Bool
    let sendAll: () -> Void

    var body: some View {
        Button(action: sendAll) {
            VStack(spacing: 8) {
                icon
                    .frame(width: 34, height: 34)
                    .accessibilityHidden(true)
                Text("AirDrop")
                    .font(.system(size: 12, weight: .medium))
                Text(canSend ? "Click to send all" : "Drop to send")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                .white.opacity(isTargeted ? 0.14 : 0),
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .padding(.trailing, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(isTargeted ? Color.white : Color(white: 0.7))
        .allowsHitTesting(canSend)
        .accessibilityLabel(canSend ? "Send all with AirDrop" : "AirDrop")
    }

    @ViewBuilder private var icon: some View {
        if let image = AirDropSender.icon {
            Image(nsImage: image)
                .resizable()
                .scaledToFit()
        } else {
            Image(systemName: "dot.radiowaves.left.and.right")
                .resizable()
                .scaledToFit()
        }
    }
}

private struct TrayItemTile: View {
    static let width: CGFloat = 92
    static let thumbnailSize: CGFloat = 60

    let model: NotchModel
    let item: TrayItem

    @State private var thumbnail: NSImage?
    @State private var isHovered = false

    var body: some View {
        VStack(spacing: 6) {
            preview
                .frame(width: Self.thumbnailSize, height: Self.thumbnailSize)
            Text(item.name)
                .font(.system(size: 11))
                .lineLimit(2)
                .truncationMode(.middle)
                .multilineTextAlignment(.center)
                .frame(height: 28, alignment: .top)
        }
        .padding(.horizontal, 4)
        .frame(width: Self.width)
        .frame(maxHeight: .infinity)
        .background(
            .white.opacity(isHovered ? 0.1 : 0),
            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
        )
        .opacity(item.isAvailable ? 1 : 0.4)
        .overlay(alignment: .topTrailing) {
            if isHovered {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(.white, Color(white: 0.3))
                    .padding(3)
            }
        }
        .overlay {
            TrayItemInteraction(model: model, item: item, dragImage: thumbnail, isHovered: $isHovered)
        }
        .help(item.isFile ? item.url.path : item.url.absoluteString)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.name)
        .accessibilityAction { model.openTrayItem(item) }
        .accessibilityAction(named: "Send with AirDrop") { model.sendWithAirDrop([item.url]) }
        .accessibilityAction(named: "Remove from Tray") { model.tray.remove(item.id) }
        .task(id: item.url) { thumbnail = await loadThumbnail() }
    }

    @ViewBuilder private var preview: some View {
        if let thumbnail {
            Image(nsImage: thumbnail)
                .resizable()
                .scaledToFit()
        } else {
            Image(systemName: item.isFile ? "doc" : item.url.scheme == "mailto" ? "envelope" : "globe")
                .font(.system(size: 34))
                .foregroundStyle(Color(white: 0.7))
        }
    }

    private func loadThumbnail() async -> NSImage? {
        guard item.isFile, item.isAvailable else { return nil }
        let request = QLThumbnailGenerator.Request(
            fileAt: item.url,
            size: CGSize(width: Self.thumbnailSize, height: Self.thumbnailSize),
            scale: 2,
            representationTypes: .thumbnail
        )
        let generated = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request)
        return generated?.nsImage ?? NSWorkspace.shared.icon(forFile: item.url.path)
    }
}
