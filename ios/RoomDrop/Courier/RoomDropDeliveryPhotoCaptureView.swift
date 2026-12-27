import AVFoundation
import SwiftUI
import UIKit

struct RoomDropDeliveryPhotoCaptureView: View {
    let onPhoto: (UIImage) -> Void
    let onDismiss: () -> Void

    @State private var shutterCount = 0
    @State private var cameraFailed = false

    private static func deliveryCaptionBottomPadding() -> CGFloat {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let bottom: CGFloat = {
            for scene in scenes {
                if let w = scene.windows.first(where: \.isKeyWindow) {
                    return w.safeAreaInsets.bottom
                }
            }
            return scenes.first?.windows.first?.safeAreaInsets.bottom ?? 0
        }()
        return max(20, bottom + 8)
    }

    var body: some View {
        Group {
            if cameraFailed {
                unavailableContent
                    .navigationTitle("Delivery photo")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { deliveryCloseToolbar }
                    .toolbarBackground(.visible, for: .navigationBar)
                    .toolbarBackground(RoomDropTheme.background, for: .navigationBar)
                    .toolbarColorScheme(.light, for: .navigationBar)
                    .tint(.primary)
            } else {
                deliveryCaptureChrome
                    .navigationTitle("Delivery photo")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { deliveryActiveToolbar }
                    .toolbarBackground(.hidden, for: .navigationBar)
                    .toolbarColorScheme(.dark, for: .navigationBar)
                    .tint(.white)
            }
        }
    }

    @ToolbarContentBuilder
    private var deliveryActiveToolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("", systemImage: "xmark") {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                onDismiss()
            }
            .accessibilityLabel("Close")
        }
    }

    @ToolbarContentBuilder
    private var deliveryCloseToolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("", systemImage: "xmark") {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                onDismiss()
            }
            .accessibilityLabel("Close")
        }
    }

    private var deliveryCaptureChrome: some View {
        ZStack(alignment: .top) {
            DeliveryPhotoCameraCaptureRepresentable(
                shutterCount: $shutterCount,
                onCaptured: { image in
                    onPhoto(image)
                    onDismiss()
                },
                onSetupFailed: { cameraFailed = true }
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                LinearGradient(
                    stops: [
                        .init(color: .black.opacity(0.72), location: 0),
                        .init(color: .black.opacity(0.38), location: 0.42),
                        .init(color: .black.opacity(0.12), location: 0.78),
                        .init(color: .clear, location: 1),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 132)
                .frame(maxWidth: .infinity)
                .ignoresSafeArea(edges: .top)

                Spacer(minLength: 0)
            }
            .allowsHitTesting(false)

            VStack(spacing: 0) {
                Spacer(minLength: 0)

                ZStack(alignment: .bottom) {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0),
                            .init(color: .black.opacity(0.22), location: 0.38),
                            .init(color: .black.opacity(0.55), location: 0.78),
                            .init(color: .black.opacity(0.72), location: 1),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 220)
                    .frame(maxWidth: .infinity)
                    .allowsHitTesting(false)

                    VStack(spacing: 14) {
                        Text("Capture the completed drop-off. Tap the shutter when you’re ready.")
                            .font(.system(size: 14, weight: .regular))
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.35), radius: 2, x: 0, y: 1)
                            .padding(.horizontal, 24)

                        Text("Show the order at the door if asked.")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.white.opacity(0.92))

                        Button {
                            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                            shutterCount += 1
                        } label: {
                            ZStack {
                                Circle()
                                    .strokeBorder(Color.white.opacity(0.92), lineWidth: 4)
                                    .frame(width: 72, height: 72)
                                Circle()
                                    .fill(Color.white)
                                    .frame(width: 62, height: 62)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Take photo")

                        Color.clear.frame(height: Self.deliveryCaptionBottomPadding())
                    }
                    .padding(.top, 12)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .ignoresSafeArea(edges: .bottom)
        }
    }

    private var unavailableContent: some View {
        VStack(spacing: 16) {
            Image(systemName: "camera.viewfinder")
                .font(.system(size: 44))
                .foregroundStyle(.secondary)
            Text("Camera isn’t available.")
                .font(.system(size: 17, weight: .semibold))
                .multilineTextAlignment(.center)
                .foregroundStyle(.primary)
            Text("Use a device with a camera, or check Settings ▸ Privacy ▸ Camera.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct DeliveryPhotoCameraCaptureRepresentable: UIViewControllerRepresentable {
    @Binding var shutterCount: Int
    let onCaptured: (UIImage) -> Void
    let onSetupFailed: () -> Void

    func makeUIViewController(context: Context) -> DeliveryPhotoCameraViewController {
        let vc = DeliveryPhotoCameraViewController()
        vc.onCaptured = onCaptured
        vc.onSetupFailed = onSetupFailed
        return vc
    }

    func updateUIViewController(_ uiViewController: DeliveryPhotoCameraViewController, context: Context) {
        guard shutterCount > context.coordinator.lastShutterCount else { return }
        context.coordinator.lastShutterCount = shutterCount
        uiViewController.capturePhoto()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    final class Coordinator {
        var lastShutterCount: Int = 0
    }
}

private final class DeliveryPhotoCameraViewController: UIViewController, AVCapturePhotoCaptureDelegate {
    var onCaptured: ((UIImage) -> Void)?
    var onSetupFailed: (() -> Void)?

    private let session = AVCaptureSession()
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private let photoOutput = AVCapturePhotoOutput()
    private var isConfigured = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !isConfigured else {
            session.startRunning()
            return
        }
        Task {
            await configureSession()
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        session.stopRunning()
    }

    private func configureSession() async {
        let authorized = await Self.requestCameraAccess()
        guard authorized else {
            await MainActor.run { onSetupFailed?() }
            return
        }
        session.beginConfiguration()
        session.sessionPreset = .photo

        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input),
              session.canAddOutput(photoOutput)
        else {
            session.commitConfiguration()
            await MainActor.run { onSetupFailed?() }
            return
        }
        session.addInput(input)
        session.addOutput(photoOutput)
        session.commitConfiguration()

        await MainActor.run {
            let layer = AVCaptureVideoPreviewLayer(session: session)
            layer.videoGravity = .resizeAspectFill
            layer.frame = view.bounds
            view.layer.insertSublayer(layer, at: 0)
            previewLayer = layer
            isConfigured = true
            session.startRunning()
        }
    }

    private static func requestCameraAccess() async -> Bool {
        await withCheckedContinuation { cont in
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .authorized:
                cont.resume(returning: true)
            case .notDetermined:
                AVCaptureDevice.requestAccess(for: .video) { ok in
                    cont.resume(returning: ok)
                }
            default:
                cont.resume(returning: false)
            }
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }

    func capturePhoto() {
        guard session.isRunning else { return }
        let settings = AVCapturePhotoSettings()
        photoOutput.capturePhoto(with: settings, delegate: self)
    }

    func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishProcessingPhoto photo: AVCapturePhoto,
        error: Error?
    ) {
        if error != nil { return }
        guard let data = photo.fileDataRepresentation(),
              let image = UIImage(data: data) else { return }
        DispatchQueue.main.async {
            self.onCaptured?(image)
        }
    }
}
