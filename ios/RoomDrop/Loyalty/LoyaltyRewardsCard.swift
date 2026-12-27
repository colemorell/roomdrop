import SwiftUI

private let vipThreshold = 50
private let freeOrderThreshold = 100

struct LoyaltyRewardsCard: View {
    @ObservedObject var store: LoyaltyStore
    var onOpenDetail: (() -> Void)? = nil

    private let mainCardHeight: CGFloat = 220
    private let mainCardCornerRadius: CGFloat = 16

    private var topSectionHeight: CGFloat { mainCardHeight * 0.62 }
    private var bottomSectionHeight: CGFloat { mainCardHeight * 0.38 }

    private var progressFraction: Double {
        guard freeOrderThreshold > 0 else { return 0 }
        return min(1.0, max(0.0, Double(store.points) / Double(freeOrderThreshold)))
    }

    var body: some View {
        VStack(spacing: 0) {
            topPointsSection
                .frame(height: topSectionHeight)

            bottomRewardsRow
                .frame(height: bottomSectionHeight)
        }
        .frame(height: mainCardHeight)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoomDropTheme.background)
        .clipShape(RoundedRectangle(cornerRadius: mainCardCornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: mainCardCornerRadius, style: .continuous)
                .strokeBorder(RoomDropTheme.primaryLabel.opacity(0.5), lineWidth: RoomDropTheme.cardStrokeLineWidth)
        )
    }

    @ViewBuilder
    private var topPointsSection: some View {
        let content = VStack(alignment: .leading, spacing: 0) {
            rewardsHeaderRow
            Spacer().frame(height: 14)
            progressSection
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoomDropTheme.background)

        if let onOpen = onOpenDetail {
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                onOpen()
            } label: {
                content
                    .padding(.top, 20)
                    .padding(.bottom, 18)
                    .padding(.horizontal, 20)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("RoomDrop Rewards, \(store.points) points")
            .accessibilityHint("Opens rewards, VIP, and free delivery")
        } else {
            content
                .padding(.top, 20)
                .padding(.bottom, 18)
                .padding(.horizontal, 20)
        }
    }

    private var rewardsHeaderRow: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(store.points)")
                    .font(.title.weight(.semibold))
                    .foregroundStyle(RoomDropTheme.primaryLabel)
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
                Text("points")
                    .font(.caption)
                    .foregroundStyle(RoomDropTheme.secondaryLabel75)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        }
    }

    private var progressSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geo in
                let barW = geo.size.width
                let barH: CGFloat = 8

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(RoomDropTheme.groupedFill)
                        .frame(height: barH)

                    Capsule()
                        .fill(RoomDropTheme.cta)
                        .frame(width: barW * progressFraction, height: barH)
                        .animation(.easeInOut(duration: 0.4), value: progressFraction)
                }
                .frame(height: barH)
            }
            .frame(height: 8)

            HStack {
                Text("0")
                    .font(.caption2)
                    .foregroundStyle(RoomDropTheme.secondaryLabel75)
                Spacer()
                Text("\(vipThreshold)")
                    .font(.caption2)
                    .foregroundStyle(RoomDropTheme.secondaryLabel75)
                Spacer()
                Text("\(freeOrderThreshold)")
                    .font(.caption2)
                    .foregroundStyle(RoomDropTheme.secondaryLabel75)
            }
        }
    }

    @ViewBuilder
    private var bottomRewardsRow: some View {
        if let onOpen = onOpenDetail {
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                onOpen()
            } label: {
                ZStack(alignment: .leading) {
                    Rectangle()
                        .fill(RoomDropTheme.groupedFill)
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("View more info")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(RoomDropTheme.cta)
                                .multilineTextAlignment(.leading)
                            Text("RoomDrop Rewards · Available rewards and redemptions")
                                .font(.caption)
                                .foregroundStyle(RoomDropTheme.secondaryLabel75)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(RoomDropTheme.secondaryLabel75)
                    }
                    .padding(.horizontal, RoomDropTheme.cardInnerPadding)
                    .padding(.vertical, 14)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("View RoomDrop Rewards details")
        } else {
            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(RoomDropTheme.groupedFill)
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("RoomDrop Rewards")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(RoomDropTheme.cta)
                        Text("Points and perks")
                            .font(.caption)
                            .foregroundStyle(RoomDropTheme.secondaryLabel75)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, RoomDropTheme.cardInnerPadding)
                .padding(.vertical, 14)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        }
    }
}

#Preview {
    VStack(spacing: 20) {
        LoyaltyRewardsCard(store: previewStore(points: 0, vip: false, free: 0), onOpenDetail: {})
        LoyaltyRewardsCard(store: previewStore(points: 40, vip: false, free: 0), onOpenDetail: {})
        LoyaltyRewardsCard(store: previewStore(points: 100, vip: false, free: 0), onOpenDetail: {})
    }
    .padding()
}

@MainActor
private func previewStore(points: Int, vip: Bool, free: Int) -> LoyaltyStore {
    let s = LoyaltyStore.shared
    s.points = points
    s.vipStatus = vip
    s.freeOrdersAvailable = free
    s.isLoaded = true
    return s
}
