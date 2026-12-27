import SwiftUI
import UIKit
import AVFoundation

struct RunnerStudentIDScanCaptureView: View {
    let onPhoto: (UIImage) -> Void
    let onDismiss: () -> Void

    @State private var shutterCount = 0
    @State private var cameraFailed = false

    private static func scannerCaptionBottomPadding() -> CGFloat {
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
                    .navigationTitle("Scan")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { scannerCloseToolbar }
                    .toolbarBackground(.visible, for: .navigationBar)
                    .toolbarColorScheme(.light, for: .navigationBar)
                    .tint(.primary)
            } else {
                scannerWithSystemStyleGradients
                    .navigationTitle("Scan")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { scannerActiveToolbar }
                    .toolbarBackground(.hidden, for: .navigationBar)
                    .toolbarColorScheme(.dark, for: .navigationBar)
                    .tint(.white)
            }
        }
    }

    @ToolbarContentBuilder
    private var scannerActiveToolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("", systemImage: "xmark") {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                onDismiss()
            }
            .accessibilityLabel("Close")
        }
    }

    @ToolbarContentBuilder
    private var scannerCloseToolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("", systemImage: "xmark") {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                onDismiss()
            }
            .accessibilityLabel("Close")
        }
    }

    private var scannerWithSystemStyleGradients: some View {
        ZStack(alignment: .top) {
            RunnerIDCameraCaptureRepresentable(
                shutterCount: $shutterCount,
                onCaptured: { image in
                    onPhoto(image)
                    onDismiss()
                },
                onSetupFailed: {
                    cameraFailed = true
                }
            )
            .ignoresSafeArea()

            studentIdScanFrameGuide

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
                    .frame(height: 200)
                    .frame(maxWidth: .infinity)
                    .allowsHitTesting(false)

                    VStack(spacing: 18) {
                        Text("Position your student ID in the frame, then tap the shutter.")
                            .font(.system(size: 14, weight: .regular))
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.35), radius: 2, x: 0, y: 1)
                            .padding(.horizontal, 24)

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

                        Color.clear.frame(height: Self.scannerCaptionBottomPadding())
                    }
                    .padding(.top, 12)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .ignoresSafeArea(edges: .bottom)
        }
    }

    private static let cardOutlineAspectWidthOverHeight: CGFloat = 85.60 / 53.98

    private var studentIdScanFrameGuide: some View {
        GeometryReader { geo in
            let horizontalInset: CGFloat = 28
            let maxWidth = geo.size.width - horizontalInset * 2
            let width = min(maxWidth, geo.size.width * 0.78)
            let height = width / Self.cardOutlineAspectWidthOverHeight
            let centerY = geo.size.height * 0.39

            ZStack {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(Color.black.opacity(0.42), lineWidth: 5)
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.98),
                                Color.white.opacity(0.72),
                                Color.white.opacity(0.55),
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 2.5
                    )
            }
            .frame(width: width, height: height)
            .position(x: geo.size.width / 2, y: centerY)
        }
        .allowsHitTesting(false)
    }

    private var unavailableContent: some View {
        VStack(spacing: 16) {
            Image(systemName: "camera.viewfinder")
                .font(.system(size: 44))
                .foregroundStyle(.secondary)
            Text("Camera isn’t available.")
                .font(.system(size: 16, weight: .regular))
                .multilineTextAlignment(.center)
                .foregroundStyle(.primary)
            Text("Use a device with a camera, or check Settings ▸ Privacy ▸ Camera.")
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct RunnerIDCameraCaptureRepresentable: UIViewControllerRepresentable {
    @Binding var shutterCount: Int
    let onCaptured: (UIImage) -> Void
    let onSetupFailed: () -> Void

    func makeUIViewController(context: Context) -> RunnerIDCameraViewController {
        let vc = RunnerIDCameraViewController()
        vc.onCaptured = onCaptured
        vc.onSetupFailed = onSetupFailed
        return vc
    }

    func updateUIViewController(_ uiViewController: RunnerIDCameraViewController, context: Context) {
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

private final class RunnerIDCameraViewController: UIViewController, AVCapturePhotoCaptureDelegate {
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
