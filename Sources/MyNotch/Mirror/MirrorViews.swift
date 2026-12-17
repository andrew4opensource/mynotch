import AVFoundation
import AppKit
import SwiftUI

enum MirrorShape: String, CaseIterable, Identifiable {
    case rectangle, square, circle

    var id: String { rawValue }

    var aspectRatio: CGFloat? { self == .rectangle ? nil : 1 }

    func cornerRadius(for size: CGSize) -> CGFloat {
        self == .circle ? min(size.width, size.height) / 2 : 12
    }
}

enum CameraPrivacySettings {
    static func open() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera")!)
    }
}

struct MirrorWidget: View {
    let mirror: MirrorController
    let shape: MirrorShape
    let viewerID: UUID
    let requestAccess: () -> Void

    var body: some View {
        GeometryReader { proxy in
            let size = previewSize(in: proxy.size)
            let radius = shape.cornerRadius(for: size)
            tile(radius: radius, size: size)
                .frame(width: size.width, height: size.height)
                .background(.white.opacity(0.07))
                .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, 10)
        .onAppear { mirror.viewerAppeared(viewerID) }
        .onDisappear { mirror.viewerDisappeared(viewerID) }
    }

    private func previewSize(in available: CGSize) -> CGSize {
        guard shape.aspectRatio != nil else { return available }
        let side = min(available.width, available.height)
        return CGSize(width: side, height: side)
    }

    @ViewBuilder private func tile(radius: CGFloat, size: CGSize) -> some View {
        if mirror.isRunning {
            let framed = mirror.framing.transform(for: size)
            Button { mirror.stopCamera() } label: {
                CameraPreview(session: mirror.captureSession, cornerRadius: radius)
                    .scaleEffect(framed.scale)
                    .offset(framed.offset)
                    .animation(.spring(response: 0.6, dampingFraction: 0.9), value: mirror.framing)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Click to stop the camera")
            .accessibilityLabel("Stop the camera")
        } else {
            switch mirror.access {
            case .granted:
                prompt("web.camera", mirror.hasFailed ? "Camera unavailable" : "Mirror") { mirror.startCamera() }
            case .notDetermined:
                prompt("web.camera", "Allow camera", action: requestAccess)
            case .denied:
                prompt("video.slash", "Camera is off", action: CameraPrivacySettings.open)
            case .restricted:
                prompt("video.slash", "Restricted") {}
            }
        }
    }

    private func prompt(_ symbol: String, _ text: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 26))
                    .accessibilityHidden(true)
                Text(text)
                    .font(.system(size: 11))
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(Color(white: 0.62))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct CameraPreview: NSViewRepresentable {
    let session: AVCaptureSession
    let cornerRadius: CGFloat

    func makeNSView(context: Context) -> NSView {
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        layer.masksToBounds = true
        let view = NSView()
        view.layer = layer
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        view.layer?.cornerRadius = cornerRadius
    }
}

struct MirrorSettingsView: View {
    let settings: AppSettings
    let mirror: MirrorController

    var body: some View {
        @Bindable var settings = settings
        Section("Permission") {
            LabeledContent("Camera") { status }
            Text("The camera runs only while you see the preview, after you click it. Nothing is recorded.")
                .foregroundStyle(.secondary)
        }
        .task {
            while !Task.isCancelled {
                mirror.refresh()
                try? await Task.sleep(for: .seconds(2))
            }
        }
        Section("Preview") {
            Picker("Shape", selection: $settings.mirrorShape) {
                ForEach(MirrorShape.allCases) { shape in
                    Text(shape.rawValue.capitalized).tag(shape)
                }
            }
            Toggle("Auto-center on face", isOn: $settings.mirrorAutoCenter)
            Picker("Camera", selection: $settings.mirrorCameraID) {
                Text("Automatic").tag(String?.none)
                ForEach(mirror.cameras) { camera in
                    Text(camera.name).tag(String?.some(camera.id))
                }
                if let id = settings.mirrorCameraID, !mirror.cameras.contains(where: { $0.id == id }) {
                    Text("Disconnected camera").tag(String?.some(id))
                }
            }
        }
    }

    @ViewBuilder private var status: some View {
        switch mirror.access {
        case .granted:
            Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .notDetermined:
            Button("Allow…") {
                Task { await mirror.requestAccess() }
            }
        case .denied:
            Label("Denied", systemImage: "xmark.circle.fill").foregroundStyle(.red)
            Button("Open System Settings", action: CameraPrivacySettings.open)
        case .restricted:
            Label("Restricted by this Mac", systemImage: "lock.fill").foregroundStyle(.secondary)
        }
    }
}
