import SwiftUI
import UIKit
import FirebaseAuth
import FirebaseFirestore

private let vipThreshold = 50
private let freeOrderThreshold = 100

enum RewardsTierDetailKind: String, Identifiable, Hashable {
    case vip50
    case freeOrder100
    case comingSoon

    var id: String { rawValue }

    var heroImageName: String {
        switch self {
        case .vip50: return "50-points"
        case .freeOrder100: return "100-points"
        case .comingSoon: return "coming-soon"
        }
    }
}

private enum RewardsTierTransition {
    static let vipCarousel = "rewards-tier-vip-carousel"
    static let freeOrderCarousel = "rewards-tier-free-carousel"
    static let comingSoonCarousel = "rewards-tier-coming-soon-carousel"
    static let vipBanner = "rewards-tier-vip-banner"
}

private struct RewardSheetPayload: Identifiable, Equatable {
    let kind: RewardsTierDetailKind
    let sourceId: String
    var id: String { "\(kind.rawValue)-\(sourceId)" }
}

struct RewardsTierDetailSheet: View {
    let kind: RewardsTierDetailKind
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = LoyaltyStore.shared

    private let heroHeight: CGFloat = 220

    @State private var redeemBusy = false
    @State private var blockedMessage: String?
    @State private var redeemError: String?

    private var showsRedeemBar: Bool {
        kind == .vip50 || kind == .freeOrder100
    }

    private var vipCanRedeem: Bool {
        !store.vipStatus && store.lifetimePoints >= vipThreshold
    }

    private var freeOrderCanRedeem: Bool {
        store.freeOrdersAvailable == 0 && store.points >= freeOrderThreshold
    }

    private var redeemEnabled: Bool {
        switch kind {
        case .vip50: return vipCanRedeem
        case .freeOrder100: return freeOrderCanRedeem
        case .comingSoon: return false
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Image(kind.heroImageName)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity)
                    .frame(height: heroHeight)
                    .clipped()
                    .accessibilityLabel(heroAccessibilityLabel)

                articleContent
                    .padding(.horizontal, RoomDropTheme.screenEdgePadding)
                    .padding(.top, 24)
                    .padding(.bottom, showsRedeemBar ? 0 : 28)
                    .frame(maxWidth: RoomDropTheme.maxFormWidth, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .center)

                if showsRedeemBar {
                    redeemBottomBar
                }
            }
        }
        .scrollIndicators(.visible)
        .background(RoomDropTheme.background)
        .ignoresSafeArea(edges: .top)
        .navigationTitle(sheetTitle)
        .navigationBarTitleDisplayMode(.inline)
        .liquidGlassNavigationBarChrome()
        .toolbarBackground(.hidden, for: .navigationBar)
        .tint(RoomDropTheme.cta)
        .alert("Rewards", isPresented: Binding(
            get: { blockedMessage != nil },
            set: { if !$0 { blockedMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(blockedMessage ?? "")
        }
        .alert("Couldn’t redeem", isPresented: Binding(
            get: { redeemError != nil },
            set: { if !$0 { redeemError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(redeemError ?? "")
        }
    }

    private var redeemBottomBar: some View {
        VStack(spacing: 0) {
            Button {
                redeemTapped()
            } label: {
                ZStack {
                    Text("Redeem")
                        .font(.system(size: 17, weight: .semibold))
                        .opacity(redeemBusy ? 0 : 1)
                    if redeemBusy {
                        ProgressView()
                            .controlSize(.regular)
                            .tint(.white)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: RoomDropTheme.ctaCapsuleHeightCompact)
            }
            .buttonStyle(.glassProminent)
            .tint(redeemEnabled ? RoomDropTheme.cta : Color(white: 0.72))
            .opacity(redeemBusy ? 0.85 : (redeemEnabled ? 1 : 0.55))
            .disabled(redeemBusy)
            .padding(.horizontal, RoomDropTheme.screenEdgePadding)
            .padding(.top, 12)
            .padding(.bottom, 36)
            .frame(maxWidth: RoomDropTheme.maxFormWidth)
            .frame(maxWidth: .infinity)
        }
        .padding(.top, 8)
        .background(RoomDropTheme.background)
    }

    private func redeemTapped() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        switch kind {
        case .vip50:
            if store.vipStatus {
                if let exp = store.vipExpiresAt {
                    blockedMessage = "You’ve already got VIP until \(Self.sheetMediumDate(exp))."
                } else {
                    blockedMessage = "You’ve already got RoomDrop VIP."
                }
                return
            }
            if store.lifetimePoints < vipThreshold {
                blockedMessage = "You don’t have enough points yet. Earn \(vipThreshold) lifetime points to unlock VIP."
                return
            }
            Task { await performVipRedeem() }
        case .freeOrder100:
            if store.freeOrdersAvailable > 0 {
                blockedMessage = "You already have a free order ready. Choose RoomDrop Rewards when you check out."
                return
            }
            if store.points < freeOrderThreshold {
                blockedMessage = "You don’t have enough points yet. You need \(freeOrderThreshold) points to redeem a free delivery."
                return
            }
            Task { await performFreeOrderRedeem() }
        case .comingSoon:
            break
        }
    }

    @MainActor
    private func performVipRedeem() async {
        redeemBusy = true
        defer { redeemBusy = false }
        await store.refresh()
        if store.vipStatus {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            dismiss()
        } else {
            blockedMessage = "VIP turns on automatically when you complete a delivery after reaching \(vipThreshold) lifetime points. Keep ordering!"
        }
    }

    @MainActor
    private func performFreeOrderRedeem() async {
        redeemBusy = true
        defer { redeemBusy = false }
        redeemError = nil
        do {
            _ = try await RoomDropFunctionsService.exchangeLoyaltyPointsForFreeOrder()
            await store.refresh()
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            dismiss()
        } catch {
            redeemError = (error as NSError).localizedDescription
        }
    }

    private static func sheetMediumDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .none
        return f.string(from: date)
    }

    private var sheetTitle: String {
        switch kind {
        case .vip50: return "RoomDrop VIP"
        case .freeOrder100: return "Free delivery reward"
        case .comingSoon: return "More rewards"
        }
    }

    private var heroAccessibilityLabel: String {
        switch kind {
        case .vip50: return "RoomDrop VIP reward"
        case .freeOrder100: return "Free delivery reward"
        case .comingSoon: return "More rewards coming soon"
        }
    }

    @ViewBuilder
    private var articleContent: some View {
        switch kind {
        case .vip50:
            vipArticle
        case .freeOrder100:
            freeOrderArticle
        case .comingSoon:
            comingSoonArticle
        }
    }

    private var vipArticle: some View {
        VStack(alignment: .leading, spacing: 20) {
            articleBlock(
                title: "What VIP is",
                body: "When you reach 50 points, you unlock RoomDrop VIP for a limited time. It’s our way of saying thanks for ordering regularly. VIP is tied to your account—not one delivery—so it applies to the drops you place while it’s active."
            )
            articleBlock(
                title: "What you get",
                body: "VIP customers get priority placement when runners are picking up jobs. Your order is more likely to be seen and claimed quickly when demand is high. It doesn’t change our pricing or guarantee a runner in every situation, but it helps you skip the back of the line when things get busy."
            )
            articleBlock(
                title: "How long it lasts",
                body: "VIP runs for a set period from when you earn it. You’ll see your status on your rewards screen, including when it expires. Keep ordering to earn points toward your next perks."
            )
            articleBlock(
                title: "Need help?",
                body: "VIP isn’t a subscription—there’s nothing extra to buy. If something looks off with your status, contact support in the app and we’ll help."
            )
        }
    }

    private var freeOrderArticle: some View {
        VStack(alignment: .leading, spacing: 20) {
            articleBlock(
                title: "What this reward is",
                body: "At 100 points, you can redeem a free delivery on a future drop. You’re not paying the delivery fee for that order. Your runner still gets paid their normal payout from RoomDrop, so the service stays fair for everyone."
            )
            articleBlock(
                title: "How redemption works",
                body: "When you have a free order available, choose RoomDrop Rewards at checkout instead of Apple Pay. We apply the comp to that drop only. If you pay with Apple Pay instead, you’ll keep your free order for next time."
            )
            articleBlock(
                title: "Earning points",
                body: "You earn points on eligible completed deliveries. Canceled or refunded orders may not count—check your rewards balance after each successful drop."
            )
            articleBlock(
                title: "Questions?",
                body: "Free-order redemptions are for real campus orders. If you’re unsure about anything, reach out to support—we’re happy to clarify."
            )
        }
    }

    private var comingSoonArticle: some View {
        VStack(alignment: .leading, spacing: 20) {
            articleBlock(
                title: "We’re building more",
                body: "RoomDrop Rewards will grow: new tiers, perks, and surprises as the community gets bigger. You’re already earning points—when we launch the next reward, you’ll see it here first."
            )
            articleBlock(
                title: "Stay in the loop",
                body: "Keep ordering, check this screen after app updates, and watch your point total climb. Turn on notifications for RoomDrop so you never miss a perk."
            )
        }
    }

    private func articleBlock(title: String, body: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.headline)
                .foregroundStyle(RoomDropTheme.primaryLabel)
            Text(body)
                .font(.body)
                .foregroundStyle(RoomDropTheme.primaryLabel)
                .lineSpacing(5)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct AccountRewardsDetailView: View {
    @ObservedObject private var store = LoyaltyStore.shared
    @EnvironmentObject private var authState: AuthState

    @State private var profileFirstName: String = ""
    @State private var rewardSheetPayload: RewardSheetPayload?
    @Namespace private var rewardTransitionNamespace

    private var firstNameForGreeting: String {
        let t = profileFirstName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty { return t }
        if let dn = authState.user?.displayName {
            let parts = dn.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
            if let first = parts.first { return String(first) }
        }
        return "there"
    }

    private var progressFraction: Double {
        guard freeOrderThreshold > 0 else { return 0 }
        return min(1.0, max(0.0, Double(store.points) / Double(freeOrderThreshold)))
    }

    private var pointsToNextReward: Int? {
        let p = store.points
        if p < vipThreshold { return vipThreshold - p }
        if p < freeOrderThreshold { return freeOrderThreshold - p }
        return nil
    }

    private var pointsToNextSubtitle: String {
        guard let need = pointsToNextReward else {
            return "You've unlocked every reward — keep ordering to earn more points."
        }
        if need == 1 { return "1 point to unlock your next reward" }
        return "\(need) points to unlock your next reward"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Image("RoomDropRedIcon")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 56, height: 56)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityLabel("RoomDrop")

                VStack(alignment: .leading, spacing: 6) {
                    Text("Hi \(firstNameForGreeting), you've got")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(RoomDropTheme.cta)
                        .fixedSize(horizontal: false, vertical: true)

                    Text("\(store.points) points")
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                        .foregroundStyle(RoomDropTheme.primaryLabel)
                        .minimumScaleFactor(0.7)
                        .lineLimit(1)

                    Text(pointsToNextSubtitle)
                        .font(.subheadline)
                        .foregroundStyle(RoomDropTheme.secondaryLabel75)
                        .fixedSize(horizontal: false, vertical: true)
                }

                progressSection

                carouselSection

                if store.vipStatus {
                    vipContainedCard
                }
            }
            .padding(.horizontal, RoomDropTheme.screenEdgePadding)
            .padding(.top, 10)
            .padding(.bottom, RoomDropTheme.tabBarScrollBottomExtra + 80)
        }
        .scrollContentBackground(.hidden)
        .background(RoomDropTheme.background)
        .navigationTitle("Rewards")
        .navigationBarTitleDisplayMode(.inline)
        .liquidGlassNavigationBarChrome()
        .sheet(item: $rewardSheetPayload) { payload in
            NavigationStack {
                RewardsTierDetailSheet(kind: payload.kind)
            }
            .navigationTransition(.zoom(sourceID: payload.sourceId, in: rewardTransitionNamespace))
        }
        .task {
            await store.refresh()
            await loadFirstName()
        }
    }

    private var vipContainedCard: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            rewardSheetPayload = RewardSheetPayload(kind: .vip50, sourceId: RewardsTierTransition.vipBanner)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                Text("RoomDrop VIP")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(vipBannerSubtitle)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.92))
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoomDropTheme.cta)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .matchedTransitionSource(id: RewardsTierTransition.vipBanner, in: rewardTransitionNamespace)
        .accessibilityLabel("RoomDrop VIP, \(vipBannerSubtitle)")
    }

    private var vipBannerSubtitle: String {
        if let exp = store.vipExpiresAt {
            return "You're in — priority treatment until \(Self.mediumDate(exp))."
        }
        return "You're in — priority treatment on your drops."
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

    private var carouselSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Rewards to earn")
                .font(.title3.weight(.semibold))
                .foregroundStyle(RoomDropTheme.primaryLabel)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    RewardsEarnHandoffTile(
                        imageName: "50-points",
                        title: "RoomDrop VIP",
                        subtitle: "\(vipThreshold) points · Priority when busy",
                        tag: store.points >= vipThreshold ? "Unlocked" : nil,
                        transitionNamespace: rewardTransitionNamespace,
                        transitionSourceId: RewardsTierTransition.vipCarousel
                    ) {
                        rewardSheetPayload = RewardSheetPayload(kind: .vip50, sourceId: RewardsTierTransition.vipCarousel)
                    }

                    RewardsEarnHandoffTile(
                        imageName: "100-points",
                        title: "Free delivery",
                        subtitle: "\(freeOrderThreshold) points · One comped drop",
                        tag: store.freeOrdersAvailable > 0
                            ? "\(store.freeOrdersAvailable) ready"
                            : (store.points >= freeOrderThreshold ? "Ready" : nil),
                        transitionNamespace: rewardTransitionNamespace,
                        transitionSourceId: RewardsTierTransition.freeOrderCarousel
                    ) {
                        rewardSheetPayload = RewardSheetPayload(kind: .freeOrder100, sourceId: RewardsTierTransition.freeOrderCarousel)
                    }

                    RewardsEarnHandoffTile(
                        imageName: "coming-soon",
                        title: "Soon",
                        subtitle: "Perks ahead",
                        tag: "Stay tuned",
                        transitionNamespace: rewardTransitionNamespace,
                        transitionSourceId: RewardsTierTransition.comingSoonCarousel
                    ) {
                        rewardSheetPayload = RewardSheetPayload(kind: .comingSoon, sourceId: RewardsTierTransition.comingSoonCarousel)
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func loadFirstName() async {
        guard let ref = RoomDropService.userDocumentRef() else { return }
        guard let snap = try? await ref.getDocument() else { return }
        let fn = (snap.data()?["firstName"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !fn.isEmpty {
            await MainActor.run { profileFirstName = fn }
        }
    }

    private static func mediumDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .none
        return f.string(from: date)
    }
}

private struct RewardsEarnHandoffTile: View {
    let imageName: String
    let title: String
    let subtitle: String
    var tag: String?
    var transitionNamespace: Namespace.ID?
    var transitionSourceId: String?
    var onTap: () -> Void

    private let corner: CGFloat = 14
    private let width: CGFloat = 148
    private let height: CGFloat = 212

    var body: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onTap()
        } label: {
            ZStack(alignment: .bottomLeading) {
                Image(imageName)
                    .resizable()
                    .scaledToFill()
                    .frame(width: width, height: height)
                    .clipped()
                    .allowsHitTesting(false)

                LinearGradient(
                    colors: [
                        Color.white.opacity(0),
                        Color.white,
                    ],
                    startPoint: UnitPoint(x: 0.5, y: 0.32),
                    endPoint: .bottom
                )
                .allowsHitTesting(false)

                if let tag, !tag.isEmpty {
                    Text(tag)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(RoomDropTheme.cta, in: Capsule())
                        .shadow(color: .black.opacity(0.2), radius: 2, x: 0, y: 1)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .padding(8)
                        .allowsHitTesting(false)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.black)
                        .lineLimit(2)
                        .minimumScaleFactor(0.85)
                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.black.opacity(0.82))
                            .lineLimit(2)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .allowsHitTesting(false)
            }
            .frame(width: width, height: height)
            .contentShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .strokeBorder(Color.black.opacity(0.12), lineWidth: 1)
                    .allowsHitTesting(false)
            )
            .shadow(color: Color.black.opacity(0.08), radius: 6, x: 0, y: 3)
        }
        .buttonStyle(.plain)
        .modifier(RewardsEarnTileTransitionSource(namespace: transitionNamespace, sourceId: transitionSourceId))
        .accessibilityLabel(tag.map { "\(title). \(subtitle). \($0)" } ?? "\(title). \(subtitle)")
    }
}

private struct RewardsEarnTileTransitionSource: ViewModifier {
    var namespace: Namespace.ID?
    var sourceId: String?

    func body(content: Content) -> some View {
        if let namespace, let sourceId {
            content.matchedTransitionSource(id: sourceId, in: namespace)
        } else {
            content
        }
    }
}

#Preview {
    NavigationStack {
        AccountRewardsDetailView()
            .environmentObject(AuthState())
    }
}
