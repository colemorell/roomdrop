import SwiftUI
import UIKit

struct RunnerStudentIDCaptureView: View {
    @Binding var image: UIImage?
    var existingImageUrl: String?
    @Binding var scannedStudentId: String?

    @State private var showScanCapture = false
    @State private var studentIdManualEntryKeptOpen = false

    private var cameraAvailable: Bool {
        UIImagePickerController.isSourceTypeAvailable(.camera)
    }

    private var hasPhoto: Bool {
        image != nil || existingImageUrl != nil
    }

    private var hasCompleteStudentId: Bool {
        RunnerApplicationService.completeCanonicalStudentIdNumber(from: scannedStudentId) != nil
    }

    private var needsManualStudentIdEntry: Bool {
        hasPhoto && (!hasCompleteStudentId || studentIdManualEntryKeptOpen)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 240)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14)
                            .stroke(Color.black.opacity(0.12), lineWidth: 1)
                    )
            } else if existingImageUrl != nil {
                Text("Photo on file")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            if hasCompleteStudentId, let id = RunnerApplicationService.completeCanonicalStudentIdNumber(from: scannedStudentId) {
                Text("Student ID # \(id)")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(RoomDropTheme.primaryLabel)
            }

            if needsManualStudentIdEntry {
                manualStudentIdPrompt
            }

            if cameraAvailable {
                if hasPhoto {
                    Button {
                        showScanCapture = true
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
                        showScanCapture = true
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
        .onAppear { updateStudentIdManualEntryKeptOpen() }
        .onChange(of: image) { _, _ in updateStudentIdManualEntryKeptOpen() }
        .onChange(of: existingImageUrl) { _, _ in updateStudentIdManualEntryKeptOpen() }
        .onChange(of: scannedStudentId) { _, _ in updateStudentIdManualEntryKeptOpen() }
        .fullScreenCover(isPresented: $showScanCapture) {
            NavigationStack {
                RunnerStudentIDScanCaptureView(
                    onPhoto: { captured in
                        image = captured
                    },
                    onDismiss: {
                        showScanCapture = false
                    }
                )
            }
        }
    }

    private func updateStudentIdManualEntryKeptOpen() {
        guard hasPhoto else {
            studentIdManualEntryKeptOpen = false
            return
        }
        if RunnerApplicationService.completeCanonicalStudentIdNumber(from: scannedStudentId) == nil {
            studentIdManualEntryKeptOpen = true
        }
    }

    private var manualStudentIdPrompt: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("We didn’t get your student ID from the photo.")
                .font(.subheadline)
                .foregroundStyle(Color.black)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("Enter at least \(RunnerApplicationService.minimumStudentIdDigitCount) digits below.")
                .font(.caption)
                .foregroundStyle(Color.black.opacity(0.55))
                .frame(maxWidth: .infinity, alignment: .leading)
            TextField("Student ID number", text: Binding(
                get: { scannedStudentId ?? "" },
                set: { new in
                    let digits = new.filter { $0.isNumber }
                    scannedStudentId = digits.isEmpty ? nil : digits
                }
            ))
            .keyboardType(.numberPad)
            .textContentType(.none)
            .autocorrectionDisabled()
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(Color.black)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background {
                Capsule()
                    .fill(RoomDropTheme.groupedFill)
            }
            .overlay {
                Capsule()
                    .strokeBorder(Color.black.opacity(0.14), lineWidth: 1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
