import FirebaseAuth
import SwiftUI

struct TipSheetView: View {
    let orderId: String
    let runnerFirstName: String
    var transitionNamespace: Namespace.ID? = nil
    var transitionSourceID: String = "tip-window-card"
    var onDismiss: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var selectedTip: Int? = nil
    @State private var submitting = false
    @State private var submitted = false
    @State private var errorMessage: String?

    private let tipOptions: [(label: String, cents: Int)] = [
        ("No tip", 0),
        ("$1", 100),
        ("$2", 200),
        ("$3", 300),
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                VStack(spacing: 6) {
                    Text("Tip \(runnerFirstName)")
                        .font(.title2.bold())
                        .foregroundStyle(RoomDropTheme.primaryLabel)
                    Text("100% of your tip goes directly to your runner.")
                        .font(.subheadline)
                        .foregroundStyle(RoomDropTheme.secondaryLabel75)
                        .multilineTextAlignment(.center)
                }
                .padding(.top, 28)
                .padding(.horizontal, 24)

                VStack(spacing: 10) {
                    ForEach(tipOptions, id: \.cents) { option in
                        TipOptionRow(
                            label: option.label,
                            isSelected: selectedTip == option.cents,
                            onTap: { selectedTip = option.cents }
                        )
                    }
                }
                .padding(.horizontal, RoomDropTheme.screenEdgePadding)
                .padding(.top, 28)

                Spacer()

                if let error = errorMessage {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(RoomDropTheme.cta)
                        .padding(.horizontal, 24)
                        .padding(.bottom, 8)
                }

                Button {
                    Task { await submitTip() }
                } label: {
                    Group {
                        if submitting {
                            RoomDropSplashSpinner(palette: .onCTA, diameter: 22)
                        } else if submitted {
                            Label("Tip sent!", systemImage: "checkmark")
                                .font(.system(size: 17, weight: .semibold))
                        } else {
                            Text(confirmLabel)
                                .font(.system(size: 17, weight: .semibold))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: RoomDropTheme.ctaCapsuleHeightCompact)
                }
                .buttonStyle(.glassProminent)
                .tint(RoomDropTheme.cta)
                .disabled(selectedTip == nil || submitting || submitted)
                .padding(.horizontal, RoomDropTheme.screenEdgePadding)
                .padding(.bottom, 32)
            }
            .background(RoomDropTheme.background)
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        .presentationBackground(RoomDropTheme.background)
        .applyTipZoomTransitionIfAvailable(
            namespace: transitionNamespace,
            sourceID: transitionSourceID
        )
    }

    private var confirmLabel: String {
        guard let cents = selectedTip else { return "Select an amount" }
        if cents == 0 { return "Confirm — no tip" }
        let dollars = String(format: "$%.2f", Double(cents) / 100)
        return "Tip \(dollars)"
    }

    @MainActor
    private func submitTip() async {
        guard let cents = selectedTip, !submitting else { return }
        submitting = true
        errorMessage = nil
        do {
            guard try await RoomDropFunctionsService.recordTip(orderId: orderId, tipAmountCents: cents) else {
                errorMessage = "Tipping has closed for this order."
                submitting = false
                return
            }
            submitted = true
            try? await Task.sleep(for: .milliseconds(800))
            dismiss()
            onDismiss?()
        } catch {
            errorMessage = error.localizedDescription
        }
        submitting = false
    }
}

private extension View {
    @ViewBuilder
    func applyTipZoomTransitionIfAvailable(namespace: Namespace.ID?, sourceID: String) -> some View {
        if let ns = namespace {
            self.navigationTransition(.zoom(sourceID: sourceID, in: ns))
        } else {
            self
        }
    }
}

private struct TipOptionRow: View {
    let label: String
    let isSelected: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack {
                Text(label)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(RoomDropTheme.primaryLabel)
                Spacer()
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? RoomDropTheme.cta : RoomDropTheme.secondaryLabel75)
                    .font(.title3)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(RoomDropTheme.background)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        isSelected
                            ? RoomDropTheme.cta.opacity(0.4)
                            : RoomDropTheme.primaryLabel.opacity(0.5),
                        lineWidth: RoomDropTheme.cardStrokeLineWidth
                    )
            )
        }
        .buttonStyle(.plain)
    }
}

private let tipWindowCardTransitionID = "tip-window-card"

struct TipWindowCard: View {
    let orderId: String
    let runnerFirstName: String
    var onTap: (() -> Void)? = nil

    @State private var showTipSheet = false
    @Namespace private var namespace

    var body: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            if let onTap {
                onTap()
            } else {
                showTipSheet = true
            }
        } label: {
            Text("Tip your runner")
                .font(.system(size: 16, weight: .semibold))
                .frame(maxWidth: .infinity)
                .frame(minHeight: RoomDropTheme.ctaCapsuleHeightCompact)
        }
        .buttonStyle(.glass)
        .matchedTransitionSource(id: tipWindowCardTransitionID, in: namespace)
        .sheet(isPresented: $showTipSheet) {
            TipSheetView(
                orderId: orderId,
                runnerFirstName: runnerFirstName,
                transitionNamespace: namespace,
                transitionSourceID: tipWindowCardTransitionID
            )
        }
    }
}

