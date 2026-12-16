import AVFoundation
import CoreGraphics
import ScreenCaptureKit

enum ScreenCaptureAccess {
    static var isGranted: Bool { CGPreflightScreenCaptureAccess() }

    @discardableResult
    static func request() -> Bool { CGRequestScreenCaptureAccess() }

    static func ensure() async -> Bool {
        if !isGranted { request() }
        // Listing content is what makes macOS show its own prompt, so it has to happen before any overlay covers the screen.
        do {
            _ = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            return true
        } catch {
            return false
        }
    }
}

enum CaptureMicrophoneAccess {
    static func ensure() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: true
        case .notDetermined: await AVCaptureDevice.requestAccess(for: .audio)
        default: false
        }
    }
}

struct MicrophoneDevice: Identifiable, Equatable, Sendable {
    let id: String
    let name: String

    static func available() -> [MicrophoneDevice] {
        AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone, .external], mediaType: .audio, position: .unspecified)
            .devices
            .map { MicrophoneDevice(id: $0.uniqueID, name: $0.localizedName) }
    }
}

enum ScreenCaptureError: LocalizedError {
    case noDisplay
    case windowGone
    case noMicrophone
    case writerFailed(String)

    var errorDescription: String? {
        switch self {
        case .noDisplay: "No display to record."
        case .windowGone: "That window is no longer available."
        case .noMicrophone: "That microphone is not available."
        case let .writerFailed(reason): "Could not write the recording: \(reason)"
        }
    }
}

enum AudioTrack: Sendable {
    case microphone, system
}

struct CaptureOptions: Equatable, Sendable {
    var source: CaptureSource
    var systemAudio = true
    var microphone = false
    var microphoneID: String?
    var cameraURL: URL?
}

struct CaptureResult: Equatable, Sendable {
    var cameraRecorded = false
}

protocol ScreenRecording: AnyObject, Sendable {
    func start(to url: URL, options: CaptureOptions) async throws
    func stop() async throws -> CaptureResult
    func pause()
    func resume()
    func setMuted(_ track: AudioTrack, _ isMuted: Bool)
    func switchMicrophone(to id: String?) throws
}

final class DisplayRecorder: NSObject, ScreenRecording, SCStreamOutput, SCStreamDelegate, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    static let fragmentInterval = CMTime(seconds: 5, preferredTimescale: 600)
    private static let audioRate = 48_000
    private static var audioSettings: [String: Any] {
        [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: audioRate,
            AVNumberOfChannelsKey: 2,
            AVEncoderBitRateKey: 128_000,
        ]
    }

    private let queue = DispatchQueue(label: "mynotch.screen-capture")
    private var stream: SCStream?
    private var micSession: AVCaptureSession?

    private var writer: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var systemInput: AVAssetWriterInput?
    private var micInput: AVAssetWriterInput?
    private var cameraWriter: AVAssetWriter?
    private var cameraInput: AVAssetWriterInput?
    private var cameraSessionStarted = false
    private let camera: CameraCapture?
    private var sessionStart: CMTime?
    private var failure: Error?
    private var isFinishing = false

    private var isPaused = false
    private var pausedAt = CMTime.zero
    private var resumeFloor = CMTime.negativeInfinity
    private var pauseOffset = CMTime.zero
    private var mutedTracks = Set<AudioTrackKey>()

    init(camera: CameraCapture? = nil) {
        self.camera = camera
    }

    private enum AudioTrackKey: Hashable { case microphone, system }

    func start(to url: URL, options: CaptureOptions) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let ownApps = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        let configuration = SCStreamConfiguration()
        let filter: SCContentFilter
        let pointSize: CGSize
        switch options.source {
        case let .display(id):
            guard let display = Self.display(id, in: content) else { throw ScreenCaptureError.noDisplay }
            filter = SCContentFilter(display: display, excludingApplications: ownApps, exceptingWindows: [])
            pointSize = filter.contentRect.size
        case let .region(id, rect):
            guard let display = Self.display(id, in: content) else { throw ScreenCaptureError.noDisplay }
            filter = SCContentFilter(display: display, excludingApplications: ownApps, exceptingWindows: [])
            configuration.sourceRect = rect
            pointSize = rect.size
        case let .window(id):
            guard let window = content.windows.first(where: { $0.windowID == id }) else { throw ScreenCaptureError.windowGone }
            filter = SCContentFilter(desktopIndependentWindow: window)
            pointSize = filter.contentRect.size
        }
        let scale = CGFloat(filter.pointPixelScale)
        let width = Int(pointSize.width * scale) & ~1
        let height = Int(pointSize.height * scale) & ~1

        configuration.width = width
        configuration.height = height
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 60)
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        configuration.showsCursor = true
        configuration.queueDepth = 6
        if options.systemAudio {
            configuration.capturesAudio = true
            configuration.sampleRate = Self.audioRate
            configuration.channelCount = 2
            configuration.excludesCurrentProcessAudio = true
        }

        let micSession = try options.microphone ? makeMicrophoneSession(id: options.microphoneID) : nil

        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        writer.movieFragmentInterval = Self.fragmentInterval
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.hevc,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
        ])
        video.expectsMediaDataInRealTime = true
        guard writer.canAdd(video) else { throw ScreenCaptureError.writerFailed("video settings rejected") }
        writer.add(video)
        let system = options.systemAudio ? Self.makeAudioInput(in: writer) : nil
        let mic = micSession == nil ? nil : Self.makeAudioInput(in: writer)
        guard writer.startWriting() else {
            throw ScreenCaptureError.writerFailed(writer.error?.localizedDescription ?? "unknown")
        }
        var cameraWriter: AVAssetWriter?
        var cameraInput: AVAssetWriterInput?
        if let cameraURL = options.cameraURL, camera != nil {
            let output = try AVAssetWriter(outputURL: cameraURL, fileType: .mov)
            output.movieFragmentInterval = Self.fragmentInterval
            let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: Int(CameraCapture.frameSize.width),
                AVVideoHeightKey: Int(CameraCapture.frameSize.height),
                AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 4_000_000],
            ])
            input.expectsMediaDataInRealTime = true
            if output.canAdd(input) {
                output.add(input)
            }
            if output.inputs.contains(input), output.startWriting() {
                cameraWriter = output
                cameraInput = input
            }
        }

        let stream = SCStream(filter: filter, configuration: configuration, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        if options.systemAudio {
            try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue)
        }
        queue.sync {
            self.writer = writer
            self.videoInput = video
            self.systemInput = system
            self.micInput = mic
            self.sessionStart = nil
            self.failure = nil
            self.isFinishing = false
            self.isPaused = false
            self.resumeFloor = .negativeInfinity
            self.pauseOffset = .zero
            self.mutedTracks = []
            self.cameraWriter = cameraWriter
            self.cameraInput = cameraInput
            self.cameraSessionStarted = false
        }
        if cameraWriter != nil {
            camera?.setSink { [weak self] sample in
                self?.queue.async { self?.writeCamera(sample.buffer) }
            }
        }
        self.stream = stream
        self.micSession = micSession
        try await stream.startCapture()
        micSession?.startRunning()
    }

    func stop() async throws -> CaptureResult {
        camera?.setSink(nil)
        let stream = self.stream
        self.stream = nil
        let micSession = self.micSession
        self.micSession = nil
        try? await stream?.stopCapture()
        micSession?.stopRunning()
        let cameraState = queue.sync { () -> (AVAssetWriter, AVAssetWriterInput, Bool)? in
            defer {
                cameraWriter = nil
                cameraInput = nil
            }
            guard let cameraWriter, let cameraInput else { return nil }
            return (cameraWriter, cameraInput, cameraSessionStarted)
        }
        let state = queue.sync { () -> (AVAssetWriter, [AVAssetWriterInput], Error?)? in
            guard let writer else { return nil }
            isFinishing = true
            let inputs = [videoInput, systemInput, micInput].compactMap { $0 }
            self.writer = nil
            videoInput = nil
            systemInput = nil
            micInput = nil
            return (writer, inputs, failure)
        }
        guard let (writer, inputs, failure) = state else { return CaptureResult() }
        var result = CaptureResult()
        if let (cameraWriter, cameraInput, started) = cameraState {
            if started, cameraWriter.status == .writing {
                cameraInput.markAsFinished()
                await cameraWriter.finishWriting()
                result.cameraRecorded = cameraWriter.status == .completed
            } else {
                cameraWriter.cancelWriting()
            }
        }
        if let failure { throw failure }
        guard writer.status == .writing, queue.sync(execute: { sessionStart != nil }) else {
            throw ScreenCaptureError.writerFailed(writer.error?.localizedDescription ?? "nothing was captured")
        }
        for input in inputs { input.markAsFinished() }
        await writer.finishWriting()
        if writer.status == .failed {
            throw ScreenCaptureError.writerFailed(writer.error?.localizedDescription ?? "unknown")
        }
        return result
    }

    func pause() {
        queue.async {
            guard !self.isPaused else { return }
            self.isPaused = true
            self.pausedAt = CMClockGetTime(CMClockGetHostTimeClock())
        }
    }

    func resume() {
        queue.async {
            guard self.isPaused else { return }
            let now = CMClockGetTime(CMClockGetHostTimeClock())
            self.pauseOffset = CMTimeAdd(self.pauseOffset, CMTimeSubtract(now, self.pausedAt))
            self.resumeFloor = now
            self.isPaused = false
        }
    }

    func switchMicrophone(to id: String?) throws {
        guard let session = micSession else { return }
        guard let device = id.flatMap({ AVCaptureDevice(uniqueID: $0) }) ?? AVCaptureDevice.default(for: .audio),
              let input = try? AVCaptureDeviceInput(device: device)
        else { throw ScreenCaptureError.noMicrophone }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        for existing in session.inputs { session.removeInput(existing) }
        guard session.canAddInput(input) else { throw ScreenCaptureError.noMicrophone }
        session.addInput(input)
    }

    func setMuted(_ track: AudioTrack, _ isMuted: Bool) {
        let key: AudioTrackKey = track == .microphone ? .microphone : .system
        queue.async {
            if isMuted { self.mutedTracks.insert(key) } else { self.mutedTracks.remove(key) }
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        switch type {
        case .screen:
            guard Self.isCompleteFrame(sampleBuffer) else { return }
            write(sampleBuffer, to: videoInput, muting: nil)
        case .audio:
            write(sampleBuffer, to: systemInput, muting: .system)
        default:
            break
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        write(sampleBuffer, to: micInput, muting: .microphone)
    }

    func stream(_ stream: SCStream, didStopWithError error: any Error) {
        queue.async { self.failure = error }
    }

    private func write(_ buffer: CMSampleBuffer, to input: AVAssetWriterInput?, muting key: AudioTrackKey?) {
        guard !isFinishing, let writer, let input, buffer.isValid, CMSampleBufferGetNumSamples(buffer) > 0,
              !isPaused, buffer.presentationTimeStamp >= resumeFloor
        else { return }
        if let key, mutedTracks.contains(key) { return }
        guard let adjusted = Self.retimed(buffer, by: pauseOffset) else { return }
        let time = adjusted.presentationTimeStamp
        if let start = sessionStart {
            guard time >= start else { return }
        } else {
            writer.startSession(atSourceTime: time)
            sessionStart = time
        }
        guard input.isReadyForMoreMediaData else { return }
        if !input.append(adjusted), writer.status == .failed {
            failure = writer.error
        }
    }

    private func writeCamera(_ buffer: CMSampleBuffer) {
        guard !isFinishing, let cameraWriter, let cameraInput, let start = sessionStart,
              buffer.isValid, CMSampleBufferGetNumSamples(buffer) > 0,
              !isPaused, buffer.presentationTimeStamp >= resumeFloor,
              let adjusted = Self.retimed(buffer, by: pauseOffset),
              adjusted.presentationTimeStamp >= start,
              cameraWriter.status == .writing
        else { return }
        if !cameraSessionStarted {
            cameraWriter.startSession(atSourceTime: start)
            cameraSessionStarted = true
        }
        if cameraInput.isReadyForMoreMediaData {
            cameraInput.append(adjusted)
        }
    }

    private static func retimed(_ buffer: CMSampleBuffer, by offset: CMTime) -> CMSampleBuffer? {
        guard offset != .zero else { return buffer }
        var count = CMItemCount(0)
        CMSampleBufferGetSampleTimingInfoArray(buffer, entryCount: 0, arrayToFill: nil, entriesNeededOut: &count)
        var timings = [CMSampleTimingInfo](repeating: CMSampleTimingInfo(), count: count)
        CMSampleBufferGetSampleTimingInfoArray(buffer, entryCount: count, arrayToFill: &timings, entriesNeededOut: &count)
        for index in timings.indices {
            timings[index].presentationTimeStamp = CMTimeSubtract(timings[index].presentationTimeStamp, offset)
            if timings[index].decodeTimeStamp.isValid {
                timings[index].decodeTimeStamp = CMTimeSubtract(timings[index].decodeTimeStamp, offset)
            }
        }
        var copy: CMSampleBuffer?
        CMSampleBufferCreateCopyWithNewTiming(allocator: nil, sampleBuffer: buffer, sampleTimingEntryCount: count, sampleTimingArray: timings, sampleBufferOut: &copy)
        return copy
    }

    private static func makeAudioInput(in writer: AVAssetWriter) -> AVAssetWriterInput? {
        let input = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
        input.expectsMediaDataInRealTime = true
        guard writer.canAdd(input) else { return nil }
        writer.add(input)
        return input
    }

    private func makeMicrophoneSession(id: String?) throws -> AVCaptureSession {
        guard let device = id.flatMap({ AVCaptureDevice(uniqueID: $0) }) ?? AVCaptureDevice.default(for: .audio),
              let input = try? AVCaptureDeviceInput(device: device)
        else { throw ScreenCaptureError.noMicrophone }
        let output = AVCaptureAudioDataOutput()
        output.audioSettings = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: Self.audioRate,
            AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ]
        output.setSampleBufferDelegate(self, queue: queue)
        let session = AVCaptureSession()
        guard session.canAddInput(input), session.canAddOutput(output) else { throw ScreenCaptureError.noMicrophone }
        session.addInput(input)
        session.addOutput(output)
        return session
    }

    private static func isCompleteFrame(_ buffer: CMSampleBuffer) -> Bool {
        guard let attachments = CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let raw = attachments.first?[.status] as? Int,
              let status = SCFrameStatus(rawValue: raw)
        else { return false }
        return status == .complete
    }

    private static func display(_ id: CGDirectDisplayID, in content: SCShareableContent) -> SCDisplay? {
        content.displays.first { $0.displayID == id } ?? content.displays.first
    }

    static func windows() async -> [CaptureWindow] {
        guard let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true) else { return [] }
        let me = ProcessInfo.processInfo.processIdentifier
        return content.windows.compactMap { window in
            guard window.windowLayer == 0, window.isOnScreen,
                  window.owningApplication?.processID != me,
                  window.frame.width >= 80, window.frame.height >= 60
            else { return nil }
            let app = window.owningApplication?.applicationName ?? ""
            return CaptureWindow(id: window.windowID, frame: window.frame, title: window.title ?? "", appName: app)
        }
    }
}
