import AVFoundation

struct CameraDevice: Identifiable, Equatable, Sendable {
    let id: String
    let name: String

    static func available() -> [CameraDevice] {
        AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera], mediaType: .video, position: .unspecified)
            .devices
            .map { CameraDevice(id: $0.uniqueID, name: $0.localizedName) }
    }
}

enum CameraCaptureAccess {
    static func ensure() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: true
        case .notDetermined: await AVCaptureDevice.requestAccess(for: .video)
        default: false
        }
    }
}

struct SendableSampleBuffer: @unchecked Sendable {
    let buffer: CMSampleBuffer
}

final class CameraCapture: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    static let frameSize = CGSize(width: 1280, height: 720)

    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "mynotch.camera")
    private let lock = NSLock()
    private var sink: (@Sendable (SendableSampleBuffer) -> Void)?
    private var isConfigured = false
    private var deviceID: String?

    func setSink(_ sink: (@Sendable (SendableSampleBuffer) -> Void)?) {
        lock.withLock { self.sink = sink }
    }

    func start(deviceID: String?) {
        queue.async {
            self.configure(deviceID: deviceID)
            if !self.session.isRunning { self.session.startRunning() }
        }
    }

    func stop() {
        queue.async {
            if self.session.isRunning { self.session.stopRunning() }
        }
    }

    private func configure(deviceID: String?) {
        guard let device = deviceID.flatMap({ AVCaptureDevice(uniqueID: $0) }) ?? AVCaptureDevice.default(for: .video),
              !(isConfigured && self.deviceID == device.uniqueID),
              let input = try? AVCaptureDeviceInput(device: device)
        else { return }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        for existing in session.inputs { session.removeInput(existing) }
        if session.canSetSessionPreset(.hd1280x720) { session.sessionPreset = .hd1280x720 }
        if session.canAddInput(input) { session.addInput(input) }
        if !isConfigured {
            let output = AVCaptureVideoDataOutput()
            output.alwaysDiscardsLateVideoFrames = true
            output.setSampleBufferDelegate(self, queue: queue)
            if session.canAddOutput(output) { session.addOutput(output) }
            isConfigured = true
        }
        self.deviceID = device.uniqueID
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let sink = lock.withLock { self.sink }
        sink?(SendableSampleBuffer(buffer: sampleBuffer))
    }
}
