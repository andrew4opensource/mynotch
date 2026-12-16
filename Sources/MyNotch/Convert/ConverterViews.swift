import AppKit
import QuickLookThumbnailing
import SwiftUI

struct ConvertColumn: View {
    let store: ConversionStore
    let isTargeted: Bool

    var body: some View {
        Button(action: store.present) {
            VStack(spacing: 8) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 28))
                    .frame(width: 34, height: 34)
                    .accessibilityHidden(true)
                Text("Convert")
                    .font(.system(size: 12, weight: .medium))
                Text(store.hasContent ? "Click to open" : "Drop or paste a link")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                .white.opacity(isTargeted ? 0.14 : 0),
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .padding(.horizontal, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(isTargeted ? Color.white : Color(white: 0.7))
        .accessibilityLabel("Open the converter")
    }
}

struct ConverterView: View {
    let model: NotchModel

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var store: ConversionStore { model.converter }
    private var intake: ConversionJob? { store.awaitingChoice ?? store.running }
    private var intakeLink: LinkJob? { store.awaitingLink ?? store.runningLink }
    private var intakeID: UUID? { intake?.id ?? intakeLink?.id }

    private var slide: AnyTransition {
        reduceMotion ? .opacity : .move(edge: .leading).combined(with: .opacity)
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Button(action: store.dismiss) {
                    Label("Tray", systemImage: "chevron.left")
                }
                .buttonStyle(ChipStyle())
                .accessibilityLabel("Back to the Tray")
                IntakeView(job: intake, link: intake == nil ? intakeLink : nil)
                    .id(intakeID)
                    .transition(slide)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(width: 150)
            machine
                .frame(width: 170)
            outlet
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
        }
        .padding(.vertical, 12)
        .background(
            .white.opacity(model.dropTarget == .convert ? 0.08 : 0),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .animation(.spring(response: 0.45, dampingFraction: 0.8), value: store.jobs)
        .animation(.spring(response: 0.45, dampingFraction: 0.8), value: store.results)
        .task {
            store.clearNotice()
            while !Task.isCancelled {
                store.refresh()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private var machine: some View {
        VStack(spacing: 8) {
            MachineBody(isRunning: store.isBusy && !reduceMotion)
            if store.isBusy, let activity = store.runningActivity {
                ProgressView(value: store.progress)
                    .tint(.orange)
                    .accessibilityLabel(activity)
                HStack(spacing: 6) {
                    Text(store.queuedCount > 0 ? "\(activity), \(store.queuedCount) queued" : activity)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Button("Cancel", action: store.cancel)
                        .buttonStyle(ChipStyle())
                }
            }
        }
        .frame(maxHeight: .infinity)
    }

    @ViewBuilder private var outlet: some View {
        if let job = store.awaitingChoice {
            FormatPicker(store: store, job: job)
        } else if let link = store.awaitingLink {
            LinkPicker(store: store, job: link)
        } else if !store.results.isEmpty || !store.failures.isEmpty {
            ResultsView(model: model)
                .transition(slide)
        } else if store.isReadingLink {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Reading link")
                    .font(.system(size: 12))
                    .foregroundStyle(Color(white: 0.56))
            }
        } else {
            LinkEntry(store: store)
        }
    }
}

private struct IntakeView: View {
    let job: ConversionJob?
    var link: LinkJob?

    var body: some View {
        VStack(spacing: 4) {
            if let link {
                AsyncImage(url: link.info?.thumbnail) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Image(systemName: "link")
                        .font(.system(size: 26))
                        .foregroundStyle(Color(white: 0.6))
                }
                .frame(width: 80, height: 45)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .accessibilityHidden(true)
                Text(link.name)
                    .font(.system(size: 11))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            } else if let job {
                FileThumbnail(url: job.inputs[0], size: 44)
                Text(job.inputs.count == 1 ? job.inputs[0].lastPathComponent : job.kind.noun(job.inputs.count))
                    .font(.system(size: 11))
                    .lineLimit(1)
                    .truncationMode(.middle)
            } else {
                Image(systemName: "square.and.arrow.down")
                    .font(.system(size: 26))
                    .foregroundStyle(Color(white: 0.4))
                    .accessibilityHidden(true)
            }
        }
    }
}

private struct MachineBody: View {
    let isRunning: Bool

    var body: some View {
        TimelineView(.animation(paused: !isRunning)) { timeline in
            let angle = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 4) * 90
            HStack(spacing: -3) {
                gear(34, angle)
                gear(24, -angle * 34 / 24)
                    .offset(y: 12)
            }
        }
        .foregroundStyle(isRunning ? Color.orange : Color(white: 0.55))
        .frame(width: 110, height: 66)
        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            HStack {
                slot
                Spacer()
                slot
            }
        }
        .accessibilityHidden(true)
    }

    private var slot: some View {
        Capsule()
            .fill(Color(white: 0.35))
            .frame(width: 5, height: 30)
    }

    private func gear(_ size: CGFloat, _ degrees: Double) -> some View {
        Image(systemName: "gearshape.fill")
            .font(.system(size: size))
            .rotationEffect(.degrees(degrees))
    }
}

private struct FormatPicker: View {
    let store: ConversionStore
    let job: ConversionJob

    private var formats: [OutputFormat] { OutputFormat.offered(for: job.kind, inputs: job.inputs) }
    private var missingTools: [String] {
        Array(Set(formats.compactMap { store.missingTool($0, for: job) })).sorted()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(job.kind == .image ? "\(job.kind.noun(job.inputs.count)): pick an output" : "Convert \(job.kind.noun(job.inputs.count)) to")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Button {
                    store.discard(job.id)
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(ChipStyle())
                .help("Don't convert these")
                .accessibilityLabel("Don't convert these")
            }
            HStack(spacing: 8) {
                ForEach(formats) { format in
                    Button(format.label) { store.choose(format, for: job.id) }
                        .buttonStyle(ChipStyle(isLarge: true))
                        .disabled(!store.isAvailable(format, for: job))
                        .help(store.missingTool(format, for: job).map { "Needs \($0): brew install \($0)" }
                            ?? (format == .cutout || format == .text || format == .compress ? format.label : "Convert to \(format.label)"))
                }
            }
            if !missingTools.isEmpty {
                Text("Greyed out formats need \(missingTools.joined(separator: " and ")): brew install \(missingTools.joined(separator: " "))")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxHeight: .infinity)
    }
}

private struct LinkEntry: View {
    let store: ConversionStore

    @State private var text = ""

    private var clipboardLink: URL? { NSPasteboard.general.string(forType: .string).flatMap(TrayDrop.webLink) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Drop files, or paste a link to download")
                .font(.system(size: 12))
                .foregroundStyle(Color(white: 0.56))
            HStack(spacing: 6) {
                TextField("https://", text: $text)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(.white.opacity(0.1), in: Capsule())
                    .onSubmit(submit)
                    .accessibilityLabel("Link to download")
                Button("Add", action: submit)
                    .buttonStyle(ChipStyle())
                    .disabled(TrayDrop.webLink(text) == nil)
            }
            if let link = clipboardLink {
                Button {
                    store.addLinks([link])
                } label: {
                    Label("Use copied link: \(link.host() ?? link.absoluteString)", systemImage: "doc.on.clipboard")
                        .lineLimit(1)
                }
                .buttonStyle(ChipStyle())
            }
            if !store.canDownloadLinks {
                Text("Links need yt-dlp and ffmpeg: brew install yt-dlp ffmpeg")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxHeight: .infinity)
        .padding(.trailing, 12)
    }

    private func submit() {
        guard let link = TrayDrop.webLink(text) else { return }
        text = ""
        store.addLinks([link])
    }
}

private struct LinkPicker: View {
    let store: ConversionStore
    let job: LinkJob

    private var detail: String {
        var parts = [job.info?.uploader].compactMap { $0 }
        if let duration = job.info?.duration {
            parts.append(Duration.seconds(duration).formatted(.time(pattern: duration >= 3600 ? .hourMinuteSecond : .minuteSecond)))
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(detail.isEmpty ? "Download as" : detail)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                Spacer()
                Button {
                    store.discardLink(job.id)
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(ChipStyle())
                .help("Don't download this")
                .accessibilityLabel("Don't download this")
            }
            if store.hasSeenLinkNotice {
                HStack(spacing: 6) {
                    ForEach(LinkOutput.allCases) { output in
                        Button {
                            store.toggle(output, for: job.id)
                        } label: {
                            Label(output.label, systemImage: job.outputs.contains(output) ? "checkmark.circle.fill" : output.symbol)
                        }
                        .buttonStyle(ChipStyle(isLarge: true, isOn: job.outputs.contains(output)))
                        .accessibilityAddTraits(job.outputs.contains(output) ? .isSelected : [])
                    }
                    Button("Download") { store.download(job.id) }
                        .buttonStyle(ChipStyle(isLarge: true, isOn: true))
                        .disabled(job.outputs.isEmpty)
                }
            } else {
                Text("Only save content you have the right to save. Some sites forbid downloads in their terms.")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                Button("I understand", action: store.acknowledgeLinkNotice)
                    .buttonStyle(ChipStyle(isLarge: true))
            }
        }
        .frame(maxHeight: .infinity)
    }
}

private struct ResultsView: View {
    let model: NotchModel

    private var store: ConversionStore { model.converter }

    var body: some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal) {
                LazyHStack(spacing: 6) {
                    if store.results.contains(where: { $0.url.pathExtension == "txt" }) {
                        Label("Text copied", systemImage: "doc.on.clipboard.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.green)
                    }
                    ForEach(store.results) { file in
                        ResultTile(model: model, file: file)
                    }
                    ForEach(store.failures) { failure in
                        FailureTile(failure: failure)
                    }
                }
            }
            .scrollIndicators(.never)
            VStack(alignment: .leading, spacing: 6) {
                if store.results.count > 1 {
                    Button {
                        store.saveToDownloads(store.results.map(\.id))
                    } label: {
                        Label("Save all", systemImage: "arrow.down.circle")
                    }
                    Button {
                        model.tray.add(store.results.map(\.url))
                    } label: {
                        Label("All to Tray", systemImage: "tray.and.arrow.down")
                    }
                }
                Button {
                    store.clearResults()
                } label: {
                    Label("Clear", systemImage: "trash")
                }
            }
            .buttonStyle(ChipStyle())
        }
    }
}

private struct ResultTile: View {
    let model: NotchModel
    let file: ConvertedFile

    @State private var thumbnail: NSImage?

    private var isInTray: Bool { model.tray.items.contains { $0.url.path == file.url.path } }

    var body: some View {
        VStack(spacing: 5) {
            VStack(spacing: 4) {
                FileThumbnail(url: file.url, size: 52, loaded: $thumbnail)
                Text(file.name)
                    .font(.system(size: 11))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .overlay { FileDragSource(model: model, url: { file.url }, dragImage: thumbnail) }
            .help("Drag out \(file.name)")
            HStack(spacing: 6) {
                Button {
                    model.converter.saveToDownloads([file.id])
                } label: {
                    Image(systemName: file.isSaved ? "checkmark" : "arrow.down.circle")
                }
                .help(file.isSaved ? "Saved to Downloads" : "Save to Downloads")
                .accessibilityLabel(file.isSaved ? "Saved to Downloads" : "Save \(file.name) to Downloads")
                Button {
                    model.tray.add([file.url])
                } label: {
                    Image(systemName: isInTray ? "checkmark" : "tray.and.arrow.down")
                }
                .help(isInTray ? "In the Tray" : "Add to Tray")
                .accessibilityLabel(isInTray ? "In the Tray" : "Add \(file.name) to the Tray")
            }
            .buttonStyle(ChipStyle())
        }
        .frame(width: 96)
        .frame(maxHeight: .infinity)
    }
}

private struct FailureTile: View {
    let failure: ConversionFailure

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 24))
                .foregroundStyle(.yellow)
                .accessibilityHidden(true)
            Text(failure.name)
                .font(.system(size: 11))
                .lineLimit(1)
                .truncationMode(.middle)
            Text(failure.message)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(3)
        }
        .frame(width: 120)
        .frame(maxHeight: .infinity)
        .help(failure.message)
        .accessibilityElement(children: .combine)
    }
}

private struct FileThumbnail: View {
    let url: URL
    let size: CGFloat
    var loaded: Binding<NSImage?> = .constant(nil)

    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
            } else {
                Image(systemName: FileKind(url: url)?.symbol ?? "doc")
                    .font(.system(size: size * 0.6))
                    .foregroundStyle(Color(white: 0.7))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
        .task(id: url) {
            let request = QLThumbnailGenerator.Request(
                fileAt: url, size: CGSize(width: size, height: size), scale: 2, representationTypes: .thumbnail
            )
            let generated = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request)
            image = generated?.nsImage ?? NSWorkspace.shared.icon(forFile: url.path)
            loaded.wrappedValue = image
        }
    }
}

private struct ChipStyle: ButtonStyle {
    var isLarge = false
    var isOn = false

    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: isLarge ? 12 : 10, weight: .semibold))
            .padding(.horizontal, isLarge ? 14 : 8)
            .padding(.vertical, isLarge ? 8 : 4)
            .background(isOn ? Color.orange.opacity(configuration.isPressed ? 0.5 : 0.35) : .white.opacity(configuration.isPressed ? 0.25 : 0.1), in: Capsule())
            .contentShape(Capsule())
            .opacity(isEnabled ? 1 : 0.35)
    }
}

struct FileDragSource: NSViewRepresentable {
    let model: NotchModel
    let url: () -> URL?
    let dragImage: NSImage?

    func makeNSView(context: Context) -> FileDragNSView {
        FileDragNSView()
    }

    func updateNSView(_ view: FileDragNSView, context: Context) {
        view.model = model
        view.url = url
        view.dragImage = dragImage
    }
}

final class FileDragNSView: NSView, NSDraggingSource {
    weak var model: NotchModel?
    var url: () -> URL? = { nil }
    var dragImage: NSImage?

    private var mouseDownPoint: CGPoint?

    override var isFlipped: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        mouseDownPoint = convert(event.locationInWindow, from: nil)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = mouseDownPoint else { return }
        let point = convert(event.locationInWindow, from: nil)
        guard hypot(point.x - start.x, point.y - start.y) > 4 else { return }
        mouseDownPoint = nil
        guard let url = url() else { return }
        let dragged = NSDraggingItem(pasteboardWriter: url as NSURL)
        dragged.setDraggingFrame(CGRect(x: start.x - 24, y: start.y - 24, width: 48, height: 48), contents: dragImage)
        model?.setPin(.dragOut, true)
        beginDraggingSession(with: [dragged], event: event, source: self)
    }

    override func mouseUp(with event: NSEvent) {
        mouseDownPoint = nil
        if event.clickCount == 2, let url = url() { NSWorkspace.shared.open(url) }
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? [] : [.copy, .move, .link, .generic]
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        model?.setPin(.dragOut, false)
        model?.converter.refresh()
    }
}

struct ClosedConversionView: View {
    let store: ConversionStore
    let notchWidth: CGFloat?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var label: String {
        if store.isBusy { return store.runningLink != nil ? "Downloading" : "Converting" }
        return store.notice == .failed ? "Conversion failed" : "Converted"
    }

    var body: some View {
        HStack(spacing: 0) {
            Image(systemName: "gearshape.2.fill")
                .symbolEffect(.rotate, isActive: store.isBusy && !reduceMotion)
                .frame(width: NotchGeometry.wingWidth)
            if let notchWidth {
                Color.clear.frame(width: notchWidth)
            } else {
                Text(label)
                    .frame(maxWidth: .infinity)
            }
            Group {
                if store.isBusy {
                    Text(store.progress, format: .percent.precision(.fractionLength(0)))
                        .monospacedDigit()
                } else {
                    Image(systemName: store.notice == .failed ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                }
            }
            .frame(width: NotchGeometry.wingWidth)
        }
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(store.notice == .failed ? Color.yellow : Color.orange)
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }
}
