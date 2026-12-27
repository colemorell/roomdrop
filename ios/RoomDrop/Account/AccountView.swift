import SwiftUI
import FirebaseAuth
import FirebaseFirestore

struct AccountView: View {
    @EnvironmentObject var authState: AuthState
    @EnvironmentObject var router: RoomDropRouter
    @EnvironmentObject private var profileCache: RoomDropProfileImageCache

    @State private var firstName = ""
    @State private var lastName = ""
    @State private var loadError: String?
    @State private var runnerApplication: RunnerApplicationRecord?
    @EnvironmentObject private var courierCapability: CourierCapability
    @StateObject private var loyaltyStore = LoyaltyStore.shared
    @Environment(\.roomDropSelectedTab) private var selectedTab
    @State private var goProfileDetail = false
    @State private var goRunnerFlow = false
    @State private var goStaffIssues = false
    @State private var goRewardsDetail = false
    @State private var aroundCampusArticle: AroundCampusItem?
    @State private var aroundCampusItems: [AroundCampusItem] = []
    @State private var showServiceIntroCover = false
    @State private var showGuestNeedsAccountAlert = false
    @State private var showAccountToolbarActions = true

    private let mainCardHeight: CGFloat = 220
    private let mainCardCornerRadius: CGFloat = 16

    private var resolvedFirstName: String {
        if !firstName.isEmpty { return firstName }
        if let dn = authState.user?.displayName {
            let parts = dn.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
            if parts.count >= 1 { return String(parts[0]) }
        }
        return ""
    }

    private var resolvedLastName: String {
        if !lastName.isEmpty { return lastName }
        if let dn = authState.user?.displayName {
            let parts = dn.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
            if parts.count >= 2 { return String(parts[1]) }
        }
        return ""
    }

    private var customerSinceYear: String {
        guard let created = authState.user?.metadata.creationDate else { return "—" }
        let y = Calendar.current.component(.year, from: created)
        return "\(y)"
    }

    private var runnerPromoTitle: String {
        guard let app = runnerApplication else {
            return "Sign up to be a runner"
        }
        switch app.status {
        case .approved:
            return "Runner account"
        case .draft:
            return "Continue your application"
        case .pendingReview, .rejected, .withdrawn:
            return "Runner application"
        }
    }

    private var runnerToolbarAccessibilityLabel: String {
        runnerPromoTitle
    }

    private var runnerToolbarButton: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            if blockGuestWithAccountAlert() { return }
            goRunnerFlow = true
        } label: {
            Image(systemName: "figure.run")
                .font(.body.weight(.semibold))
                .foregroundStyle(RoomDropTheme.cta)
        }
        .accessibilityLabel(runnerToolbarAccessibilityLabel)
    }

    @ToolbarContentBuilder
    private var accountTrailingToolbar: some ToolbarContent {
        if showAccountToolbarActions {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    showServiceIntroCover = true
                } label: {
                    Image(systemName: "book.pages")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(RoomDropTheme.cta)
                }
                .accessibilityLabel("How RoomDrop works")

                NavigationLink {
                    ContactSupportView()
                } label: {
                    Image(systemName: "person.crop.circle.badge.questionmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(RoomDropTheme.cta)
                }
                .accessibilityLabel("Contact support")

                if courierCapability.userRole == "admin" || courierCapability.isStaff || courierCapability.isDevUser {
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        goStaffIssues = true
                    } label: {
                        Image(systemName: "wrench.and.screwdriver")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(RoomDropTheme.cta)
                    }
                    .accessibilityLabel("Staff tools")
                }
            }

            if #available(iOS 26.0, *) {
                ToolbarSpacer(.fixed)
            }

            ToolbarItemGroup(placement: .topBarTrailing) {
                runnerToolbarButton
            }
        }
    }

    private var runnerPromoSubtitle: String {
        guard let app = runnerApplication else {
            return "Deliver on campus, on your schedule."
        }
        switch app.status {
        case .approved:
            return "View runner account"
        case .draft:
            return "Pick up where you left off."
        case .pendingReview:
            return "We’re reviewing your submission."
        case .rejected:
            return "Tap for details."
        case .withdrawn:
            return "You’re no longer running. Tap for details."
        }
    }

    private var profileHeader: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 10) {
                RoomDropProfilePhotoImage(
                    image: profileCache.image,
                    photoIdentity: profileCache.currentPhotoURL,
                    placeholderStyle: .secondary
                )
                .frame(width: 48, height: 48)
                .clipShape(Circle())
                .overlay(Circle().stroke(Color.black.opacity(0.08), lineWidth: 1))

                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    if resolvedFirstName.isEmpty, resolvedLastName.isEmpty {
                        Text("Your name")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.secondary)
                    } else {
                        if !resolvedFirstName.isEmpty {
                            Text(resolvedFirstName)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(RoomDropTheme.primaryLabel)
                        }
                        if !resolvedLastName.isEmpty {
                            Text(resolvedLastName)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(RoomDropTheme.primaryLabel)
                        }
                    }
                }

                Text("Customer since \(customerSinceYear)")
                    .font(.caption)
                    .foregroundStyle(RoomDropTheme.secondaryLabel75)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Image("BrandLogoRed")
                .resizable()
                .renderingMode(.template)
                .scaledToFit()
                .frame(width: 80, height: 80)
                .foregroundStyle(RoomDropTheme.cta)
                .accessibilityLabel("RoomDrop")
                .offset(y: -10)
        }
    }

    private var accountMainCard: some View {
        let topH = mainCardHeight * 0.62
        let bottomH = mainCardHeight * 0.38

        return VStack(spacing: 0) {
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                goProfileDetail = true
            } label: {
                profileHeader
                    .padding(.top, 20)
                    .padding(.bottom, 18)
                    .padding(.horizontal, 20)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(RoomDropTheme.background)
            }
            .buttonStyle(.plain)
            .frame(height: topH)

            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                if blockGuestWithAccountAlert() { return }
                goRunnerFlow = true
            } label: {
                ZStack(alignment: .leading) {
                    Rectangle()
                        .fill(RoomDropTheme.groupedFill)
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(runnerPromoTitle)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(RoomDropTheme.cta)
                                .multilineTextAlignment(.leading)
                            Text(runnerPromoSubtitle)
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
            .frame(height: bottomH)
        }
        .frame(height: mainCardHeight)
        .frame(maxWidth: .infinity)
        .background(RoomDropTheme.background)
        .clipShape(RoundedRectangle(cornerRadius: mainCardCornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: mainCardCornerRadius, style: .continuous)
                .strokeBorder(RoomDropTheme.primaryLabel.opacity(0.5), lineWidth: RoomDropTheme.cardStrokeLineWidth)
        )
    }

    @ViewBuilder
    private var accountAroundCampusBlock: some View {
        if !aroundCampusItems.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Around campus")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(RoomDropTheme.primaryLabel)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 16) {
                        ForEach(aroundCampusItems) { item in
                            AroundCampusCardCompact(item: item) {
                                aroundCampusArticle = item
                            }
                            .frame(width: 300)
                        }
                    }
                    .padding(.bottom, 2)
                    .padding(.trailing, RoomDropTheme.screenEdgePadding)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var runnerDestination: some View {
        if let app = runnerApplication {
            switch app.status {
            case .approved:
                RunnerAccountView()
            case .withdrawn:
                RunnerAccountView(isFormerRunner: true)
            case .draft:
                RunnerApplicationFlowView(onSubmitted: {
                    Task { await loadRunnerApp() }
                })
            case .pendingReview, .rejected:
                RunnerApplicationDetailView()
            }
        } else {
            RunnerApplicationFlowView(onSubmitted: {
                Task { await loadRunnerApp() }
            })
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if #available(iOS 18.0, *) {
                    ScrollView {
                        accountScrollContent
                    }
                    .onScrollGeometryChange(for: Bool.self, of: { geo in
                        geo.contentOffset.y <= 8
                    }) { _, atTop in
                        guard showAccountToolbarActions != atTop else { return }
                        withAnimation(.easeInOut(duration: 0.18)) {
                            showAccountToolbarActions = atTop
                        }
                    }
                } else {
                    ScrollView {
                        accountScrollContent
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(RoomDropTheme.background)
            .navigationTitle("Account")
            .roomDropInlineLargeNavigationTitle()
            .liquidGlassNavigationBarChrome()
            .navigationDestination(item: $aroundCampusArticle) { item in
                AroundCampusArticleView(item: item)
            }
            .navigationDestination(isPresented: $goProfileDetail) {
                AccountProfileDetailView()
            }
            .navigationDestination(isPresented: $goRewardsDetail) {
                AccountRewardsDetailView()
                    .environmentObject(authState)
            }
            .navigationDestination(isPresented: $goRunnerFlow) {
                runnerDestination
            }
            .navigationDestination(isPresented: $goStaffIssues) {
                StaffIssuesView()
            }
            .onChange(of: router.stripeConnectOnboardingReturnPending) { _, pending in
                guard pending else { return }
                guard !authState.isGuest else {
                    router.stripeConnectOnboardingReturnPending = false
                    return
                }
                goRunnerFlow = true
                router.stripeConnectOnboardingReturnPending = false
            }
            .onAppear {
                if router.stripeConnectOnboardingReturnPending, !authState.isGuest {
                    goRunnerFlow = true
                    router.stripeConnectOnboardingReturnPending = false
                }
            }
            .toolbar { accountTrailingToolbar }
            .fullScreenCover(isPresented: $showServiceIntroCover) {
                RoomDropServiceIntroCover {
                    showServiceIntroCover = false
                }
            }
            .task {
                await loadProfile()
                await loadRunnerApp()
                await profileCache.loadFromUserDocumentIfNeeded()
                await fetchAroundCampus()
            }
            .alert("Couldn’t load profile", isPresented: Binding(
                get: { loadError != nil },
                set: { if !$0 { loadError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(loadError ?? "")
            }
            .alert("Account required", isPresented: $showGuestNeedsAccountAlert) {
                Button("Cancel", role: .cancel) {}
                Button("Create account") {
                    router.openSignUpFromGuest()
                }
            } message: {
                Text("Create a free account with your phone number to edit your profile, use rewards, or become a runner.")
            }
        }
        .tint(RoomDropTheme.cta)
    }

    private func blockGuestWithAccountAlert() -> Bool {
        guard authState.isGuest else { return false }
        showGuestNeedsAccountAlert = true
        return true
    }

    private var accountScrollContent: some View {
        VStack(alignment: .leading, spacing: 20) {
            accountMainCard

            LoyaltyRewardsCard(
                store: loyaltyStore,
                onOpenDetail: {
                    if blockGuestWithAccountAlert() { return }
                    goRewardsDetail = true
                }
            )

            accountAroundCampusBlock
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, RoomDropTheme.tabBarScrollBottomExtra + 40)
    }

    private func loadProfile() async {
        loadError = nil
        guard let ref = RoomDropService.userDocumentRef() else { return }
        do {
            let snap = try await ref.getDocument()
            let data = snap.data() ?? [:]
            await MainActor.run {
                firstName = data["firstName"] as? String ?? ""
                lastName = data["lastName"] as? String ?? ""
                if firstName.isEmpty, lastName.isEmpty, let dn = authState.user?.displayName {
                    let parts = dn.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
                    if parts.count >= 1 { firstName = String(parts[0]) }
                    if parts.count >= 2 { lastName = String(parts[1]) }
                }
            }
        } catch {
            await MainActor.run { loadError = error.localizedDescription }
        }
    }

    private func loadRunnerApp() async {
        let app = try? await RunnerApplicationService.fetchApplication()
        await MainActor.run {
            runnerApplication = app
        }
    }

    private func fetchAroundCampus() async {
        let uid = await MainActor.run { authState.user?.uid ?? "" }
        guard !uid.isEmpty, authState.user?.isAnonymous != true else {
            await MainActor.run { aroundCampusItems = [] }
            return
        }
        let db = Firestore.firestore()
        do {
            let addressSnap = try await db.collection("users").document(uid)
                .collection("addresses")
                .getDocuments()
            var campusId = addressSnap.documents
                .compactMap { $0.data()["campusId"] as? String }
                .first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                ?? ""

            if campusId.isEmpty {
                let userSnap = try await db.collection("users").document(uid).getDocument()
                campusId = (userSnap.data()?["campusId"] as? String ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }

            guard !campusId.isEmpty else {
                await MainActor.run { aroundCampusItems = [] }
                return
            }
            let snap = try await db
                .collection("campuses").document(campusId)
                .collection("aroundCampus")
                .order(by: "sortIndex")
                .getDocuments()
            var items: [AroundCampusItem] = []
            for document in snap.documents {
                guard let item = AroundCampusItem(documentId: document.documentID, data: document.data()) else { continue }
                items.append(item)
            }
            await MainActor.run { aroundCampusItems = items }
        } catch {
            await MainActor.run { aroundCampusItems = [] }
        }
    }
}

#Preview {
    AccountView()
        .environmentObject(AuthState())
        .environmentObject(RoomDropRouter())
        .environmentObject(RoomDropProfileImageCache.shared)
        .environmentObject(CourierCapability())
}
