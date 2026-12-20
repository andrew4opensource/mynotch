import AVFoundation
import Speech

enum MicrophoneAccess: Equatable {
    case notDetermined, granted, denied
}

@MainActor
protocol VoiceRecording: AnyObject {
    var access: MicrophoneAccess { get }
    func requestAccess() async
    func start(
        to url: URL,
        language: VoiceLanguage,
        preview: @escaping @MainActor (String) -> Void,
        interrupted: @escaping @MainActor () -> Void
    ) throws
    // Closes the audio file at once, so a note can be saved before the preview has caught up.
    func finish()
    func finalPreview() async -> String
    func cancelPreview()
}

private struct AudioChunk: @unchecked Sendable {
    let buffer: AVAudioPCMBuffer
}

private final class Resampler {
    private let converter: AVAudioConverter
    private let format: AVAudioFormat

    init?(from input: AVAudioFormat, to output: AVAudioFormat) {
        guard let converter = AVAudioConverter(from: input, to: output) else { return nil }
        if input.channelCount > 1, output.channelCount == 1 {
            converter.channelMap = [0]
        }
        self.converter = converter
        format = output
    }

    func convert(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        let ratio = format.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 32
        guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return nil }
        nonisolated(unsafe) var pending: AVAudioPCMBuffer? = buffer
        var error: NSError?
        converter.convert(to: output, error: &error) { _, status in
            guard let next = pending else {
                status.pointee = .noDataNow
                return nil
            }
            pending = nil
            status.pointee = .haveData
            return next
        }
        return error == nil && output.frameLength > 0 ? output : nil
    }
}

// Called on the audio thread, so the file and converter are only touched under the lock.
private final class AudioSink: @unchecked Sendable {
    private let lock = NSLock()
    private var file: AVAudioFile?
    private let resampler: Resampler
    private let chunks: AsyncStream<AudioChunk>.Continuation

    init(file: AVAudioFile, resampler: Resampler, chunks: AsyncStream<AudioChunk>.Continuation) {
        self.file = file
        self.resampler = resampler
        self.chunks = chunks
    }

    func write(_ buffer: AVAudioPCMBuffer) {
        lock.withLock {
            guard let file, let mono = resampler.convert(buffer) else { return }
            do {
                try file.write(from: mono)
            } catch {
                NSLog("mynotch could not write the voice note: \(error)")
            }
            chunks.yield(AudioChunk(buffer: mono))
        }
    }

    func close() {
        lock.withLock {
            file?.close()
            file = nil
            chunks.finish()
        }
    }
}

@MainActor
final class AVVoiceRecorder: VoiceRecording {
    struct NoMicrophone: LocalizedError {
        var errorDescription: String? { "No microphone is available." }
    }

    private var engine: AVAudioEngine?
    private var sink: AudioSink?
    private var observer: NSObjectProtocol?
    private var live: Task<String, Never>?

    var access: MicrophoneAccess {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: .granted
        case .notDetermined: .notDetermined
        default: .denied
        }
    }

    func requestAccess() async {
        _ = await AVCaptureDevice.requestAccess(for: .audio)
    }

    func start(
        to url: URL,
        language: VoiceLanguage,
        preview: @escaping @MainActor (String) -> Void,
        interrupted: @escaping @MainActor () -> Void
    ) throws {
        let engine = AVAudioEngine()
        let input = engine.inputNode.outputFormat(forBus: 0)
        guard input.sampleRate > 0, input.channelCount > 0,
              let mono = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1),
              let resampler = Resampler(from: input, to: mono) else { throw NoMicrophone() }
        let file = try AVAudioFile(
            forWriting: url,
            settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: mono.sampleRate,
                AVNumberOfChannelsKey: 1,
                AVEncoderBitRateKey: 64_000,
            ],
            commonFormat: .pcmFormatFloat32,
            interleaved: false
        )
        let (chunks, continuation) = AsyncStream.makeStream(of: AudioChunk.self)
        let sink = AudioSink(file: file, resampler: resampler, chunks: continuation)
        Self.tap(engine, format: input, into: sink)
        do {
            engine.prepare()
            try engine.start()
        } catch {
            engine.inputNode.removeTap(onBus: 0)
            sink.close()
            throw error
        }
        observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                if self?.engine?.isRunning == false { interrupted() }
            }
        }
        self.engine = engine
        self.sink = sink
        live = Task.detached { await Self.dictate(chunks, language: language, preview: preview) }
    }

    func finish() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        sink?.close()
        sink = nil
    }

    func finalPreview() async -> String {
        await live?.value ?? ""
    }

    func cancelPreview() {
        live?.cancel()
        live = nil
    }

    // A tap block made on the main actor would trap when the audio thread calls it.
    private nonisolated static func tap(_ engine: AVAudioEngine, format: AVAudioFormat, into sink: AudioSink) {
        engine.inputNode.installTap(onBus: 0, bufferSize: 4096, format: format) { buffer, _ in
            sink.write(buffer)
        }
    }

    private nonisolated static func dictate(
        _ chunks: AsyncStream<AudioChunk>,
        language: VoiceLanguage,
        preview: @escaping @MainActor (String) -> Void
    ) async -> String {
        guard #available(macOS 26, *) else { return "" }
        return await dictateWithSpeechAnalyzer(chunks, language: language, preview: preview)
    }

    @available(macOS 26, *)
    private nonisolated static func dictateWithSpeechAnalyzer(
        _ chunks: AsyncStream<AudioChunk>,
        language: VoiceLanguage,
        preview: @escaping @MainActor (String) -> Void
    ) async -> String {
        do {
            let transcriber = try await AppleDictation.transcriber(for: language, preset: .progressiveLongDictation)
            guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else { return "" }
            let analyzer = SpeechAnalyzer(modules: [transcriber])
            let (inputs, feed) = AsyncStream.makeStream(of: AnalyzerInput.self)
            let collector = Task {
                var text = DictationText()
                do {
                    for try await result in transcriber.results {
                        text.apply(String(result.text.characters), isFinal: result.isFinal)
                        await preview(text.text)
                    }
                } catch {
                    NSLog("mynotch lost the live preview: \(error)")
                }
                return text.text
            }
            try await analyzer.start(inputSequence: inputs)
            var resampler: Resampler?
            for await chunk in chunks {
                if resampler == nil { resampler = Resampler(from: chunk.buffer.format, to: format) }
                if let converted = resampler?.convert(chunk.buffer) {
                    feed.yield(AnalyzerInput(buffer: converted))
                }
            }
            feed.finish()
            if Task.isCancelled {
                await analyzer.cancelAndFinishNow()
                collector.cancel()
            } else {
                try await analyzer.finalizeAndFinishThroughEndOfInput()
            }
            return await collector.value
        } catch {
            NSLog("mynotch could not show a live preview: \(error)")
            return ""
        }
    }
}
