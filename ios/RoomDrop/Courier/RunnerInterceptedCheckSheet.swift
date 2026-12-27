import SwiftUI

struct RunnerInterceptedCheckSheet: View {
    let orderId: String
    @Environment(\.dismiss) private var dismiss

    @State private var message = ""
    @State private var editorHeight: CGFloat = 120
    @State private var submitting = false
    @State private var submitted = false
    @State private var submitError: String?

    private var trimmed: String { message.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var wordCount: Int { trimmed.split(separator: " ").count }
    private var canSubmit: Bool { wordCount >= 6 }

    var body: some View {
        NavigationStack {
            ScrollView {
                HStack {
                    Spacer(minLength: 0)
                    VStack(alignment: .leading, spacing: 20) {
                        if submitted {
                            submittedContent
                        } else {
                            formContent
                        }
                    }
                    .frame(maxWidth: RoomDropTheme.maxFormWidth, alignment: .leading)
                    Spacer(minLength: 0)
                }
                .roomDropScrollHStackFullWidth()
                .padding(.horizontal, RoomDropTheme.screenEdgePadding)
                .padding(.vertical, 16)
            }
            .background(RoomDropTheme.background)
            .navigationTitle("Just checking in")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(RoomDropTheme.background, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .tint(RoomDropTheme.cta)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Dismiss") { dismiss() }
                        .foregroundStyle(RoomDropTheme.cta)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Link(destination: RoomDropSupportRouter.supportPhoneTelURL) {
                        Image(systemName: "exclamationmark.bubble")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(RoomDropTheme.cta)
                    }
                    .accessibilityLabel("Call support")
                }
            }
            .alert("Couldn\u{2019}t submit", isPresented: Binding(
                get: { submitError != nil },
                set: { if !$0 { submitError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(submitError ?? "")
            }
        }
    }

    private var formContent: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Describe the situation")
                .font(.title2.weight(.semibold))
                .foregroundStyle(RoomDropTheme.primaryLabel)

            Text("You marked this order as intercepted a while ago but haven\u{2019}t delivered yet. Tell us what\u{2019}s going on so we can help.")
                .font(.subheadline)
                .foregroundStyle(RoomDropTheme.secondaryLabel75)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 8) {
                Text("What\u{2019}s happening?")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(RoomDropTheme.primaryLabel)

                GeometryReader { geo in
                    ZStack(alignment: .topLeading) {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(RoomDropTheme.background)
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(RoomDropTheme.primaryLabel.opacity(0.2), lineWidth: 1)
                        RoomDropMeasuredTextEditor(
                            text: $message,
                            width: geo.size.width,
                            height: $editorHeight,
                            minHeight: 120
                        )
                    }
                    .frame(height: editorHeight)
                }
                .frame(height: editorHeight)
            }

            Button {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                Task { await submit() }
            } label: {
                HStack(spacing: 10) {
                    if submitting { RoomDropSplashSpinner(palette: .onCTA, diameter: 22) }
                    Text(submitting ? "Submitting\u{2026}" : "Submit")
                        .font(.system(size: 17, weight: .semibold))
                }
                .frame(maxWidth: .infinity)
                .frame(height: 54)
            }
            .buttonStyle(.glassProminent)
            .tint(RoomDropTheme.cta)
            .disabled(!canSubmit || submitting)
        }
    }

    private var submittedContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 44))
                .foregroundStyle(RoomDropTheme.cta)

            Text("Got it \u{2014} thanks for letting us know.")
                .font(.title3.weight(.semibold))
                .foregroundStyle(RoomDropTheme.primaryLabel)

            Text("Our team may follow up if needed. Get back to the delivery when you can.")
                .font(.subheadline)
                .foregroundStyle(RoomDropTheme.secondaryLabel75)
                .fixedSize(horizontal: false, vertical: true)

            Button("Done") { dismiss() }
                .font(.system(size: 17, weight: .semibold))
                .frame(maxWidth: .infinity)
                .frame(height: 54)
                .buttonStyle(.glassProminent)
                .tint(RoomDropTheme.cta)
        }
    }

    private func submit() async {
        submitting = true
        submitError = nil
        do {
            try await RoomDropFunctionsService.submitInterceptedCheckResponse(
                orderId: orderId,
                message: trimmed
            )
            await MainActor.run {
                submitting = false
                submitted = true
            }
        } catch {
            await MainActor.run {
                submitting = false
                submitError = error.localizedDescription
            }
        }
    }
}
