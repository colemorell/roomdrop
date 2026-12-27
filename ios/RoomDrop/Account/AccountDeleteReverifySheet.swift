import FirebaseAuth
import SwiftUI

struct AccountDeleteReverifySheet: View {
    @Environment(\.dismiss) private var dismiss

    let onDeleteSucceeded: () -> Void

    @State private var otp = ""
    @FocusState private var otpFocused: Bool
    @State private var verificationID: String?
    @State private var isSending = false
    @State private var isWorking = false
    @State private var errorMessage: String?
    @State private var resendCooldownRemaining = 0
    @State private var resendCooldownTask: Task<Void, Never>?

    private let resendCooldownSeconds = 60

    private let pillVerticalPadding: CGFloat = 16

    private var phone: String? {
        Auth.auth().currentUser?.phoneNumber
    }

    private var canDelete: Bool {
        otp.count >= 6 && verificationID != nil && !isWorking
    }

    private var canResend: Bool {
        !isSending && phone != nil && resendCooldownRemaining == 0
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 20) {
                Text("Deleting your account requires a recent sign-in. We’ll text a code to your phone number on file.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if let phone {
                    Text(phone)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(RoomDropTheme.primaryLabel)
                }

                if isSending {
                    HStack(spacing: 10) {
                        RoomDropSplashSpinner(diameter: 22)
                        Text("Sending code…")
                            .font(.subheadline)
                            .foregroundStyle(RoomDropTheme.secondaryLabel75)
                    }
                }

                RoomDropRunnerOTPField(otp: $otp, isFocused: $otpFocused)

                Button {
                    Task { await verifyAndDelete() }
                } label: {
                    Group {
                        if isWorking {
                            RoomDropSplashSpinner(palette: .onCTA, diameter: 22)
                        } else {
                            Text("Delete account")
                                .font(.body.weight(.semibold))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, pillVerticalPadding)
                }
                .buttonStyle(.glassProminent)
                .tint(RoomDropTheme.cta)
                .disabled(!canDelete)

                Button {
                    Task { await sendCode() }
                } label: {
                    Text(resendCooldownRemaining > 0 ? "Resend code in \(resendCooldownRemaining)s" : "Resend code")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, pillVerticalPadding)
                }
                .buttonStyle(.glass)
                .disabled(!canResend)

                Spacer()
            }
            .padding(24)
            .navigationTitle("Verify")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .alert("Couldn’t complete", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
            .task {
                await sendCode()
            }
        }
    }

    private func startResendCooldown() {
        resendCooldownTask?.cancel()
        resendCooldownRemaining = resendCooldownSeconds
        resendCooldownTask = Task { @MainActor in
            while !Task.isCancelled, resendCooldownRemaining > 0 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if Task.isCancelled { break }
                resendCooldownRemaining -= 1
            }
        }
    }

    private func sendCode() async {
        guard let phone, !phone.isEmpty else {
            errorMessage = "No phone number on this account."
            return
        }
        guard !isSending else { return }
        isSending = true
        defer { isSending = false }
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            PhoneAuthProvider.provider().verifyPhoneNumber(phone, uiDelegate: RoomDropPhoneAuthUIDelegate.shared) { vid, error in
                Task { @MainActor in
                    if let error {
                        errorMessage = error.localizedDescription
                        cont.resume()
                        return
                    }
                    verificationID = vid
                    otp = ""
                    otpFocused = true
                    startResendCooldown()
                    cont.resume()
                }
            }
        }
    }

    private func verifyAndDelete() async {
        guard let vid = verificationID, otp.count >= 6 else { return }
        guard let user = Auth.auth().currentUser else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            let credential = PhoneAuthProvider.provider().credential(withVerificationID: vid, verificationCode: otp)
            try await user.reauthenticate(with: credential)
            try await user.delete()
            dismiss()
            onDeleteSucceeded()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
