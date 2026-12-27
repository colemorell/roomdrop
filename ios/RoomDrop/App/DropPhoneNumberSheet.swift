import FirebaseFirestore
import OSLog
import SwiftUI
import UIKit
import FirebaseFunctions

private enum DropPhoneNumberSheetLog {
    static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "RoomDrop",
        category: "drop.phoneLinkage"
    )
}

struct DropPhoneNumberSheet: View {
    let userId: String
    let orderId: String
    let twilioNumberE164: String
    var buildingKey: String?
    var deliverySummary: String?
    var onContinueToHandoff: () -> Void
    var onCanceled: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var courierCapability: CourierCapability
    @Namespace private var deliveryAppInstructionsNamespace

    private enum ToolbarTransition {
        static let deliveryAppInstructions = "drop-phone-delivery-app-instructions"
    }
    @State private var copied = false
    @State private var showInstructions = false
    @State private var linkageVerified = false
    @State private var hasLeftForDeliveryApp = false
    @State private var scheduledHandoffAdvance = false
    @State private var listenError: String?
    @State private var orderListener: ListenerRegistration?
    @State private var showContactSupport = false
    @State private var showCancelDropAlert = false
    @State private var cancelInFlight = false
    @State private var cancelError: String?

    private var displayPhone: String {
        RoomDropE164Display.format(twilioNumberE164)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if hasLeftForDeliveryApp && !linkageVerified {
                        Text("Looks like we’re waiting on your delivery service now.")
                            .font(.title2.weight(.bold))
                            .foregroundStyle(RoomDropTheme.primaryLabel)
                            .fixedSize(horizontal: false, vertical: true)

                        Text("If we don’t hear from them we’ll let you know — you’re good to leave the app or stay on this screen.")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(RoomDropTheme.primaryLabel)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text("Here’s the phone number for your order. Copy it.")
                            .font(.title2.weight(.bold))
                            .foregroundStyle(RoomDropTheme.primaryLabel)
                            .fixedSize(horizontal: false, vertical: true)

                        Text("This step may take up to 10 minutes while your delivery app sends the first text to this number.")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(RoomDropTheme.primaryLabel)
                            .fixedSize(horizontal: false, vertical: true)

                        Text("Use this number in your delivery app as the gift recipient phone so we receive status texts. After we see the first message for this order, you can continue to handoff tracking.")
                            .font(.subheadline)
                            .foregroundStyle(RoomDropTheme.secondaryLabel75)
                    }

                    Button {
                        UIPasteboard.general.string = twilioNumberE164
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        copied = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                            copied = false
                        }
                    } label: {
                        HStack {
                            Text(displayPhone)
                                .font(.system(size: 22, weight: .semibold, design: .rounded))
                                .foregroundStyle(RoomDropTheme.primaryLabel)
                            Spacer()
                            Image(systemName: copied ? "checkmark.circle.fill" : "doc.on.doc")
                                .font(.title2)
                                .foregroundStyle(RoomDropTheme.cta)
                        }
                        .padding(18)
                        .frame(maxWidth: .infinity)
                        .background(RoomDropTheme.groupedFill)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(RoomDropTheme.primaryLabel.opacity(0.35), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)

                    if linkageVerified {
                        Label("Number is linked — we’re receiving updates for this order.", systemImage: "checkmark.circle.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.green.opacity(0.85))
                    } else {
                        HStack(spacing: 8) {
                            RoomDropSplashSpinner(diameter: 22)
                            Text("Waiting for the first delivery text to this number…")
                                .font(.caption)
                                .foregroundStyle(RoomDropTheme.secondaryLabel75)
                        }
                    }

                    if let listenError {
                        Text(listenError)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }

                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        showContactSupport = true
                    } label: {
                        Text("Contact customer service")
                            .font(.body.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                    }
                    .buttonStyle(.glass)
                    .tint(Color.red)

                    Button {
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        openURL(DeliveryAppLinks.homeURL)
                    } label: {
                        Text(hasLeftForDeliveryApp ? "Return to delivery app" : "Open delivery app")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(RoomDropTheme.cta)
                }
                .padding(.horizontal, RoomDropTheme.screenEdgePadding)
                .padding(.vertical, 16)
            }
            .background(RoomDropTheme.background)
            .navigationTitle("Your order number")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        showCancelDropAlert = true
                    }
                    .foregroundStyle(RoomDropTheme.cta)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("", systemImage: "info.circle") {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        showInstructions = true
                    }
                    .foregroundStyle(RoomDropTheme.cta)
                    .matchedTransitionSource(id: ToolbarTransition.deliveryAppInstructions, in: deliveryAppInstructionsNamespace)
                    .accessibilityLabel("Delivery app instructions")
                }
            }
        }
        .onAppear {
            startOrderListener()
            RoomDropAppDelegate.schedulePushPermissionRequestAfterConfirmationAppears()
            HandoffLiveActivityManager.startIfNeeded(orderId: orderId)
        }
        .onDisappear {
            orderListener?.remove()
            orderListener = nil
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background && !linkageVerified {
                hasLeftForDeliveryApp = true
            }
        }
        .onChange(of: linkageVerified) { _, isLinked in
            guard isLinked else { return }
            guard !cancelInFlight else { return }
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                advanceToHandoffIfNeeded()
            }
        }
        .sheet(isPresented: $showInstructions) {
            DeliveryAppInstructionsSheet(phoneDisplay: displayPhone, phoneE164: twilioNumberE164)
                .navigationTransition(
                    .zoom(sourceID: ToolbarTransition.deliveryAppInstructions, in: deliveryAppInstructionsNamespace)
                )
        }
        .sheet(isPresented: $showContactSupport) {
            NavigationStack {
                ContactSupportView()
            }
        }
        .alert("Couldn’t cancel order", isPresented: Binding(
            get: { cancelError != nil },
            set: { if !$0 { cancelError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(cancelError ?? "")
        }
        .alert("Cancel this drop?", isPresented: $showCancelDropAlert) {
            Button("No", role: .cancel) {}
            Button("Yes", role: .destructive) {
                Task { await performCancelOrderFromPhoneSheet() }
            }
        } message: {
            Text(RoomDropCustomerCancelCooldown.cancelConfirmationMessage)
        }
    }

    private func advanceToHandoffIfNeeded() {
        guard !scheduledHandoffAdvance else { return }
        guard !cancelInFlight else { return }
        scheduledHandoffAdvance = true
        onContinueToHandoff()
    }

    private func performCancelOrderFromPhoneSheet() async {
        guard !cancelInFlight else { return }
        cancelInFlight = true
        defer { cancelInFlight = false }
        do {
            try await RoomDropFunctionsService.updateOrderStatusManual(orderId: orderId, nextStatus: "canceled")
            await MainActor.run {
                onCanceled?()
                dismiss()
            }
        } catch {
            await MainActor.run {
                cancelError = friendlyCancelError(error)
            }
        }
    }

    private func friendlyCancelError(_ error: Error) -> String {
        let ns = error as NSError
        if ns.domain == FunctionsErrorDomain, ns.code == FunctionsErrorCode.internal.rawValue {
            return "Couldn’t cancel this order. Try again, or update the app if this keeps happening."
        }
        return error.localizedDescription
    }

    private func startOrderListener() {
        listenError = nil
        guard !userId.isEmpty else {
            listenError = "Not signed in."
            return
        }
        let ref = Firestore.firestore()
            .collection("users")
            .document(userId)
            .collection("orders")
            .document(orderId)
        orderListener = ref.addSnapshotListener { snap, err in
            Task { @MainActor in
                if let err {
                    listenError = err.localizedDescription
                    DropPhoneNumberSheetLog.logger.error(
                        "Order listener error orderId=\(orderId): \(err.localizedDescription)"
                    )
                    return
                }
                guard let data = snap?.data() else {
                    DropPhoneNumberSheetLog.logger.warning(
                        "Order snapshot missing data orderId=\(orderId) exists=\(snap?.exists ?? false)"
                    )
                    return
                }
                let status = data["status"] as? String ?? ""
                if status == "canceled" {
                    linkageVerified = false
                    return
                }
                let lastRaw = data["lastRawMessageId"] as? String
                let hasMsg = lastRaw != nil
                let linked = hasMsg || status != "awaiting_order_text"
                DropPhoneNumberSheetLog.logger.debug(
                    "Order update orderId=\(orderId) status=\(status) lastRawMessageId=\(lastRaw ?? "nil") linkageReady=\(String(describing: linked))"
                )
                if linked {
                    linkageVerified = true
                }
            }
        }
    }
}

struct DeliveryAppInstructionsSheet: View {
    let phoneDisplay: String
    let phoneE164: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Text("Get delivery texts into RoomDrop")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(RoomDropTheme.primaryLabel)

                    instructionStep(
                        number: 1,
                        title: "Order as a gift (or use recipient phone)",
                        body: "In checkout, use the gift option or any field that asks for a recipient phone—not only your own account phone."
                    )

                    instructionStep(
                        number: 2,
                        title: "Paste the RoomDrop number",
                        body: "Enter \(phoneDisplay) wherever your delivery app asks for the gift recipient’s number. That routes SMS updates to us so we can link the order and show handoff status."
                    )

                    instructionStep(
                        number: 3,
                        title: "Keep your real name if you want",
                        body: "You can use your normal name and address. What matters for RoomDrop is that this pooled number appears on the order so we receive the merchant texts."
                    )

                    Button {
                        UIPasteboard.general.string = phoneE164
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    } label: {
                        Label("Copy \(phoneDisplay)", systemImage: "doc.on.doc")
                            .font(.body.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(RoomDropTheme.cta)
                    .padding(.top, 4)
                }
                .padding(.horizontal, RoomDropTheme.screenEdgePadding)
                .padding(.vertical, 16)
            }
            .background(RoomDropTheme.background)
            .navigationTitle("Instructions")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func instructionStep(number: Int, title: String, body: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(number)")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 22, height: 22)
                    .background(RoomDropTheme.cta)
                    .clipShape(Circle())
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(RoomDropTheme.primaryLabel)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(body)
                .font(.subheadline)
                .foregroundStyle(RoomDropTheme.secondaryLabel75)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 30)
        }
    }
}

enum RoomDropE164Display {
    static func format(_ e164: String) -> String {
        let digits = e164.filter(\.isNumber)
        guard digits.count >= 10 else { return e164 }
        let c = digits.count == 11 && digits.hasPrefix("1") ? String(digits.dropFirst()) : digits
        guard c.count == 10 else { return e164 }
        let a = c.prefix(3), b = c.dropFirst(3).prefix(3), d = c.suffix(4)
        return "(\(a)) \(b)-\(d)"
    }
}
