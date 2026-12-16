import AppKit
import SwiftUI

struct VoiceTabView: View {
    let model: NotchModel

    @FocusState private var isEditing: Bool
    @State private var pendingDeletion: UUID?
    @State private var pendingReplacement: UUID?
    @State private var copied: UUID?

    private var store: VoiceStore { model.widgets.voice }

    var body: some View {
        HStack(spacing: 14) {
            sidebar
                .frame(width: 190)
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.vertical, 12)
        .buttonStyle(.plain)
        .onChange(of: isEditing) { model.holdOpen(.voice, isEditing) }
        .onChange(of: store.selectedID) {
            pendingDeletion = nil
            pendingReplacement = nil
            copied = nil
        }
        .onAppear { store.refreshAccess() }
        .onDisappear {
            model.holdOpen(.voice, false)
            store.stopPlayback()
        }
    }

    private var sidebar: some View {
        VStack(spacing: 6) {
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(store.notes) { note in
                        Button {
                            store.selectedID = note.id
                        } label: {
                            HStack(spacing: 6) {
                                Text(note.title)
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Text(clock(note.duration))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                            .font(.system(size: 12))
                            .padding(.horizontal, 8)
                            .frame(height: 24)
                            .background(.white.opacity(store.selectedID == note.id ? 0.14 : 0), in: RoundedRectangle(cornerRadius: 6))
                            .contentShape(Rectangle())
                        }
                        .accessibilityAddTraits(store.selectedID == note.id ? .isSelected : [])
                    }
                }
            }
            HStack(spacing: 6) {
                Button(action: model.toggleRecording) {
                    Label(store.isRecording ? "Stop" : "Record", systemImage: store.isRecording ? "stop.fill" : "mic.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 26)
                        .background(store.isRecording ? Color.red.opacity(0.75) : .white.opacity(0.14), in: Capsule())
                        .contentShape(Capsule())
                }
                .help("Control Option R")
                languageSwitch
            }
        }
    }

    private var languageSwitch: some View {
        HStack(spacing: 0) {
            ForEach(VoiceLanguage.allCases) { language in
                Button {
                    model.settings.voiceLanguage = language
                } label: {
                    Text(language.code)
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 28, height: 26)
                        .background(.white.opacity(model.settings.voiceLanguage == language ? 0.18 : 0), in: Capsule())
                        .contentShape(Capsule())
                }
                .help("Preview in \(language.name)")
                .accessibilityLabel("Preview in \(language.name)")
                .accessibilityAddTraits(model.settings.voiceLanguage == language ? .isSelected : [])
            }
        }
        .background(.white.opacity(0.07), in: Capsule())
        .disabled(store.isRecording)
        .opacity(store.isRecording ? 0.4 : 1)
    }

    @ViewBuilder private var detail: some View {
        if let started = store.recordingStart {
            recording(since: started)
        } else if let note = store.selected {
            VStack(spacing: 8) {
                editor(note)
                toolbar(note)
            }
        } else {
            VStack(spacing: 6) {
                Image(systemName: "mic.fill")
                    .font(.system(size: 24))
                Text(store.problem ?? "Press Record, or Control Option R from anywhere.")
                    .font(.system(size: 12))
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(.secondary)
        }
    }

    private func recording(since started: Date) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "record.circle.fill")
                    .foregroundStyle(.red)
                Text(started, style: .timer)
                    .monospacedDigit()
                Spacer()
                modelStatus
            }
            .font(.system(size: 12, weight: .semibold))
            ScrollView {
                Text(store.preview.isEmpty ? "Listening…" : store.preview)
                    .font(.system(size: 13))
                    .foregroundStyle(store.preview.isEmpty ? .tertiary : .secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .defaultScrollAnchor(.bottom)
        }
        .padding(10)
        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
    }

    private func editor(_ note: VoiceNote) -> some View {
        let isBusy = store.transcribing.contains(note.id)
        return TextEditor(text: Binding(get: { note.text }, set: { store.updateText($0, of: note.id) }))
            .id(note.id)
            .focused($isEditing)
            .disabled(isBusy)
            .font(.system(size: 13))
            .scrollContentBackground(.hidden)
            .padding(6)
            .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
            .overlay(alignment: .topLeading) {
                if note.text.isEmpty {
                    Text(isBusy ? "Transcribing…" : "No transcript")
                        .font(.system(size: 13))
                        .foregroundStyle(.tertiary)
                        .padding(.leading, 11)
                        .padding(.top, 6)
                        .allowsHitTesting(false)
                }
            }
            .accessibilityLabel("Transcript")
    }

    private func toolbar(_ note: VoiceNote) -> some View {
        HStack(spacing: 8) {
            capsuleButton(copied == note.id ? "Copied" : "Copy", copied == note.id ? "checkmark" : "doc.on.doc") {
                store.copy(note.id)
                copied = note.id
            }
            .disabled(note.text.isEmpty)
            .opacity(note.text.isEmpty ? 0.4 : 1)

            let isPlaying = store.playingID == note.id
            iconButton(isPlaying ? "stop.fill" : "play.fill", isPlaying ? "Stop playing" : "Play recording") {
                store.togglePlayback(note.id)
            }

            ForEach(VoiceStore.ExportKind.allCases, id: \.self) { kind in
                VoiceExportControls(model: model, noteID: note.id, kind: kind)
                    .id("\(note.id)\(kind.fileExtension)")
            }

            Spacer(minLength: 4)

            status(note)

            if pendingDeletion == note.id {
                capsuleButton("Delete note", "trash.fill") {
                    store.delete(note.id)
                    pendingDeletion = nil
                }
                .foregroundStyle(.red)
            } else {
                iconButton("trash", "Delete note") { pendingDeletion = note.id }
            }
        }
        .frame(height: 26)
    }

    @ViewBuilder private func status(_ note: VoiceNote) -> some View {
        if case .downloading = store.model {
            modelStatus
        } else if store.transcribing.contains(note.id) {
            HStack(spacing: 5) {
                ProgressView().controlSize(.small)
                Text("Transcribing")
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
        } else {
            if let message = failure {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.yellow)
                    .help(message)
                    .accessibilityLabel(message)
            }
            if note.source != .whisper {
                Text(note.source == .apple ? "Apple transcript" : "Not transcribed")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                capsuleButton(pendingReplacement == note.id ? "Replace my edits" : "Use Whisper", "waveform") {
                    if note.isEdited, pendingReplacement != note.id {
                        pendingReplacement = note.id
                    } else {
                        pendingReplacement = nil
                        Task { await store.retranscribe(note.id) }
                    }
                }
                .help("Re-transcribe with Whisper")
            }
        }
    }

    private var failure: String? {
        if case let .failed(message) = store.model { return "Whisper download failed: \(message)" }
        return store.problem
    }

    @ViewBuilder private var modelStatus: some View {
        if case let .downloading(fraction) = store.model {
            Text("Downloading Whisper \(fraction.formatted(.percent.precision(.fractionLength(0))))")
                .font(.system(size: 11))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }

    private func clock(_ duration: TimeInterval) -> String {
        Duration.seconds(duration.rounded()).formatted(.time(pattern: .minuteSecond))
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

private struct VoiceExportControls: View {
    let model: NotchModel
    let noteID: UUID
    let kind: VoiceStore.ExportKind

    @State private var isSaved = false
    @State private var isInTray = false

    private var name: String { kind == .text ? "text" : "audio" }

    var body: some View {
        HStack(spacing: 8) {
            Label(".\(kind.fileExtension)", systemImage: kind == .text ? "doc.text" : "waveform")
                .font(.system(size: 11, weight: .semibold))
                .overlay {
                    FileDragSource(
                        model: model,
                        url: { model.widgets.voice.export(noteID, as: kind) },
                        dragImage: NSImage(systemSymbolName: kind == .text ? "doc.text" : "waveform", accessibilityDescription: nil)
                    )
                }
                .help("Drag out the \(name)")
            Button {
                isSaved = model.widgets.voice.saveToDownloads(noteID, as: kind) != nil
            } label: {
                Image(systemName: isSaved ? "checkmark" : "arrow.down.circle")
            }
            .help("Save \(name) to Downloads")
            .accessibilityLabel("Save \(name) to Downloads")
            Button {
                guard let url = model.widgets.voice.export(noteID, as: kind) else { return }
                model.tray.add([url])
                isInTray = true
            } label: {
                Image(systemName: isInTray ? "checkmark" : "tray.and.arrow.down")
            }
            .help("Add \(name) to the Tray")
            .accessibilityLabel("Add \(name) to the Tray")
        }
        .padding(.horizontal, 10)
        .frame(height: 26)
        .background(.white.opacity(0.07), in: Capsule())
    }
}

struct ClosedRecordingView: View {
    let started: Date
    let notchWidth: CGFloat?

    var body: some View {
        HStack(spacing: 0) {
            Image(systemName: "mic.fill")
                .foregroundStyle(.red)
                .frame(width: NotchGeometry.wingWidth)
            if let notchWidth {
                Color.clear.frame(width: notchWidth)
            } else {
                Text("Recording")
                    .frame(maxWidth: .infinity)
            }
            Text(started, style: .timer)
                .monospacedDigit()
                .multilineTextAlignment(.center)
                .frame(width: NotchGeometry.wingWidth)
        }
        .font(.system(size: 11, weight: .semibold))
        .lineLimit(1)
        .frame(maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Recording a voice note")
    }
}

struct VoiceSettingsView: View {
    let settings: AppSettings
    let store: VoiceStore

    var body: some View {
        @Bindable var settings = settings
        Section("Recording") {
            LabeledContent("Start or stop recording") { ShortcutLabel(hotKey: HotKeyCenter.record) }
            Toggle("Copy the transcript when it is ready", isOn: $settings.voiceAutoCopy)
            Picker("Live preview language", selection: $settings.voiceLanguage) {
                ForEach(VoiceLanguage.allCases) { language in
                    Text(language.name).tag(language)
                }
            }
            LabeledContent("Microphone") {
                switch store.access {
                case .granted: Text("Allowed")
                case .notDetermined: Text("Asked on first recording")
                case .denied:
                    Button("Open System Settings") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
            }
        }
        .onAppear { store.refreshAccess() }
        Section("Whisper model") {
            LabeledContent("Large v3 Turbo, \(WhisperEngine.sizeLabel)") {
                switch store.model {
                case .ready: Text("Downloaded")
                case let .downloading(fraction): ProgressView(value: fraction).frame(width: 120)
                case .missing, .failed: Button("Download") { store.downloadModel() }
                }
            }
            if case let .failed(message) = store.model {
                Text(message).foregroundStyle(.red)
            }
            Text("Audio and transcripts stay on this Mac.")
                .foregroundStyle(.secondary)
        }
    }
}
