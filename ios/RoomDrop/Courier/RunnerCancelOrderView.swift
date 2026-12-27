import SwiftUI
import FirebaseAuth
import FirebaseFirestore

enum RunnerCancelReason: String, CaseIterable, Identifiable {
    case somethingCameUp     = "something_came_up"
    case cantFindLocation    = "cant_find_location"
    case dontWantToDoOrder   = "dont_want_to_do_order"

    var id: String { rawValue }

    var displayTitle: String {
        switch self {
        case .somethingCameUp:   return "Something came up"
        case .cantFindLocation:  return "I can't find the location"
        case .dontWantToDoOrder: return "I don't want to do this order"
        }
    }

    var displaySubtitle: String {
        switch self {
        case .somethingCameUp:
            return "No strike. Add a note if you\u{2019}d like."
        case .cantFindLocation:
            return "No strike. Tell us where you\u{2019}re stuck so we can help the customer."
        case .dontWantToDoOrder:
            return "Adds a strike to your account. Tell us what happened."
        }
    }

    var followUpPrompt: String {
        switch self {
        case .somethingCameUp:   return "Anything we should know? (optional)"
        case .cantFindLocation:  return "Describe where you\u{2019}re stuck so we can help the customer."
        case .dontWantToDoOrder: return "Tell us what happened. Required before you can submit."
        }
    }

    var isFollowUpRequired: Bool {
        switch self {
        case .somethingCameUp:   return false
        case .cantFindLocation, .dontWantToDoOrder: return true
        }
    }

    var isStrikeable: Bool { self == .dontWantToDoOrder }

    var minimumWordCount: Int { isFollowUpRequired ? 6 : 0 }
}

struct RunnerCancelOrderView: View {
    let orderId: String
    let courierDocId: String
    var onCanceled: () -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var selectedReason: RunnerCancelReason?
    @State private var message = ""
    @State private var editorHeight: CGFloat = 120
    @State private var activeStrikes = 0
    @State private var loadingStrikes = true
    @State private var submitting = false
    @State private var submitError: String?

    private static let strikeLimit = 3

    private var trimmedMessage: String { message.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var wordCount: Int { trimmedMessage.split(separator: " ").count }

    private var canSubmit: Bool {
        guard let reason = selectedReason else { return false }
        if reason.isFollowUpRequired { return wordCount >= reason.minimumWordCount }
        return true
    }

    private var isBlocked: Bool { activeStrikes >= Self.strikeLimit }

    var body: some View {
        ScrollView {
            HStack {
                Spacer(minLength: 0)
                VStack(alignment: .leading, spacing: 24) {
                    if loadingStrikes {
                        loadingContent
                    } else if isBlocked {
                        blockedContent
                    } else {
                        mainContent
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
        .navigationTitle("Cancel drop")
        .navigationBarTitleDisplayMode(.inline)
        .liquidGlassNavigationBarChrome()
        .tint(RoomDropTheme.cta)
        .alert("Couldn't cancel", isPresented: Binding(
            get: { submitError != nil },
            set: { if !$0 { submitError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(submitError ?? "")
        }
        .task { await loadStrikes() }
    }

    private var loadingContent: some View {
        VStack(spacing: 16) {
            RoomDropSplashSpinner()
            Text("Loading your account…")
                .font(.subheadline)
                .foregroundStyle(RoomDropTheme.secondaryLabel75)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 60)
    }

    private var blockedContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Deliveries paused")
                .font(.title2.weight(.semibold))
                .foregroundStyle(RoomDropTheme.primaryLabel)

            Text("You've reached \(Self.strikeLimit) strikes this month. You won't be able to take new drops until your strikes expire. Strikes reset 30 days after each incident.")
                .font(.subheadline)
                .foregroundStyle(RoomDropTheme.secondaryLabel75)
                .fixedSize(horizontal: false, vertical: true)

            NavigationLink {
                ContactSupportView()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.bubble")
                    Text("Contact support")
                }
                .font(.system(size: 17, weight: .semibold))
                .frame(maxWidth: .infinity)
                .frame(height: 54)
            }
            .buttonStyle(.glassProminent)
            .tint(RoomDropTheme.cta)
        }
    }

    @ViewBuilder
    private var mainContent: some View {
        if activeStrikes > 0 {
            strikeWarningBanner
        }

        Text("Why are you canceling?")
            .font(.title2.weight(.semibold))
            .foregroundStyle(RoomDropTheme.primaryLabel)

        Text("Be honest — it helps us improve and support other runners in the same situation.")
            .font(.subheadline)
            .foregroundStyle(RoomDropTheme.secondaryLabel75)
            .fixedSize(horizontal: false, vertical: true)

        VStack(spacing: 12) {
            ForEach(RunnerCancelReason.allCases) { reason in
                reasonCard(reason)
            }
        }

        if let reason = selectedReason {
            followUpSection(reason: reason)
        }

        if let reason = selectedReason {
            if reason.isStrikeable {
                strikeSubmitWarning
            }
            submitButton(reason: reason)
        }
    }

    private var strikeWarningBanner: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text(activeStrikes == Self.strikeLimit - 1
                    ? "One more strike and deliveries will be paused"
                    : "\(activeStrikes) active \(activeStrikes == 1 ? "strike" : "strikes") on your account")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(RoomDropTheme.primaryLabel)
                Text("Strikes expire 30 days after the incident.")
                    .font(.caption)
                    .foregroundStyle(RoomDropTheme.secondaryLabel75)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.orange.opacity(0.3), lineWidth: 1)
        )
    }

    private func reasonCard(_ reason: RunnerCancelReason) -> some View {
        let selected = selectedReason == reason
        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            withAnimation(.easeInOut(duration: 0.15)) {
                selectedReason = reason
                message = ""
            }
        } label: {
            HStack(alignment: .top, spacing: 14) {
                ZStack {
                    Circle()
                        .strokeBorder(selected ? RoomDropTheme.cta : RoomDropTheme.primaryLabel.opacity(0.25), lineWidth: 2)
                        .frame(width: 22, height: 22)
                    if selected {
                        Circle()
                            .fill(RoomDropTheme.cta)
                            .frame(width: 12, height: 12)
                    }
                }
                .padding(.top, 2)

                VStack(alignment: .leading, spacing: 4) {
                    Text(reason.displayTitle)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(RoomDropTheme.primaryLabel)
                    Text(reason.displaySubtitle)
                        .font(.caption)
                        .foregroundStyle(RoomDropTheme.secondaryLabel75)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(14)
            .background(RoomDropTheme.background)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        selected ? RoomDropTheme.cta : RoomDropTheme.primaryLabel.opacity(0.18),
                        lineWidth: selected ? 2 : 1
                    )
            )
        }
        .buttonStyle(.plain)
    }

    private func followUpSection(reason: RunnerCancelReason) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(reason.followUpPrompt)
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
                        minHeight: 100
                    )
                }
                .frame(height: editorHeight)
            }
            .frame(height: editorHeight)
        }
    }

    private var strikeSubmitWarning: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.octagon.fill")
                .foregroundStyle(RoomDropTheme.cta)
            Text("Canceling for this reason will add a strike to your account. Three strikes in 30 days will pause your ability to run drops.")
                .font(.caption)
                .foregroundStyle(RoomDropTheme.secondaryLabel75)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .background(RoomDropTheme.cta.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func submitButton(reason: RunnerCancelReason) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            Task { await submit(reason: reason) }
        } label: {
            HStack(spacing: 10) {
                if submitting { RoomDropSplashSpinner(palette: .onCTA, diameter: 22) }
                Text(submitting ? "Canceling…" : "Cancel drop")
                    .font(.system(size: 17, weight: .semibold))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 54)
        }
        .buttonStyle(.glassProminent)
        .tint(RoomDropTheme.cta)
        .disabled(!canSubmit || submitting)
    }

    private func loadStrikes() async {
        loadingStrikes = true
        do {
            activeStrikes = try await RoomDropFunctionsService.loadActiveStrikeCount(courierDocId: courierDocId)
        } catch {
            activeStrikes = 0
        }
        loadingStrikes = false
    }

    private func submit(reason: RunnerCancelReason) async {
        guard canSubmit, !submitting else { return }
        submitting = true
        submitError = nil

        do {
            let strikes = try await RoomDropFunctionsService.cancelRunnerOrder(
                orderId: orderId,
                reason: reason.rawValue,
                message: trimmedMessage.isEmpty ? "(no message)" : trimmedMessage
            )
            await MainActor.run {
                activeStrikes = strikes
                submitting = false
                onCanceled()
                dismiss()
            }
        } catch {
            await MainActor.run {
                submitting = false
                submitError = error.localizedDescription
            }
        }
    }
}

