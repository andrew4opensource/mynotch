import AVFoundation
import AppKit
import Observation

enum CameraAccess: Equatable {
    case notDetermined, granted, denied, restricted
}

struct CameraInfo: Identifiable, Equatable {
    var id: String
    var name: String
}

@MainActor
protocol CameraSource: AnyObject {
    var access: CameraAccess { get }
    var captureSession: AVCaptureSession { get }
    func requestAccess() async
    func cameras() -> [CameraInfo]
    func start(cameraID: String?, failed: @escaping @MainActor () -> Void)
    func stop()
}

@MainActor
@Observable
final class MirrorController {
    private(set) var access: CameraAccess
    private(set) var cameras: [CameraInfo] = []
    private(set) var isRunning = false
    private(set) var hasFailed = false

    @ObservationIgnored private let source: CameraSource
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private var viewers: Set<UUID> = []
    @ObservationIgnored private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    init(settings: AppSettings, source: CameraSource = AVCameraSource()) {
        self.settings = settings
        self.source = source
        access = source.access
    }

    var captureSession: AVCaptureSession { source.captureSession }

    func start() {
        let workspace = NSWorkspace.shared.notificationCenter
        observers = [
            NSWorkspace.willSleepNotification,
            NSWorkspace.screensDidSleepNotification,
            NSWorkspace.sessionDidResignActiveNotification,
        ].map { (workspace, observeStop($0, in: workspace)) }
        let distributed = DistributedNotificationCenter.default()
        observers.append((distributed, observeStop(Notification.Name("com.apple.screenIsLocked"), in: distributed)))
    }

    func refresh() {
        access = source.access
        cameras = source.cameras()
    }

    func viewerAppeared(_ id: UUID) {
        viewers.insert(id)
        refresh()
    }

    func viewerDisappeared(_ id: UUID) {
        guard viewers.remove(id) != nil, viewers.isEmpty else { return }
        stopCamera()
    }

    func requestAccess() async {
        // A menu bar app is not active on its own, and the system prompt can open behind other windows.
        NSApp?.activate()
        await source.requestAccess()
        refresh()
    }

    func startCamera() {
        refresh()
        guard access == .granted, !viewers.isEmpty else { return }
        hasFailed = false
        isRunning = true
        source.start(cameraID: settings.mirrorCameraID) { [weak self] in
            self?.isRunning = false
            self?.hasFailed = true
        }
    }

    func stopCamera() {
        guard isRunning else { return }
        isRunning = false
        source.stop()
    }

    func applySettings() {
        guard isRunning else { return }
        stopCamera()
        startCamera()
    }

    private func observeStop(_ name: Notification.Name, in center: NotificationCenter) -> NSObjectProtocol {
        center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.stopCamera() }
        }
    }
}

// AVCaptureSession is only touched on the serial queue, apart from handing it to the preview layer.
private final class CaptureWorker: @unchecked Sendable {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "mynotch.mirror")

    func start(cameraID: String?, failed: @escaping @Sendable () -> Void) {
        queue.async { [self] in
            guard let device = cameraID.flatMap(AVCaptureDevice.init(uniqueID:))
                ?? AVCaptureDevice.default(for: .video),
                let input = try? AVCaptureDeviceInput(device: device) else {
                failed()
                return
            }
            session.beginConfiguration()
            session.inputs.forEach(session.removeInput)
            guard session.canAddInput(input) else {
                session.commitConfiguration()
                failed()
                return
            }
            session.addInput(input)
            session.commitConfiguration()
            for connection in session.connections where connection.isVideoMirroringSupported {
                connection.automaticallyAdjustsVideoMirroring = false
                connection.isVideoMirrored = true
            }
            session.startRunning()
        }
    }

    func stop() {
        queue.async { [self] in
            session.stopRunning()
            // Dropping the input releases the camera, so its indicator light goes out.
            session.inputs.forEach(session.removeInput)
        }
    }
}

@MainActor
final class AVCameraSource: CameraSource {
    private let worker = CaptureWorker()

    var captureSession: AVCaptureSession { worker.session }

    var access: CameraAccess {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: .granted
        case .notDetermined: .notDetermined
        case .restricted: .restricted
        default: .denied
        }
    }

    func requestAccess() async {
        _ = await AVCaptureDevice.requestAccess(for: .video)
    }

    func cameras() -> [CameraInfo] {
        AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera, .deskViewCamera],
            mediaType: .video,
            position: .unspecified
        )
        .devices.map { CameraInfo(id: $0.uniqueID, name: $0.localizedName) }
    }

    func start(cameraID: String?, failed: @escaping @MainActor () -> Void) {
        worker.start(cameraID: cameraID) {
            Task { @MainActor in failed() }
        }
    }

    func stop() {
        worker.stop()
    }
}
