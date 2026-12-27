import SwiftUI

enum LoyaltyPaymentChoice {
    case redeemPoints
    case applePay
}

enum LoyaltyPaymentRewardKind {
    case roomDropRewards
    case welcomeOffer
}

struct LoyaltyPaymentChoiceSheet: View {
    var rewardKind: LoyaltyPaymentRewardKind = .roomDropRewards
    var onChoice: (LoyaltyPaymentChoice) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var selected: LoyaltyPaymentChoice = .redeemPoints

    private var sheetBackground: Color {
        RoomDropTheme.groupedFill
    }

    private var rewardRowTitle: String {
        switch rewardKind {
        case .roomDropRewards:
            return "RoomDrop Rewards"
        case .welcomeOffer:
            return "Welcome Offer"
        }
    }

    private var rewardRowSubtitle: String {
        switch rewardKind {
        case .roomDropRewards:
            return "Redeem a free order for this drop — runner still gets paid."
        case .welcomeOffer:
            return "Use your one-time welcome drop — runner still gets paid."
        }
    }

    private var applePayRowSubtitle: String {
        switch rewardKind {
        case .roomDropRewards:
            return "Pay with Apple Pay and keep your free order for later."
        case .welcomeOffer:
            return "Pay with Apple Pay instead of using your welcome offer."
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Payment")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(RoomDropTheme.primaryLabel)
                    Rectangle()
                        .fill(RoomDropTheme.cta.opacity(0.15))
                        .frame(height: 4)
                        .cornerRadius(12)

                    VStack(spacing: 10) {
                        paymentOptionRow(
                            selected: selected == .redeemPoints,
                            action: {
                                if selected != .redeemPoints {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                }
                                selected = .redeemPoints
                            },
                            leading: { rewardMiniCard() },
                            title: rewardRowTitle,
                            subtitle: rewardRowSubtitle
                        )

                        paymentOptionRow(
                            selected: selected == .applePay,
                            action: {
                                if selected != .applePay {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                }
                                selected = .applePay
                            },
                            leading: { applePayMiniCard() },
                            title: "Apple Pay",
                            subtitle: applePayRowSubtitle
                        )
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 12)
            }
            .background(sheetBackground.ignoresSafeArea())
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 0) {
                    Rectangle()
                        .fill(Color.black.opacity(0.08))
                        .frame(height: 1)
                    Button {
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        onChoice(selected)
                    } label: {
                        Text("Continue")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                            .frame(maxWidth: .infinity)
                            .frame(height: RoomDropTheme.ctaCapsuleHeightCompact)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(RoomDropTheme.cta)
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
                    .padding(.bottom, 8)
                }
                .background(sheetBackground)
            }
            .navigationTitle("Choose payment")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(sheetBackground, for: .navigationBar)
            .toolbarColorScheme(.light, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .foregroundStyle(RoomDropTheme.primaryLabel)
                }
            }
        }
    }

    @ViewBuilder
    private func paymentOptionRow<Leading: View>(
        selected: Bool,
        action: @escaping () -> Void,
        @ViewBuilder leading: () -> Leading,
        title: String,
        subtitle: String?
    ) -> some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: 14) {
                leading()
                    .frame(width: 58, height: 38)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(RoomDropTheme.primaryLabel)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.footnote)
                            .foregroundStyle(RoomDropTheme.primaryLabel.opacity(0.55))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 8)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22, weight: .regular))
                    .foregroundStyle(selected ? RoomDropTheme.cta : Color.secondary.opacity(0.35))
            }
            .padding(.vertical, 12)
            .padding(.horizontal, 14)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.white)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(
                        selected ? RoomDropTheme.cta.opacity(0.55) : RoomDropTheme.primaryLabel.opacity(0.1),
                        lineWidth: selected ? 2 : 1
                    )
            )
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func rewardMiniCard() -> some View {
        ZStack {
            RoomDropTheme.cta
            Image("IconWhite")
                .resizable()
                .scaledToFit()
                .frame(width: 26, height: 26)
        }
    }

    @ViewBuilder
    private func applePayMiniCard() -> some View {
        ZStack {
            Color.black
            HStack(spacing: 4) {
                Image(systemName: "apple.logo")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                Text("Pay")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .stroke(Color.white.opacity(0.18), lineWidth: 1)
        )
    }
}

#Preview {
    Color.gray.opacity(0.2)
        .ignoresSafeArea()
        .sheet(isPresented: .constant(true)) {
            LoyaltyPaymentChoiceSheet(rewardKind: .roomDropRewards) { choice in
            }
            .presentationDetents([.fraction(0.52), .large])
            .presentationDragIndicator(.visible)
        }
}
