import AVFoundation
import Speech

struct DictationText {
    private var final = ""
    private var volatile = ""

    var text: String {
        (final + volatile).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    mutating func apply(_ segment: String, isFinal: Bool) {
        if isFinal {
            final += segment
            volatile = ""
        } else {
            volatile = segment
        }
    }
}

protocol FileDictating: Sendable {
    func transcribe(_ url: URL, language: VoiceLanguage) async throws -> String
}

struct AppleDictation: FileDictating {
    struct Unsupported: LocalizedError {
        var errorDescription: String? { "Apple dictation is not available for this language." }
    }

    static func transcriber(for language: VoiceLanguage, preset: DictationTranscriber.Preset) async throws -> DictationTranscriber {
        guard let locale = await DictationTranscriber.supportedLocale(equivalentTo: language.locale) else {
            throw Unsupported()
        }
        let transcriber = DictationTranscriber(locale: locale, preset: preset)
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await request.downloadAndInstall()
        }
        return transcriber
    }

    func transcribe(_ url: URL, language: VoiceLanguage) async throws -> String {
        let transcriber = try await Self.transcriber(for: language, preset: .longDictation)
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let collector = Task {
            var text = DictationText()
            for try await result in transcriber.results {
                text.apply(String(result.text.characters), isFinal: result.isFinal)
            }
            return text.text
        }
        do {
            _ = try await analyzer.analyzeSequence(from: AVAudioFile(forReading: url))
            try await analyzer.finalizeAndFinishThroughEndOfInput()
        } catch {
            collector.cancel()
            await analyzer.cancelAndFinishNow()
            throw error
        }
        return try await collector.value
    }
}
