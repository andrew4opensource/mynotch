import AVFoundation
import Speech

protocol TimedTranscribing: Sendable {
    func segments(for audio: URL, language: VoiceLanguage) async throws -> [TranscriptSegment]
}

struct AppleTimedTranscriber: TimedTranscribing {
    func segments(for audio: URL, language: VoiceLanguage) async throws -> [TranscriptSegment] {
        guard #available(macOS 26, *) else { throw AppleDictation.RequiresNewerMac() }
        return try await segmentsWithSpeechAnalyzer(for: audio, language: language)
    }

    @available(macOS 26, *)
    private func segmentsWithSpeechAnalyzer(for audio: URL, language: VoiceLanguage) async throws -> [TranscriptSegment] {
        let transcriber = try await AppleDictation.transcriber(for: language, preset: .timeIndexedLongDictation)
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let collector = Task {
            var segments: [TranscriptSegment] = []
            for try await result in transcriber.results where result.isFinal {
                segments += Self.segments(from: result.text, fallback: result.range)
            }
            return segments
        }
        do {
            _ = try await analyzer.analyzeSequence(from: AVAudioFile(forReading: audio))
            try await analyzer.finalizeAndFinishThroughEndOfInput()
        } catch {
            collector.cancel()
            await analyzer.cancelAndFinishNow()
            throw error
        }
        return try await collector.value
    }
}

extension AppleTimedTranscriber {
    private static let phraseLength = 60

    @available(macOS 26, *)
    static func segments(from text: AttributedString, fallback: CMTimeRange) -> [TranscriptSegment] {
        var segments: [TranscriptSegment] = []
        var phrase = ""
        var start: Double?
        var end = 0.0
        func flush() {
            let trimmed = phrase.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, let start {
                segments.append(TranscriptSegment(start: start, end: max(end, start), text: trimmed))
            }
            phrase = ""
            start = nil
        }
        for run in text.runs {
            let piece = String(text[run.range].characters)
            guard let range = run.audioTimeRange else {
                phrase += piece
                continue
            }
            if start == nil { start = range.start.seconds }
            end = range.end.seconds
            phrase += piece
            let last = piece.trimmingCharacters(in: .whitespaces).last
            if phrase.count >= phraseLength || last.map({ ".?!".contains($0) }) == true { flush() }
        }
        if start == nil, !phrase.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            start = fallback.start.seconds
            end = fallback.end.seconds
        }
        flush()
        return segments
    }
}

enum RecordingAudio {
    static func isPlayable(_ url: URL) async -> Bool {
        guard FileManager.default.fileExists(atPath: url.path) else { return false }
        let asset = AVURLAsset(url: url)
        guard let playable = try? await asset.load(.isPlayable), playable,
              let duration = try? await asset.load(.duration), duration.seconds > 0
        else { return false }
        return true
    }

    static func extractMicrophone(from screen: URL, to destination: URL) async throws {
        let asset = AVURLAsset(url: screen)
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        guard tracks.count >= 2 else { throw RecordingExportError.failed("no microphone track") }
        let duration = try await asset.load(.duration)
        let composition = AVMutableComposition()
        guard let track = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw RecordingExportError.sessionUnavailable
        }
        try track.insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: tracks[1], at: .zero)
        guard let session = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetAppleM4A) else {
            throw RecordingExportError.sessionUnavailable
        }
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: destination)
        try await session.export(to: destination, as: .m4a)
    }
}
