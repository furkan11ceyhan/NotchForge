import SwiftUI
import AVFoundation

public struct IslandMirrorView: View {
    @ObservedObject var permissions = PermissionManager.shared
    @ObservedObject var settings = AppSettings.shared

    public init() {}

    public var body: some View {
        Group {
            if permissions.cameraStatus == .authorized {
                ZStack(alignment: .bottomLeading) {
                    CameraPreviewRepresentable()
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    HStack(spacing: 5) {
                        Circle()
                            .fill(Color.green)
                            .frame(width: 6, height: 6)
                        Text(settings.t("island.camera_privacy"))
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.9))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.black.opacity(0.55), in: Capsule())
                    .padding(7)
                }
                .frame(height: 112)
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "camera.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(.white.opacity(0.65))
                    Text(settings.t("island.camera_needed"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                    Text(settings.t("island.camera_privacy"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.55))
                    HStack(spacing: 8) {
                        Button(settings.t("app.request_permission")) {
                            permissions.request(.camera)
                        }
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color.cyan.opacity(0.85), in: Capsule())
                        .foregroundStyle(.black)
                        .buttonStyle(.plain)

                        if permissions.cameraStatus == .denied {
                            Button(settings.t("app.open_settings")) {
                                permissions.openSystemSettings(for: .camera)
                            }
                            .font(.system(size: 11, weight: .medium))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color.white.opacity(0.14), in: Capsule())
                            .foregroundStyle(.white)
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 112)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
    }
}

private struct CameraPreviewRepresentable: NSViewRepresentable {
    func makeNSView(context: Context) -> CameraPreviewNSView {
        let view = CameraPreviewNSView()
        view.startSession()
        return view
    }

    func updateNSView(_ nsView: CameraPreviewNSView, context: Context) {}

    static func dismantleNSView(_ nsView: CameraPreviewNSView, coordinator: ()) {
        nsView.stopSession()
    }
}

private final class CameraPreviewNSView: NSView {
    private let session = AVCaptureSession()
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private let sessionQueue = DispatchQueue(label: "com.notchforge.camera", qos: .userInitiated)
    private var isConfigured = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        wantsLayer = true
    }

    override func layout() {
        super.layout()
        previewLayer?.frame = bounds
    }

    func startSession() {
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            if !self.isConfigured {
                guard let device = AVCaptureDevice.default(for: .video),
                      let input = try? AVCaptureDeviceInput(device: device),
                      self.session.canAddInput(input)
                else { return }
                self.session.beginConfiguration()
                self.session.sessionPreset = .medium
                self.session.addInput(input)
                self.session.commitConfiguration()
                self.isConfigured = true

                DispatchQueue.main.async {
                    let layer = AVCaptureVideoPreviewLayer(session: self.session)
                    layer.videoGravity = .resizeAspectFill
                    layer.frame = self.bounds
                    if let connection = layer.connection, connection.isVideoMirroringSupported {
                        connection.automaticallyAdjustsVideoMirroring = false
                        connection.isVideoMirrored = true
                    }
                    self.layer?.addSublayer(layer)
                    self.previewLayer = layer
                }
            }
            if !self.session.isRunning {
                self.session.startRunning()
            }
        }
    }

    func stopSession() {
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            if self.session.isRunning {
                self.session.stopRunning()
            }
        }
    }
}
