import AVFoundation
import AppKit
import SwiftUI

@MainActor
final class CameraBubbleController {
    private let store: RecordStore
    private let camera: CameraCapture
    private var panel: NSPanel?
    private var dragStart: (mouse: CGPoint, layout: CameraLayout)?
    private var runningDeviceID: String?
    private var isRunning = false

    init(store: RecordStore, camera: CameraCapture) {
        self.store = store
        self.camera = camera
    }

    func sync() {
        let shouldShow = store.isBarPresented && store.isCameraEnabled
        guard shouldShow, let area = captureArea() else {
            hide()
            return
        }
        if !isRunning || runningDeviceID != store.cameraID {
            camera.start(deviceID: store.cameraID)
            runningDeviceID = store.cameraID
            isRunning = true
        }
        let panel = panel ?? makePanel()
        self.panel = panel
        panel.setFrame(RegionGeometry.bubbleFrame(for: store.cameraLayout, in: area), display: true)
        panel.orderFrontRegardless()
    }

    private func hide() {
        panel?.close()
        panel = nil
        if isRunning {
            camera.stop()
            isRunning = false
            runningDeviceID = nil
        }
    }

    private func makePanel() -> NSPanel {
        let view = CameraBubbleView(
            store: store,
            session: camera.session,
            drag: { [weak self] isStart in self?.drag(isStart: isStart) },
            resize: { [weak self] isStart in self?.resize(isStart: isStart) }
        )
        let hosting = NSHostingView(rootView: view)
        hosting.sizingOptions = []
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.contentView = hosting
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        return panel
    }

    private func drag(isStart: Bool) {
        guard let area = captureArea() else { return }
        let mouse = NSEvent.mouseLocation
        if isStart || dragStart == nil {
            dragStart = (mouse, store.cameraLayout)
            return
        }
        guard let start = dragStart else { return }
        var layout = start.layout
        layout.centerX += Double((mouse.x - start.mouse.x) / area.width)
        layout.centerY -= Double((mouse.y - start.mouse.y) / area.height)
        store.updateCameraLayout(layout)
    }

    private func resize(isStart: Bool) {
        guard let area = captureArea() else { return }
        let mouse = NSEvent.mouseLocation
        if isStart || dragStart == nil {
            dragStart = (mouse, store.cameraLayout)
            return
        }
        guard let start = dragStart else { return }
        var layout = start.layout
        layout.width += Double((mouse.x - start.mouse.x) * 2 / area.width)
        store.updateCameraLayout(layout)
    }

    func endGesture() {
        dragStart = nil
    }

    func captureArea() -> CGRect? {
        let screens = NSScreen.screens
        func frame(of id: CGDirectDisplayID) -> CGRect? {
            screens.first { $0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID == id }?.frame
        }
        switch store.source {
        case let .display(id):
            return frame(of: id) ?? screens.first?.frame
        case let .region(id, rect):
            return frame(of: id).map { RegionGeometry.screenRect(forRegion: rect, onScreen: $0) }
        case .window:
            guard let window = store.window, let primary = screens.first else { return nil }
            return RegionGeometry.screenRect(forGlobal: window.frame, primaryHeight: primary.frame.height)
        case nil:
            return nil
        }
    }
}

private struct CameraPreview: NSViewRepresentable {
    let session: AVCaptureSession

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        layer.frame = view.bounds
        layer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        view.layer?.addSublayer(layer)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

struct CameraBubbleView: View {
    let store: RecordStore
    let session: AVCaptureSession
    let drag: (Bool) -> Void
    let resize: (Bool) -> Void

    @State private var isHovering = false
    @State private var isDragging = false
    @State private var isResizing = false

    var body: some View {
        let layout = store.cameraLayout
        GeometryReader { proxy in
            let shape = RoundedRectangle(cornerRadius: layout.shape.cornerFraction * min(proxy.size.width, proxy.size.height), style: .continuous)
            CameraPreview(session: session)
                .scaleEffect(x: layout.mirrored ? -1 : 1, y: 1)
                .clipShape(shape)
                .overlay(shape.strokeBorder(.white, lineWidth: layout.hasBorder ? 2 : 0))
                .contentShape(shape)
                .gesture(
                    DragGesture(minimumDistance: 0, coordinateSpace: .global)
                        .onChanged { _ in
                            drag(!isDragging)
                            isDragging = true
                        }
                        .onEnded { _ in isDragging = false }
                )
                .overlay(alignment: .bottom) {
                    if isHovering { controls(layout).padding(.bottom, 8) }
                }
                .overlay(alignment: .bottomTrailing) {
                    if isHovering { resizeHandle }
                }
        }
        .onHover { isHovering = $0 }
        .environment(\.colorScheme, .dark)
    }

    private func controls(_ layout: CameraLayout) -> some View {
        HStack(spacing: 2) {
            ForEach(CameraShape.allCases) { shape in
                control(shape.symbol, selected: layout.shape == shape, label: shape.title) {
                    var next = layout
                    next.shape = shape
                    store.updateCameraLayout(next)
                }
            }
            control("arrow.left.and.right.righttriangle.left.righttriangle.right", selected: layout.mirrored, label: "Mirror") {
                var next = layout
                next.mirrored.toggle()
                store.updateCameraLayout(next)
            }
        }
        .padding(3)
        .background(.black.opacity(0.7), in: Capsule())
    }

    private func control(_ symbol: String, selected: Bool, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .frame(width: 22, height: 22)
                .background(.white.opacity(selected ? 0.25 : 0), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }

    private var resizeHandle: some View {
        Image(systemName: "arrow.up.left.and.arrow.down.right")
            .font(.system(size: 9, weight: .bold))
            .frame(width: 22, height: 22)
            .background(.black.opacity(0.7), in: Circle())
            .contentShape(Circle())
            .padding(6)
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .global)
                    .onChanged { _ in
                        resize(!isResizing)
                        isResizing = true
                    }
                    .onEnded { _ in isResizing = false }
            )
            .accessibilityLabel("Resize")
    }
}
