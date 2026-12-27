import SwiftUI

struct RunnerFirstRunAnnouncementCard: View {
    private let cardCorner: CGFloat = 20
    private let heroHeight: CGFloat = 148

    private var heroTopClip: UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            cornerRadii: RectangleCornerRadii(
                topLeading: cardCorner,
                bottomLeading: 0,
                bottomTrailing: 0,
                topTrailing: cardCorner
            ),
            style: .continuous
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            Image(RunnerFirstRunOnboardingContent.heroAssetName)
                .resizable()
                .scaledToFill()
                .frame(height: heroHeight)
                .frame(maxWidth: .infinity)
                .clipped()
                .clipShape(heroTopClip)

            VStack(alignment: .leading, spacing: 12) {
                Text("How to run a drop")
                    .font(.headline)
                    .foregroundStyle(RoomDropTheme.primaryLabel)

                Text("Learn how to accept runs, use the delivery page, intercept the order, and complete your first drop.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(RoomDropTheme.cardStrokeLineWidth)
        .background(RoomDropTheme.background)
        .overlay {
            RoundedRectangle(cornerRadius: cardCorner, style: .continuous)
                .strokeBorder(RoomDropTheme.primaryLabel.opacity(0.5), lineWidth: RoomDropTheme.cardStrokeLineWidth)
        }
    }
}

struct RunnerFirstRunOnboardingFullScreenView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var stepIndex = 0

    private let pages = RunnerFirstRunOnboardingContent.pages
    private var totalSteps: Int { pages.count }

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                progressBar(width: geo.size.width)

                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        let page = pages[stepIndex]

                        Image(page.imageName)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: .infinity)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .padding(.top, 20)

                        VStack(alignment: .leading, spacing: 8) {
                            Text(page.title)
                                .font(.system(size: 30, weight: .semibold))
                                .foregroundStyle(RoomDropTheme.primaryLabel)
                                .frame(maxWidth: .infinity, alignment: .leading)

                            Text(page.header)
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(RoomDropTheme.primaryLabel)
                                .frame(maxWidth: .infinity, alignment: .leading)

                            Text(page.body)
                                .font(.system(size: 15))
                                .foregroundStyle(RoomDropTheme.secondaryLabel75)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.top, 4)
                        }
                        .padding(.top, 18)

                        Spacer().frame(height: 24)

                        primaryButton
                            .padding(.bottom, 24)
                    }
                    .padding(.horizontal, RoomDropTheme.screenEdgePadding)
                }
            }
            .background(RoomDropTheme.background.ignoresSafeArea())
        }
        .navigationTitle("Runner guide")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .liquidGlassNavigationBarChrome()
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarBackground(RoomDropTheme.background, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    if stepIndex == 0 {
                        dismiss()
                    } else {
                        stepIndex -= 1
                    }
                } label: {
                    if stepIndex == 0 {
                        Image(systemName: "xmark")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(RoomDropTheme.primaryLabel)
                    } else {
                        Image(systemName: "chevron.left")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(RoomDropTheme.primaryLabel)
                    }
                }
                .accessibilityLabel(stepIndex == 0 ? "Close" : "Back")
            }
        }
        .onAppear {
            NotificationCenter.default.post(name: .roomDropHideTabBar, object: nil)
        }
        .onDisappear {
            NotificationCenter.default.post(name: .roomDropShowTabBar, object: nil)
        }
    }

    private func progressBar(width: CGFloat) -> some View {
        let progress = CGFloat(stepIndex + 1) / CGFloat(max(totalSteps, 1))
        return ZStack(alignment: .leading) {
            Rectangle()
                .fill(Color.black.opacity(0.08))
                .frame(height: 6)
            Rectangle()
                .fill(RoomDropTheme.cta)
                .frame(width: width * progress, height: 6)
        }
        .frame(maxWidth: .infinity)
    }

    private var primaryButton: some View {
        let isLast = stepIndex >= totalSteps - 1
        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            if isLast {
                dismiss()
            } else {
                stepIndex += 1
            }
        } label: {
            Text(isLast ? "Done" : "Continue")
                .font(.system(size: 17, weight: .semibold))
                .frame(maxWidth: .infinity)
                .frame(height: 54)
        }
        .buttonStyle(.glassProminent)
        .tint(RoomDropTheme.cta)
    }
}

private enum RunnerFirstRunOnboardingContent {
    static let heroAssetName = "campus-runner"

    struct Page {
        let imageName: String
        let title: String
        let header: String
        let body: String
    }

    static let pages: [Page] = [
        Page(
            imageName: "runner-ob-01",
            title: "Accept a Run",
            header: "View available runs",
            body: "Open the Runs page to see available drops near you. Tap Accept to view more details, then tap Accept again to confirm and start the drop."
        ),
        Page(
            imageName: "runner-ob-02",
            title: "Use the Delivery Page",
            header: "Track your active drop",
            body: "The Delivery page gives you everything you need for your active drop. Tap the tracking link to open the delivery service page so you can follow the driver, check order status, and see where to meet them."
        ),
        Page(
            imageName: "campus-runner",
            title: "Intercept the Order",
            header: "Meet the driver at pickup",
            body: "When the driver is getting close, head to the pickup spot and grab the order. In the RoomDrop app, tap Intercepted Drop once you have it so the customer knows their order is on the way."
        ),
        Page(
            imageName: "runner-ob-04",
            title: "Complete the Drop",
            header: "Deliver to the dorm room",
            body: "Go to the customer’s building and deliver the order to their room. Once it is dropped off, tap Add Delivery Photo to upload proof of delivery and complete the order."
        ),
        Page(
            imageName: "runner-ob-05",
            title: "Need Help?",
            header: "We’re here if you need us",
            body: "Thanks for being a runner on RoomDrop. If you have any questions, use the Contact page in the top right of the Account page to reach out."
        ),
    ]
}
