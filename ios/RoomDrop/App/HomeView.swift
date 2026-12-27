import SwiftUI
import FirebaseAuth
import FirebaseFirestore
import StoreKit

struct HomeView: View {
    var dropRequestsPaused: Bool = false
    var welcomeOfferEnabled: Bool = false

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.requestReview) private var requestReview
    @EnvironmentObject var authState: AuthState
    @EnvironmentObject private var router: RoomDropRouter
    @EnvironmentObject private var activeDropMonitor: HomeActiveDropMonitor
    @EnvironmentObject private var profileCache: RoomDropProfileImageCache
    @EnvironmentObject private var customerRatingRouter: RoomDropCustomerRatingRouter
    @EnvironmentObject private var courierCapability: CourierCapability
    @EnvironmentObject private var courierOrdersStore: CourierOrdersStore
    @EnvironmentObject private var dropPlacementCooldownStore: DropPlacementCooldownStore

    @State private var showAddressSheet = false
    @State private var phoneNumberSheetSession: CreateOrderSessionResult?
    @State private var showHandoffConfirmation = false
    @State private var isCreatingDropSession = false
    @State private var dropSessionRequestToken = UUID()
    @State private var addresses: [RoomDropSavedAddress] = []
    @State private var dropSession: CreateOrderSessionResult?
    @State private var pendingHandoffAfterPhoneCoverDismiss: CreateOrderSessionResult?
    @State private var resumingHandoff = false
    @State private var showDelayedHandoffSpinner = false
    @State private var handoffResumeSpinnerDelayTask: Task<Void, Never>?
    @State private var dropError: String?
    @State private var showDropRequestsPausedAlert = false
    @State private var showRunnerActiveRunBlocksRequestAlert = false
    @State private var showNoRunnersSheet = false
    @Namespace private var namespace
    @State private var whatsNewArticle: WhatsNewOption?
    @State private var aroundCampusArticle: AroundCampusItem?
    @State private var whatsNewItems: [WhatsNewOption] = []
    @State private var aroundCampusItems: [AroundCampusItem] = []
    @State private var showHomeToolbarActions = true
    @State private var runnersAvailable: Bool = true
    @State private var showHomeProfileDetail = false
    @State private var pendingRunnerBanner: PendingRunnerBanner?
    @State private var homeBannerRatingPayload: CustomerRatingSheetPayload?
    @State private var showFirstDropEducationSheet = false
    @State private var startDropPaymentAfterEducationDismiss = false
    @State private var skipLoyaltyGateAfterEducationDismiss = false
    @State private var showLoyaltyPaymentChoiceSheet = false
    @State private var showWelcomeFreeDropSheet = false
    @State private var welcomeFreeDropClaimed = false
    @State private var userHasDeliveredOrder = false
    @State private var userHasActiveOrder = false
    @State private var welcomeEligibilityResolved = false
    @State private var showServiceIntroBeforePayment = false
    @State private var pendingContinueDropPaymentAfterServiceIntro = false
    @State private var showGuestSignUpRequiredAlert = false
    @State private var showWhatIsRoomDropIntro = false
    @StateObject private var loyaltyStore = LoyaltyStore.shared

    private struct PendingRunnerBanner: Equatable {
        let orderId: String
        let firstName: String
        let selfieUrl: String?
    }

    private enum HomeToolbarTransition {
        static let addressSheet = "address-sheet"
        static let rateRunnerBanner = "home-rate-runner-banner"
    }

    private var welcomeDropEligible: Bool {
        guard welcomeEligibilityResolved else { return false }
        guard welcomeOfferEnabled else { return false }
        guard let u = authState.user?.uid, !u.isEmpty, !authState.isGuest else { return false }
        if welcomeFreeDropClaimed { return false }
        if userHasDeliveredOrder { return false }
        if userHasActiveOrder { return false }
        return true
    }

    private var addressSubtitle: String? {
        guard let a = addresses.first else { return nil }
        return "\(a.buildingDisplayName) · \(a.room)"
    }

    @ViewBuilder
    private var homeTabScrollChromeAndOverlay: some View {
            Group {
                if #available(iOS 18.0, *) {
                    ScrollView {
                        homeScrollContent
                    }
                    .onScrollGeometryChange(for: Bool.self, of: { geo in
                        geo.contentOffset.y <= 8
                    }) { _, atTop in
                        guard showHomeToolbarActions != atTop else { return }
                        withAnimation(.easeInOut(duration: 0.18)) {
                            showHomeToolbarActions = atTop
                        }
                    }
                } else {
                    ScrollView {
                        homeScrollContent
                    }
                }
            }
            .animation(nil, value: welcomeDropEligible)
            .roomDropTabRootScrollStyle()
            .navigationTitle("")
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Image("BrandLogoBlack")
                        .resizable()
                        .scaledToFit()
                        .frame(height: 28)
                        .accessibilityLabel("RoomDrop")
                }
                if showHomeToolbarActions {
                    if #available(iOS 26.0, *) {
                        ToolbarItem(placement: .topBarTrailing) {
                            homeToolbarAddressButton
                        }
                        ToolbarItem(placement: .topBarTrailing) {
                            homeToolbarProfileButton
                        }
                        .sharedBackgroundVisibility(.hidden)
                    } else {
                        ToolbarItem(placement: .topBarTrailing) {
                            homeToolbarAddressButton
                        }
                        ToolbarItem(placement: .topBarTrailing) {
                            homeToolbarProfileButton
                        }
                    }
                }
            }
            .roomDropInlineLargeNavigationTitle()
            .liquidGlassNavigationBarChrome()
            .navigationDestination(item: $whatsNewArticle) { item in
                WhatsNewArticleView(item: item)
            }
            .navigationDestination(item: $aroundCampusArticle) { item in
                AroundCampusArticleView(item: item)
            }
            .overlay {
                ZStack {
                    if resumingHandoff {
                        Rectangle()
                            .fill(.clear)
                            .contentShape(Rectangle())
                            .ignoresSafeArea()
                            .allowsHitTesting(true)
                    }
                    if showDelayedHandoffSpinner && resumingHandoff {
                        RoomDropSplashSpinner()
                            .transition(.opacity)
                    }
                }
                .animation(.easeIn(duration: 0.28), value: showDelayedHandoffSpinner)
            }
    }

    private var homeScrollContent: some View {
        VStack(alignment: .leading, spacing: 28) {
            VStack(alignment: .leading, spacing: 12) {
                HomeDropOffSection(
                    activeDrop: activeDropMonitor.activeDrop,
                    buildingKey: addresses.first?.buildingKey,
                    selectedAddress: addresses.first,
                    onOpenDeliveryAddress: {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        showAddressSheet = true
                    },
                    onRequestDrop: {
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        requestDrop()
                    },
                    onResumeActiveDrop: {
                        resumeActiveDrop()
                    },
                    isPaymentProcessing: isCreatingDropSession,
                    runnersAvailable: runnersAvailable,
                    dropRequestsPaused: dropRequestsPaused,
                    courierHasActiveRun: courierOrdersStore.hasActiveRun,
                    primaryRequestDropTitle: welcomeDropEligible ? "Claim free drop" : "Request a drop",
                    handoffTransitionNamespace: namespace,
                    handoffTransitionSourceId: activeDropMonitor.activeDrop != nil ? RoomDropHandoffCardTransition.sourceId : nil
                )
                .disabled(resumingHandoff)

                if authState.isGuest {
                    GuestUpsellCard {
                        router.openSignUpFromGuest()
                    }
                    GuestWhatIsRoomDropCard {
                        showWhatIsRoomDropIntro = true
                    }
                }

                RunnerPayoutReminderHomeCard()
            }

            if welcomeDropEligible {
                WelcomeFreeDropCalloutCard()
            }

            if let banner = pendingRunnerBanner {
                HomeRateRunnerBannerCard(
                    firstName: banner.firstName,
                    selfieUrl: banner.selfieUrl,
                    transitionNamespace: namespace,
                    transitionSourceId: HomeToolbarTransition.rateRunnerBanner
                ) {
                    homeBannerRatingPayload = CustomerRatingSheetPayload(
                        id: banner.orderId,
                        firstName: banner.firstName,
                        selfieUrl: banner.selfieUrl,
                        initialStars: nil
                    )
                }
            }

            if !whatsNewItems.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("What’s new")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(RoomDropTheme.primaryLabel)

                    VStack(spacing: 16) {
                        ForEach(whatsNewItems) { item in
                            WhatsNewCard(item: item) {
                                whatsNewArticle = item
                            }
                        }
                    }
                }
            }

            if !aroundCampusItems.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Around campus")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(RoomDropTheme.primaryLabel)

                    VStack(spacing: 16) {
                        ForEach(aroundCampusItems) { item in
                            AroundCampusCard(item: item) {
                                aroundCampusArticle = item
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .padding(.bottom, RoomDropTheme.tabBarScrollBottomExtra + 32)
    }

    @ViewBuilder
    private var homeTabSheetsAndFullScreen: some View {
        homeTabScrollChromeAndOverlay
            .sheet(isPresented: $showAddressSheet) {
                DeliveryAddressSheetView()
                    .navigationTransition(.zoom(sourceID: HomeToolbarTransition.addressSheet, in: namespace))
            }
            .sheet(isPresented: $showHomeProfileDetail) {
                AccountProfileSheet(presentationStyle: .homeToolbar)
            }
            .fullScreenCover(item: $phoneNumberSheetSession, onDismiss: {
                isCreatingDropSession = false
                dropSessionRequestToken = UUID()
                if let src = pendingHandoffAfterPhoneCoverDismiss {
                    pendingHandoffAfterPhoneCoverDismiss = nil
                    beginHandoffFetchAndPresentAfterPhoneCoverDismissed(src: src)
                }
            }) { session in
                DropPhoneNumberSheet(
                    userId: authState.user?.uid ?? "",
                    orderId: session.orderId,
                    twilioNumberE164: session.twilioNumberE164,
                    buildingKey: addresses.first?.buildingKey,
                    deliverySummary: addressSubtitle,
                    onContinueToHandoff: {
                        continueToHandoffAfterPhoneLinkVerified()
                    },
                    onCanceled: {
                        pendingHandoffAfterPhoneCoverDismiss = nil
                        phoneNumberSheetSession = nil
                        dropSession = nil
                        showHandoffConfirmation = false
                    }
                )
            }
            .fullScreenCover(isPresented: $showHandoffConfirmation) {
                Group {
                    if let session = dropSession {
                        DropOrderConfirmationSheet(
                            buildingKey: addresses.first?.buildingKey,
                            campusId: addresses.first?.campusId,
                            deliverySummary: addressSubtitle,
                            twilioNumberE164: session.twilioNumberE164,
                            orderId: session.orderId,
                            onOrderCanceled: {
                                showHandoffConfirmation = false
                            },
                            onHandoffDismissed: { orderId, wasDelivered in
                                dropSession = nil
                                if wasDelivered {
                                    if let uid = Auth.auth().currentUser?.uid, !uid.isEmpty {
                                        RoomDropCustomerSuccessfulDropFlag.markCompleted(uid: uid)
                                    }
                                    Task { await customerRatingRouter.presentAfterHandoffIfNeeded(orderId: orderId) }
                                }
                            }
                        )
                        .id(session.id)
                        .navigationTransition(.zoom(sourceID: RoomDropHandoffCardTransition.sourceId, in: namespace))
                        .environmentObject(customerRatingRouter)
                        .environmentObject(courierCapability)
                        .environmentObject(profileCache)
                    } else {
                        RoomDropSplashSpinner()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(RoomDropTheme.background)
                    }
                }
            }
    }

    private func performHomeOnAppear() async {
        await profileCache.loadFromUserDocumentIfNeeded()
        applyHomeAddressCacheForCurrentUser()
        await loadAddresses()
        if let uid = authState.user?.uid {
        }
        await refreshPendingRunnerBanner()
        await fetchWhatsNew()
        await fetchAroundCampus()
        await refreshRunnerAvailability()
        await refreshWelcomeEligibility()
        await loyaltyStore.refresh()
        maybeRequestReview()
    }

    private func maybeRequestReview() {
        guard let uid = authState.user?.uid, !uid.isEmpty else { return }
        guard RoomDropCustomerSuccessfulDropFlag.hasCompleted(uid: uid) else { return }
        guard !RoomDropReviewRequestFlag.hasRequested(uid: uid) else { return }
        RoomDropReviewRequestFlag.markRequested(uid: uid)
        requestReview()
    }

    @ViewBuilder
    private var homeTabWithLifecycle: some View {
        homeTabSheetsAndFullScreen
            .task { await performHomeOnAppear() }
            .onChange(of: addresses) { _, _ in Task { await fetchWhatsNew(); await fetchAroundCampus() } }
            .onReceive(NotificationCenter.default.publisher(for: .roomDropOpenWhatsNewArticle)) { note in
                guard let raw = note.userInfo?["whatsNewId"] as? String, !raw.isEmpty else { return }
                Task { await openWhatsNewArticleFromPush(documentId: raw) }
            }
            .onChange(of: authState.user?.uid) { _, _ in
                welcomeEligibilityResolved = false
                applyHomeAddressCacheForCurrentUser()
                Task { await loadAddresses() }
                Task { await refreshPendingRunnerBanner() }
                Task { await refreshWelcomeEligibility() }
                Task { await loyaltyStore.refresh() }
            }
            .onChange(of: welcomeOfferEnabled) { _, _ in Task { await refreshWelcomeEligibility() } }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    Task { await refreshPendingRunnerBanner(); await refreshWelcomeEligibility() }
                }
            }
            .onChange(of: customerRatingRouter.pendingPayload) { _, new in
                if new == nil { Task { await refreshPendingRunnerBanner() } }
            }
            .onChange(of: activeDropMonitor.activeDrop?.orderId) { _, _ in Task { await refreshPendingRunnerBanner() } }
            .onChange(of: runnersAvailable) { _, v in activeDropMonitor.runnersAvailable = v }
            .onChange(of: showAddressSheet) { _, open in
                if !open { Task { await loadAddresses(); await refreshRunnerAvailability() } }
            }
            .onReceive(NotificationCenter.default.publisher(for: .roomDropQuickRequestDrop)) { _ in
                guard activeDropMonitor.activeDrop == nil else { return }
                if courierOrdersStore.hasActiveRun { showRunnerActiveRunBlocksRequestAlert = true; return }
                Task {
                    await loadAddresses()
                    await MainActor.run { requestDrop() }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .roomDropQuickResumeDrop)) { _ in
                guard activeDropMonitor.activeDrop != nil else { return }
                Task { await loadAddresses(); await MainActor.run { resumeActiveDrop() } }
            }
    }

    @ViewBuilder
    private var homeTabNavigationContent: some View {
        homeTabWithLifecycle
            .alert("Couldn’t start drop", isPresented: Binding(
                get: { dropError != nil },
                set: { if !$0 { dropError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(dropError ?? "")
            }
            .alert("Sign up to place a drop", isPresented: $showGuestSignUpRequiredAlert) {
                Button("Cancel", role: .cancel) {}
                Button("Create Account") {
                    router.openSignUpFromGuest()
                }
            } message: {
                Text("Create a free account to start getting food delivered to your room.")
            }
            .alert("Drops unavailable", isPresented: $showDropRequestsPausedAlert) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Drops have been temporarily disabled.")
            }
            .alert("Can’t request a drop", isPresented: $showRunnerActiveRunBlocksRequestAlert) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("You can’t request a drop while you have an active run.")
            }
            .sheet(item: $homeBannerRatingPayload) { payload in
                PostDeliveryRunnerRatingSheet(
                    orderId: payload.id,
                    firstName: payload.firstName,
                    selfieUrl: payload.selfieUrl,
                    initialStars: payload.initialStars,
                    onFinished: {
                        homeBannerRatingPayload = nil
                        Task { await refreshPendingRunnerBanner() }
                    }
                )
                .navigationTransition(.zoom(sourceID: HomeToolbarTransition.rateRunnerBanner, in: namespace))
            }
            .sheet(isPresented: $showNoRunnersSheet) {
                NoRunnersAvailableSheet()
            }
            .sheet(isPresented: $showFirstDropEducationSheet, onDismiss: {
                if startDropPaymentAfterEducationDismiss {
                    startDropPaymentAfterEducationDismiss = false
                    let skipLoyalty = skipLoyaltyGateAfterEducationDismiss
                    skipLoyaltyGateAfterEducationDismiss = false
                    startDropPaymentFlow(skipLoyaltyGate: skipLoyalty)
                }
            }) {
                FirstDropRequestEducationSheet {
                    startDropPaymentAfterEducationDismiss = true
                    showFirstDropEducationSheet = false
                }
            }
            .sheet(isPresented: $showLoyaltyPaymentChoiceSheet) {
                LoyaltyPaymentChoiceSheet(rewardKind: .roomDropRewards) { choice in
                    showLoyaltyPaymentChoiceSheet = false
                    switch choice {
                    case .redeemPoints:
                        startLoyaltyRedemptionFlow()
                    case .applePay:
                        if let uid = authState.user?.uid, !uid.isEmpty,
                           !RoomDropCustomerSuccessfulDropFlag.hasCompleted(uid: uid) {
                            skipLoyaltyGateAfterEducationDismiss = true
                            showFirstDropEducationSheet = true
                        } else {
                            startDropPaymentFlow(skipLoyaltyGate: true)
                        }
                    }
                }
                .presentationDetents([.fraction(0.52)])
                .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showWelcomeFreeDropSheet) {
                WelcomeFreeDropSheet {
                    showWelcomeFreeDropSheet = false
                    startWelcomeCompedDropFlow()
                }
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
            }
            .fullScreenCover(isPresented: $showServiceIntroBeforePayment) {
                RoomDropServiceIntroCover {
                    if let uid = authState.user?.uid, !uid.isEmpty {
                        RoomDropServiceIntroStorage.markSeen(uid: uid)
                    }
                    showServiceIntroBeforePayment = false
                    if pendingContinueDropPaymentAfterServiceIntro {
                        pendingContinueDropPaymentAfterServiceIntro = false
                        startDropPaymentFlowImpl()
                    }
                }
            }
            .fullScreenCover(isPresented: $showWhatIsRoomDropIntro) {
                RoomDropServiceIntroCover {
                    showWhatIsRoomDropIntro = false
                }
            }
    }

    var body: some View {
        NavigationStack {
            homeTabNavigationContent
        }
    }

    private func refreshPendingRunnerBanner() async {
        guard !authState.isGuest, Auth.auth().currentUser != nil else {
            await MainActor.run { pendingRunnerBanner = nil }
            return
        }
        do {
            let r = try await RoomDropFunctionsService.getHomePendingRunnerRating()
            await MainActor.run {
                if r.show, let oid = r.orderId, !oid.isEmpty {
                    pendingRunnerBanner = PendingRunnerBanner(
                        orderId: oid,
                        firstName: r.firstName,
                        selfieUrl: r.selfieUrl
                    )
                } else {
                    pendingRunnerBanner = nil
                }
            }
        } catch {
            await MainActor.run { pendingRunnerBanner = nil }
        }
    }

    private func applyHomeAddressCacheForCurrentUser() {
        guard let uid = authState.user?.uid, !uid.isEmpty else {
            addresses = []
            return
        }
        if let cached = RoomDropHomeAddressCache.cachedPrimary(for: uid) {
            addresses = [cached]
        } else {
            addresses = []
        }
    }

    private func refreshRunnerAvailability() async {
        guard let addr = addresses.first,
              let campusId = addr.campusId?.trimmingCharacters(in: .whitespacesAndNewlines),
              !campusId.isEmpty else {
            await MainActor.run { runnersAvailable = true }
            return
        }
        let buildingId = addr.buildingKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !buildingId.isEmpty else {
            await MainActor.run { runnersAvailable = true }
            return
        }
        let available = await RoomDropFunctionsService.checkBuildingAvailability(
            campusId: campusId,
            buildingId: buildingId
        )
        await MainActor.run { runnersAvailable = available }
    }

    private func refreshWelcomeEligibility() async {
        guard let uid = authState.user?.uid, !uid.isEmpty, !authState.isGuest else {
            await MainActor.run {
                welcomeFreeDropClaimed = false
                userHasDeliveredOrder = false
                userHasActiveOrder = false
                welcomeEligibilityResolved = true
            }
            return
        }
        let db = Firestore.firestore()
        let terminalStatuses: Set<String> = ["delivered", "canceled"]
        do {
            async let userSnap = db.collection("users").document(uid).getDocument()
            async let ordersSnap = db.collection("users").document(uid).collection("orders")
                .limit(to: 200)
                .getDocuments()
            let (user, orders) = try await (userSnap, ordersSnap)
            let claimed = user.data()?["welcomeFreeDropClaimed"] as? Bool == true
            let staffWelcomeReset = user.data()?["welcomeOfferStaffResetActive"] as? Bool == true

            var hasBlockingDelivered = false
            var hasActive = false
            for doc in orders.documents {
                let d = doc.data()
                let rawStatus = d["status"] as? String
                let st = rawStatus?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if st.isEmpty {
                    hasActive = true
                    continue
                }
                if st == "delivered" {
                    let welcomeComped = d["welcomeOfferComped"] as? Bool == true
                    if welcomeComped && staffWelcomeReset {
                        continue
                    }
                    hasBlockingDelivered = true
                    continue
                }
                if terminalStatuses.contains(st) {
                    continue
                }
                hasActive = true
            }

            await MainActor.run {
                welcomeFreeDropClaimed = claimed
                userHasDeliveredOrder = hasBlockingDelivered
                userHasActiveOrder = hasActive
                welcomeEligibilityResolved = true
            }
        } catch {
            await MainActor.run {
                welcomeFreeDropClaimed = false
                userHasDeliveredOrder = false
                userHasActiveOrder = false
                welcomeEligibilityResolved = true
            }
        }
    }

    private func fetchWhatsNew() async {
        await MainActor.run {
            let cached = RoomDropWhatsNewCache.load()
            if !cached.isEmpty {
                whatsNewItems = cached
            }
        }

        let db = Firestore.firestore()
        let addressList = await MainActor.run { addresses }
        do {
            let snapshot = try await db.collection("whatsNew")
                .order(by: "sortIndex")
                .getDocuments()
            var items: [WhatsNewOption] = []
            for document in snapshot.documents {
                let data = document.data()
                guard RoomDropEngagementAudience.isDocumentVisibleToUser(data: data, addresses: addressList) else {
                    continue
                }
                guard let item = WhatsNewOption(documentId: document.documentID, data: data) else { continue }
                items.append(item)
            }
            await MainActor.run { whatsNewItems = items }
            RoomDropWhatsNewCache.save(items)
        } catch {
        }
    }

    private func fetchAroundCampus() async {
        let db = Firestore.firestore()
        let campusId = await MainActor.run {
            addresses.first?.campusId?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        }
        guard !campusId.isEmpty else {
            await MainActor.run { aroundCampusItems = [] }
            return
        }
        do {
            let snapshot = try await db
                .collection("campuses").document(campusId)
                .collection("aroundCampus")
                .order(by: "sortIndex")
                .getDocuments()
            var items: [AroundCampusItem] = []
            for document in snapshot.documents {
                guard let item = AroundCampusItem(documentId: document.documentID, data: document.data()) else { continue }
                items.append(item)
            }
            await MainActor.run { aroundCampusItems = items }
        } catch {
        }
    }

    private func openWhatsNewArticleFromPush(documentId: String) async {
        let db = Firestore.firestore()
        do {
            let snap = try await db.collection("whatsNew").document(documentId).getDocument()
            guard let data = snap.data() else { return }
            let addressList = await MainActor.run { addresses }
            guard RoomDropEngagementAudience.isDocumentVisibleToUser(data: data, addresses: addressList) else {
                return
            }
            guard let item = WhatsNewOption(documentId: documentId, data: data) else { return }
            await MainActor.run { whatsNewArticle = item }
        } catch {
        }
    }

    private func loadAddresses() async {
        let uid = authState.user?.uid
        do {
            let list = try await RoomDropAddressService.fetchAddresses()
            await MainActor.run {
                addresses = list
                if let uid, !uid.isEmpty {
                    RoomDropHomeAddressCache.savePrimary(list.first, for: uid)
                }
            }
            if let cid = list.first?.campusId?.trimmingCharacters(in: .whitespacesAndNewlines), !cid.isEmpty {
                try? await RoomDropCampusCatalog.fetchBuildings(campusId: cid)
            }
        } catch {
            await MainActor.run {
                if addresses.isEmpty, let u = uid, !u.isEmpty,
                   let cached = RoomDropHomeAddressCache.cachedPrimary(for: u) {
                    addresses = [cached]
                }
            }
        }
    }

    private func continueToHandoffAfterPhoneLinkVerified() {
        guard let src = phoneNumberSheetSession ?? dropSession else { return }
        showHandoffConfirmation = false
        if phoneNumberSheetSession != nil {
            pendingHandoffAfterPhoneCoverDismiss = src
            phoneNumberSheetSession = nil
        } else {
            beginHandoffFetchAndPresentAfterPhoneCoverDismissed(src: src)
        }
    }

    private func beginHandoffFetchAndPresentAfterPhoneCoverDismissed(src: CreateOrderSessionResult) {
        resumingHandoff = true
        handoffResumeSpinnerDelayTask?.cancel()
        showDelayedHandoffSpinner = false
        Task {
            let orderId = src.orderId
            let dropForFetch: ActiveHomeDrop
            if let matched = await waitForMonitorActiveDrop(orderId: orderId, maxAttempts: 30, intervalNanoseconds: 80_000_000) {
                dropForFetch = matched
            } else {
                dropForFetch = ActiveHomeDrop(
                    orderId: src.orderId,
                    sessionId: src.sessionId,
                    status: "",
                    dropBuildingLabel: nil,
                    merchantName: nil,
                    etaText: nil,
                    tipWindowStatus: nil,
                    tipAmountCents: 0,
                    assignedCourierDisplayName: nil
                )
            }
            do {
                let result = try await fetchSessionForHandoff(drop: dropForFetch)
                await MainActor.run {
                    resumingHandoff = false
                    dropSession = result
                    showHandoffConfirmation = true
                }
            } catch {
                await MainActor.run {
                    resumingHandoff = false
                    dropSession = src
                    dropError = RoomDropFriendlyError.alertMessage(for: error)
                    showHandoffConfirmation = true
                }
            }
        }
    }

    private func waitForMonitorActiveDrop(orderId: String, maxAttempts: Int, intervalNanoseconds: UInt64) async -> ActiveHomeDrop? {
        for _ in 0 ..< maxAttempts {
            let d = await MainActor.run { activeDropMonitor.activeDrop }
            if let d, d.orderId == orderId { return d }
            try? await Task.sleep(nanoseconds: intervalNanoseconds)
        }
        return await MainActor.run {
            guard let d = activeDropMonitor.activeDrop, d.orderId == orderId else { return nil }
            return d
        }
    }

    private func resumeActiveDrop() {
        guard let drop = activeDropMonitor.activeDrop else { return }
        if authState.isGuest {
            showGuestSignUpRequiredAlert = true
            return
        }
        guard Auth.auth().currentUser != nil else { return }
        handoffResumeSpinnerDelayTask?.cancel()
        showDelayedHandoffSpinner = false
        resumingHandoff = true
        dropError = nil
        let wasShowingPhoneSheet = phoneNumberSheetSession != nil
        phoneNumberSheetSession = nil
        showHandoffConfirmation = false

        let delayTask = Task { @MainActor in
            do {
                try await Task.sleep(nanoseconds: 2_000_000_000)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            showDelayedHandoffSpinner = true
        }
        handoffResumeSpinnerDelayTask = delayTask

        Task {
            defer { delayTask.cancel() }
            do {
                let result = try await fetchSessionForHandoff(drop: drop)
                let latestStatus = try await fetchLatestOrderStatus(orderId: drop.orderId)
                let stillOnPhoneLinkStep = (latestStatus ?? drop.status) == "awaiting_order_text"
                await MainActor.run {
                    showDelayedHandoffSpinner = false
                    resumingHandoff = false
                    handoffResumeSpinnerDelayTask = nil
                    dropSession = result
                    phoneNumberSheetSession = stillOnPhoneLinkStep ? result : nil
                    showHandoffConfirmation = stillOnPhoneLinkStep ? false : (!wasShowingPhoneSheet)
                }
                if !stillOnPhoneLinkStep, wasShowingPhoneSheet {
                    try? await Task.sleep(nanoseconds: 350_000_000)
                    await MainActor.run { showHandoffConfirmation = true }
                }
            } catch {
                await MainActor.run {
                    showDelayedHandoffSpinner = false
                    resumingHandoff = false
                    handoffResumeSpinnerDelayTask = nil
                    dropError = RoomDropFriendlyError.alertMessage(for: error)
                }
            }
        }
    }

    private func fetchSessionForHandoff(drop: ActiveHomeDrop) async throws -> CreateOrderSessionResult {
        try await fetchSessionResultFromFirestore(sessionId: drop.sessionId, orderId: drop.orderId)
    }

    private func fetchSessionResultFromFirestore(sessionId: String, orderId: String) async throws -> CreateOrderSessionResult {
        let snap = try await Firestore.firestore()
            .collection("orderSessions")
            .document(sessionId)
            .getDocument()
        guard snap.exists, let data = snap.data() else {
            throw NSError(
                domain: "RoomDrop",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Couldn’t load your drop session. Try again."]
            )
        }
        let twilio = (data["twilioNumberE164"] as? String) ?? ""
        let reserved: String
        if let ts = data["reservedUntil"] as? Timestamp {
            reserved = ISO8601DateFormatter().string(from: ts.dateValue())
        } else {
            reserved = ""
        }
        return CreateOrderSessionResult(
            sessionId: sessionId,
            orderId: orderId,
            twilioNumberE164: twilio,
            reservedUntil: reserved
        )
    }

    private func fetchLatestOrderStatus(orderId: String) async throws -> String? {
        guard let uid = Auth.auth().currentUser?.uid, !uid.isEmpty else { return nil }
        let snap = try await Firestore.firestore()
            .collection("users")
            .document(uid)
            .collection("orders")
            .document(orderId)
            .getDocument()
        guard snap.exists else { return nil }
        return snap.data()?["status"] as? String
    }

    private func guestBlocksDrop() -> Bool {
        let anonymous = authState.isGuest || (Auth.auth().currentUser?.isAnonymous == true)
        guard anonymous else { return false }
        showGuestSignUpRequiredAlert = true
        return true
    }

    private func requestDrop() {
        guard !isCreatingDropSession else { return }
        if courierOrdersStore.hasActiveRun {
            showRunnerActiveRunBlocksRequestAlert = true
            return
        }
        if dropRequestsPaused {
            showDropRequestsPausedAlert = true
            return
        }
        if !runnersAvailable {
            showNoRunnersSheet = true
            return
        }
        guard addresses.first != nil else {
            showAddressSheet = true
            return
        }
        if guestBlocksDrop() { return }
        if let blockMsg = RoomDropCustomerCancelCooldown.blockedPlacementMessage(
            customerBlockedUntil: dropPlacementCooldownStore.customerBlockedUntil,
            staffBlockedUntil: dropPlacementCooldownStore.staffBlockedUntil,
            skipsOrderCooldowns: courierCapability.isDevUser
        ) {
            dropError = blockMsg
            return
        }
        guard let user = Auth.auth().currentUser else { return }
        if welcomeDropEligible {
            showWelcomeFreeDropSheet = true
            return
        }
        let uid = user.uid
        if loyaltyStore.freeOrdersAvailable > 0 {
            showLoyaltyPaymentChoiceSheet = true
            return
        }
        if !RoomDropCustomerSuccessfulDropFlag.hasCompleted(uid: user.uid) {
            skipLoyaltyGateAfterEducationDismiss = false
            startDropPaymentAfterEducationDismiss = false
            showFirstDropEducationSheet = true
            return
        }
        startDropPaymentFlow()
    }

    private func startDropPaymentFlow(skipLoyaltyGate: Bool = false) {
        guard !isCreatingDropSession else { return }
        if courierOrdersStore.hasActiveRun {
            showRunnerActiveRunBlocksRequestAlert = true
            return
        }
        guard addresses.first != nil else {
            showAddressSheet = true
            return
        }
        if guestBlocksDrop() { return }
        guard let user = Auth.auth().currentUser else { return }
        if !skipLoyaltyGate && loyaltyStore.freeOrdersAvailable > 0 {
            showLoyaltyPaymentChoiceSheet = true
            return
        }
        let uid = user.uid
        if RoomDropCustomerSuccessfulDropFlag.hasCompleted(uid: uid),
           !RoomDropServiceIntroStorage.hasSeen(uid: uid),
           !courierCapability.bypassesDropPayment {
            pendingContinueDropPaymentAfterServiceIntro = true
            showServiceIntroBeforePayment = true
            return
        }
        startDropPaymentFlowImpl()
    }

    private func startDropPaymentFlowImpl() {
        guard !isCreatingDropSession else { return }
        if courierOrdersStore.hasActiveRun {
            showRunnerActiveRunBlocksRequestAlert = true
            return
        }
        guard addresses.first != nil else {
            showAddressSheet = true
            return
        }
        if guestBlocksDrop() { return }
        guard let user = Auth.auth().currentUser else { return }
        dropError = nil
        let token = UUID()
        dropSessionRequestToken = token
        dropSession = nil
        phoneNumberSheetSession = nil
        isCreatingDropSession = true
        Task {
            do {
                let addr = addresses.first!
                let label = "\(addr.buildingDisplayName) · \(addr.room)".trimmingCharacters(in: .whitespaces)
                let campus = addr.campusId?.trimmingCharacters(in: .whitespacesAndNewlines)
                let campusArg = (campus?.isEmpty == false) ? campus : nil
                let buildingIdArg = addr.buildingKey.trimmingCharacters(in: .whitespacesAndNewlines)
                let dropBuildingId = buildingIdArg.isEmpty ? nil : buildingIdArg

                let result: CreateOrderSessionResult
                if courierCapability.bypassesDropPayment {
                    result = try await RoomDropFunctionsService.createOrderSession(
                        deliveryBuildingLabel: label.isEmpty ? nil : label,
                        campusId: campusArg,
                        dropBuildingId: dropBuildingId,
                        paymentIntentId: nil
                    )
                } else {
                    let prep = try await RoomDropFunctionsService.prepareDropPaymentIntent()
                    do {
                        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                            RoomDropDropPaymentPresenter.presentPaymentSheet(
                                clientSecret: prep.clientSecret,
                                publishableKey: prep.publishableKey,
                                amountCents: prep.amountCents
                            ) { paymentResult in
                                cont.resume(with: paymentResult)
                            }
                        }
                    } catch {
                        await RoomDropFunctionsService.cancelAbandonedDropPaymentIntentIfNeeded(
                            paymentIntentId: prep.paymentIntentId
                        )
                        throw error
                    }
                    result = try await RoomDropFunctionsService.createOrderSession(
                        deliveryBuildingLabel: label.isEmpty ? nil : label,
                        campusId: campusArg,
                        dropBuildingId: dropBuildingId,
                        paymentIntentId: prep.paymentIntentId
                    )
                }

                await MainActor.run {
                    guard dropSessionRequestToken == token else { return }
                    dropSession = result
                    isCreatingDropSession = false
                    phoneNumberSheetSession = result
                }
            } catch {
                await MainActor.run {
                    guard dropSessionRequestToken == token else { return }
                    isCreatingDropSession = false
                    phoneNumberSheetSession = nil
                    if let sheetErr = error as? RoomDropPaymentSheetError, sheetErr == .canceled {
                        dropError = nil
                    } else {
                        dropError = RoomDropFriendlyError.alertMessage(for: error)
                    }
                }
            }
        }
    }

    private func startWelcomeCompedDropFlow() {
        guard !isCreatingDropSession else { return }
        guard addresses.first != nil else { showAddressSheet = true; return }
        if guestBlocksDrop() { return }
        dropError = nil
        let token = UUID()
        dropSessionRequestToken = token
        dropSession = nil
        phoneNumberSheetSession = nil
        isCreatingDropSession = true
        Task {
            do {
                let addr = addresses.first!
                let label = "\(addr.buildingDisplayName) · \(addr.room)".trimmingCharacters(in: .whitespaces)
                let campus = addr.campusId?.trimmingCharacters(in: .whitespacesAndNewlines)
                let campusArg = (campus?.isEmpty == false) ? campus : nil
                let buildingIdArg = addr.buildingKey.trimmingCharacters(in: .whitespacesAndNewlines)
                let dropBuildingId = buildingIdArg.isEmpty ? nil : buildingIdArg
                let result = try await RoomDropFunctionsService.createWelcomeCompedOrder(
                    deliveryBuildingLabel: label.isEmpty ? nil : label,
                    campusId: campusArg,
                    dropBuildingId: dropBuildingId
                )
                await MainActor.run {
                    guard dropSessionRequestToken == token else { return }
                    dropSession = result
                    isCreatingDropSession = false
                    phoneNumberSheetSession = result
                }
                await refreshWelcomeEligibility()
            } catch {
                await MainActor.run {
                    guard dropSessionRequestToken == token else { return }
                    isCreatingDropSession = false
                    dropError = RoomDropFriendlyError.alertMessage(for: error)
                }
            }
        }
    }

    private func startLoyaltyRedemptionFlow() {
        guard !isCreatingDropSession else { return }
        guard addresses.first != nil else { showAddressSheet = true; return }
        if guestBlocksDrop() { return }
        dropError = nil
        let token = UUID()
        dropSessionRequestToken = token
        dropSession = nil
        phoneNumberSheetSession = nil
        isCreatingDropSession = true
        Task {
            do {
                let addr = addresses.first!
                let label = "\(addr.buildingDisplayName) · \(addr.room)".trimmingCharacters(in: .whitespaces)
                let campus = addr.campusId?.trimmingCharacters(in: .whitespacesAndNewlines)
                let campusArg = (campus?.isEmpty == false) ? campus : nil
                let buildingIdArg = addr.buildingKey.trimmingCharacters(in: .whitespacesAndNewlines)
                let dropBuildingId = buildingIdArg.isEmpty ? nil : buildingIdArg
                let result = try await RoomDropFunctionsService.createLoyaltyOrder(
                    deliveryBuildingLabel: label.isEmpty ? nil : label,
                    campusId: campusArg,
                    dropBuildingId: dropBuildingId
                )
                await MainActor.run {
                    guard dropSessionRequestToken == token else { return }
                    dropSession = result
                    isCreatingDropSession = false
                    phoneNumberSheetSession = result
                }
            } catch {
                await MainActor.run {
                    guard dropSessionRequestToken == token else { return }
                    isCreatingDropSession = false
                    dropError = RoomDropFriendlyError.alertMessage(for: error)
                }
            }
        }
    }

    private var homeToolbarAddressButton: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            showAddressSheet = true
        } label: {
            Image(systemName: "mappin.and.ellipse")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(RoomDropTheme.cta)
        }
        .matchedTransitionSource(id: HomeToolbarTransition.addressSheet, in: namespace)
        .accessibilityLabel("Delivery address")
    }

    private var homeToolbarProfileButton: some View {
        Button {
            
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            showHomeProfileDetail = true
        } label: {
            homeToolbarProfileAvatar
        }
        .accessibilityLabel("Profile")
    }

    private var homeToolbarProfileAvatar: some View {
        RoomDropProfilePhotoImage(
            image: profileCache.image,
            photoIdentity: profileCache.currentPhotoURL,
            placeholderStyle: .cta
        )
        .frame(width: 40, height: 40)
        .clipShape(Circle())
        .overlay(Circle().stroke(Color.black.opacity(0.08), lineWidth: 1))
    }
}
