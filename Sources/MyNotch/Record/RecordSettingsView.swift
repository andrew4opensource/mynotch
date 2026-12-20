import SwiftUI

struct RecordSettingsView: View {
    let settings: AppSettings
    let store: RecordStore

    var body: some View {
        @Bindable var settings = settings
        @Bindable var store = store
        Section("Recording") {
            LabeledContent("Open the recorder, or stop") { ShortcutLabel(hotKey: HotKeyCenter.screenRecord) }
            Toggle("3-2-1 countdown", isOn: $store.isCountdownEnabled)
            Text("Recordings are saved to the MyNotch folder in Movies.")
                .foregroundStyle(.secondary)
        }
        Section("Transcript") {
            Toggle("Transcribe recordings made with the microphone on", isOn: $settings.autoTranscribeRecordings)
            Picker("Engine", selection: $settings.recordTranscriptionEngine) {
                ForEach(TranscriptionEngine.allCases.filter { $0 == .whisper || AppleSpeech.isAvailable }) { Text($0.title).tag($0) }
            }
            Picker("Language", selection: $settings.voiceLanguage) {
                ForEach(VoiceLanguage.allCases) { Text($0.name).tag($0) }
            }
            Text("Apple needs no download but requires macOS 26. Whisper uses the model from the Voice settings. Only your microphone is transcribed, and everything stays on this Mac.")
                .foregroundStyle(.secondary)
        }
    }
}
