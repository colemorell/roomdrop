import SwiftUI
import UIKit

struct RunnerSelfieCaptureView: View {
    @Binding var image: UIImage?
    var existingImageUrl: String?

    @State private var showScanner = false

    private var cameraAvailable: Bool {
        UIImagePickerController.isSourceTypeAvailable(.camera)
    }

    private var hasPhoto: Bool {
        image != nil || existingImageUrl != nil
    }

    var body: some View {
        VStack(alignment: .center, spacing: 12) {
            if let image {
                SelfiePreviewCircle(image: image)
                    .frame(maxWidth: .infinity)
            } else if existingImageUrl != nil {
                Text("Photo on file")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if cameraAvailable {
                if hasPhoto {
                    Button {
                        showScanner = true
                    } label: {
                        Text("Retake photo")
                            .font(.system(size: 16, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .frame(height: 54)
                    }
                    .buttonStyle(.glass)
                    .padding(.horizontal, -RoomDropTheme.cardInnerPadding)
                } else {
                    Button {
                        showScanner = true
                    } label: {
                        Text("Take photo")
                            .font(.system(size: 17, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .frame(height: 54)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(RoomDropTheme.cta)
                }
            } else {
                Text("Camera isn’t available on this device.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .fullScreenCover(isPresented: $showScanner) {
            NavigationStack {
                RunnerSelfieScanCaptureView(
                    onPhoto: { captured in
                        image = captured
                    },
                    onDismiss: {
                        showScanner = false
                    }
                )
            }
        }
    }
}

private struct SelfiePreviewCircle: View {
    let image: UIImage

    private var diameter: CGFloat {
        min(220, UIScreen.main.bounds.width - 80)
    }

    var body: some View {
        Image(uiImage: image)
            .resizable()
            .scaledToFill()
            .frame(width: diameter, height: diameter)
            .clipShape(Circle())
            .overlay(Circle().stroke(Color.black.opacity(0.12), lineWidth: 1))
    }
}
