import AVFoundation
import AppKit
import SwiftUI

struct RecordTabView: View {
    let model: NotchModel

    @State private var pendingTrash: URL?

    private var store: RecordStore { model.widgets.record }

    var body: some View {
        HStack(spacing: 14) {
            sidebar
                .frame(width: 190)
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.vertical, 12)
        .buttonStyle(.plain)
        .onAppear {
            store.refreshAccess()
            store.refreshRecents()
        }
        .onChange(of: store.selected) { pendingTrash = nil }
    }

    private var sidebar: some View {
        VStack(spacing: 6) {
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(store.recents, id: \.self) { url in
                        Button {
                            store.selected = url
                        } label: {
                            Text(title(of: url))
                                .font(.system(size: 12))
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 8)
                                .frame(height: 24)
                                .background(.white.opacity(store.selected == url ? 0.14 : 0), in: RoundedRectangle(cornerRadius: 6))
                                .contentShape(Rectangle())
                        }
                        .accessibilityAddTraits(store.selected == url ? .isSelected : [])
                    }
                }
            }
            recordButton
        }
    }

    private var recordButton: some View {
        Button {
            if store.isRecording {
                Task { await store.stop() }
            } else {
                model.openRecorder()
            }
        } label: {
            Label(buttonTitle, systemImage: store.isRecording ? "stop.fill" : "record.circle")
                .font(.system(size: 12, weight: .semibold))
                .frame(maxWidth: .infinity)
                .frame(height: 26)
                .background(store.isRecording ? Color.red.opacity(0.75) : .white.opacity(0.14), in: Capsule())
                .contentShape(Capsule())
        }
        .disabled(isLocked)
        .help("Control Option S")
    }

    private var isLocked: Bool {
        switch store.phase {
        case .starting, .finishing, .exporting, .countdown: true
        default: false
        }
    }

    private var buttonTitle: String {
        switch store.phase {
        case .idle: "Record Screen"
        case let .countdown(count): "Starting in \(count)…"
        case .starting: "Starting…"
        case .recording: "Stop"
        case .finishing: "Saving…"
        case .exporting: "Exporting…"
        }
    }

    @ViewBuilder private var detail: some View {
        if store.phase == .idle, let item = store.recoverable.first {
            recovery(item)
        } else if let problem = store.problem {
            message(problem, symbol: "exclamationmark.triangle") {
                if !store.hasAccess {
                    Button("Open Screen Recording Settings", action: store.openPrivacySettings)
                        .font(.system(size: 11, weight: .semibold))
                }
            }
        } else if case let .recording(since) = store.phase {
            HStack(spacing: 6) {
                Image(systemName: "record.circle.fill").foregroundStyle(.red)
                Text(since, style: .timer).monospacedDigit()
            }
            .font(.system(size: 14, weight: .semibold))
        } else if store.phase == .exporting {
            VStack(spacing: 8) {
                ProgressView()
                Text("Exporting…").font(.system(size: 12)).foregroundStyle(.secondary)
            }
        } else if let url = store.selected {
            RecordingCard(model: model, url: url, pendingTrash: $pendingTrash)
                .id(url)
        } else {
            message("Press Record Screen, or Control Option S from anywhere.", symbol: "rectangle.on.rectangle") { EmptyView() }
        }
    }

    private func recovery(_ item: RecoverableRecording) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "arrow.counterclockwise.circle").font(.system(size: 24))
            Text("A recording from \(item.journal.startedAt.formatted(date: .abbreviated, time: .shortened)) was interrupted.")
                .font(.system(size: 12, weight: .semibold))
                .multilineTextAlignment(.center)
            Text("What was captured can be saved.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                Button {
                    Task { await store.recover(item) }
                } label: {
                    Text("Recover")
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 14)
                        .frame(height: 26)
                        .background(.white.opacity(0.18), in: Capsule())
                        .contentShape(Capsule())
                }
                Button {
                    store.discardRecoverable(item)
                } label: {
                    Text("Discard")
                        .font(.system(size: 12))
                        .padding(.horizontal, 14)
                        .frame(height: 26)
                        .background(.white.opacity(0.08), in: Capsule())
                        .contentShape(Capsule())
                }
            }
        }
        .foregroundStyle(.primary)
    }

    private func message(_ text: String, symbol: String, @ViewBuilder extra: () -> some View) -> some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 24))
            Text(text)
                .font(.system(size: 12))
                .multilineTextAlignment(.center)
            extra()
        }
        .foregroundStyle(.secondary)
    }

    private func title(of url: URL) -> String {
        url.deletingPathExtension().lastPathComponent.replacingOccurrences(of: "Screen Recording ", with: "")
    }
}

private struct RecordingCard: View {
    let model: NotchModel
    let url: URL
    @Binding var pendingTrash: URL?

    @State private var thumbnail: NSImage?
    @State private var duration: Double?
    @State private var size: Int64?
    @State private var isCopied = false

    private var store: RecordStore { model.widgets.record }

    var body: some View {
        HStack(spacing: 14) {
            preview
                .frame(maxWidth: 200)
            VStack(alignment: .leading, spacing: 8) {
                Text(url.lastPathComponent)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(2)
                Text(details)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                transcriptRow
                Spacer(minLength: 0)
                actions
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(10)
        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
        .task(id: url) {
            transcripts.refresh(url)
            await load()
        }
    }

    private var preview: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6).fill(.black.opacity(0.4))
            if let thumbnail {
                Image(nsImage: thumbnail)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            }
        }
        .overlay {
            Image(systemName: "play.fill")
                .font(.system(size: 18))
                .foregroundStyle(.white.opacity(0.85))
        }
        .contentShape(Rectangle())
        .onTapGesture { model.openRecording(url) }
        .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
        .help("Open, or drag it anywhere")
    }

    private var details: String {
        var parts: [String] = []
        if let duration { parts.append(clock(duration)) }
        if let size { parts.append(ByteCountFormatter.string(fromByteCount: size, countStyle: .file)) }
        return parts.joined(separator: " · ")
    }

    private var transcripts: TranscriptStore { model.widgets.transcripts }

    @ViewBuilder private var transcriptRow: some View {
        if case let .running(engine) = transcripts.state(for: url) {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Transcribing with \(engine.title)…")
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
        } else if let transcript = transcripts.transcript(for: url) {
            HStack(spacing: 6) {
                Image(systemName: "captions.bubble")
                Text("Transcript · \(transcript.engine.title)")
                Menu {
                    ForEach(SubtitleFormat.allCases) { format in
                        Button("Download \(format.title)") { model.saveSubtitles(format, for: url) }
                    }
                    Button("Copy Text") { model.copyTranscript(for: url) }
                    Divider()
                    Button("Re-transcribe with \(transcript.engine.other.title)") {
                        Task { await transcripts.transcribe(url, engine: transcript.engine.other) }
                    }
                } label: {
                    Text("Subtitles")
                }
                .menuStyle(.button)
                .fixedSize()
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
        } else if transcripts.hasAudio(for: url) {
            HStack(spacing: 6) {
                Button("Transcribe") { Task { await transcripts.transcribe(url) } }
                    .font(.system(size: 11, weight: .semibold))
                if case let .failed(message) = transcripts.state(for: url) {
                    Text(message)
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                        .lineLimit(2)
                }
            }
        }
    }

    private var actions: some View {
        HStack(spacing: 6) {
            action("Save As", "square.and.arrow.down") { model.saveRecording(url) }
            action("AirDrop", "airplayaudio") { model.sendWithAirDrop([url]) }
            action("Convert", "arrow.triangle.2.circlepath") { model.convertRecording(url) }
            action(isCopied ? "Copied" : "Copy", "doc.on.doc") {
                NSPasteboard.general.clearContents()
                isCopied = NSPasteboard.general.writeObjects([url as NSURL])
            }
            action("Show", "folder") { store.reveal(url) }
            if pendingTrash == url {
                Button {
                    store.moveToTrash(url)
                    pendingTrash = nil
                } label: {
                    Label("Confirm", systemImage: "trash.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 8)
                        .frame(height: 24)
                        .background(Color.red.opacity(0.75), in: Capsule())
                        .contentShape(Capsule())
                }
            } else {
                action("Delete", "trash") { pendingTrash = url }
            }
        }
    }

    private func action(_ title: String, _ symbol: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Image(systemName: symbol)
                .font(.system(size: 12))
                .frame(width: 28, height: 24)
                .background(.white.opacity(0.1), in: Capsule())
                .contentShape(Capsule())
        }
        .help(title)
        .accessibilityLabel(title)
    }

    private func load() async {
        size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init)
        let asset = AVURLAsset(url: url)
        duration = try? await asset.load(.duration).seconds
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 480, height: 480)
        if let image = try? await generator.image(at: CMTime(seconds: 0.2, preferredTimescale: 600)).image {
            thumbnail = NSImage(cgImage: image, size: .zero)
        }
    }

    private func clock(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        return total >= 3600
            ? String(format: "%d:%02d:%02d", total / 3600, total / 60 % 60, total % 60)
            : String(format: "%d:%02d", total / 60, total % 60)
    }
}
