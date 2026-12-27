import SwiftUI
import Combine
import FirebaseAuth
import UIKit

enum RoomDropTab: Hashable {
    case home
    case deliveries
    case orders
    case account
}

struct MainTabView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var tabBarHidden = false
    @EnvironmentObject private var authState: AuthState
    @EnvironmentObject private var router: RoomDropRouter
    @EnvironmentObject private var courierCapability: CourierCapability
    @EnvironmentObject private var activeDropMonitor: HomeActiveDropMonitor
    @EnvironmentObject private var runnerNotificationRouter: RoomDropRunnerNotificationRouter
    @StateObject private var courierOrdersStore = CourierOrdersStore()
    @StateObject private var runnerConnectStatus = RunnerConnectStatusStore()
    @StateObject private var dropPlacementCooldownStore = DropPlacementCooldownStore()
    @StateObject private var unreadCustomerChatStore = RunnerUnreadCustomerChatStore()
    @State private var selectedTab: RoomDropTab = .home
    @State private var hasSeededAvailableRuns = false
    @State private var lastAvailableRunIDs: Set<String> = []
    @State private var unseenAvailableRunIDs: Set<String> = []
    @State private var newDropRequestsPaused = false
    @State private var welcomeOfferEnabled = false

    var body: some View {
        sheetContent
        .onChange(of: router.stripeConnectOnboardingReturnPending) { _, pending in
            if pending {
                selectedTab = .account
            }
        }
        .onChange(of: selectedTab) { _, _ in
            syncCourierRunListener()
        }
        .onChange(of: selectedTab) { _, tab in
            if tab == .deliveries {
                clearUnseenAvailableRuns()
            }
        }
        .onChange(of: courierCapability.showDeliveriesTab) { _, show in
            if !show, selectedTab == .deliveries {
                selectedTab = .home
            }
            syncCourierRunListener()
            syncUnreadCustomerChatListener()
        }
        .onChange(of: courierCapability.courierDocId) { _, _ in
            syncCourierRunListener()
            syncRunnerConnectListen()
        }
        .onChange(of: courierCapability.runnerApplicationStatus) { _, _ in
            syncRunnerConnectListen()
        }
        .task {
            await refreshNewDropRequestsPaused()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await refreshNewDropRequestsPaused() }
            }
        }
        .onChange(of: selectedTab) { _, tab in
            if tab == .home {
                Task { await refreshNewDropRequestsPaused() }
            }
        }
        .onAppear {
            syncCourierRunListener()
            syncRunnerConnectListen()
            dropPlacementCooldownStore.listen(uid: authState.user?.uid)
            syncUnreadCustomerChatListener()
        }
        .onChange(of: authState.user?.uid) { _, uid in
            syncCourierRunListener()
            dropPlacementCooldownStore.listen(uid: uid)
            syncUnreadCustomerChatListener()
        }
        .onChange(of: courierOrdersStore.available.map(\.id)) { _, ids in
            handleAvailableRunsChanged(ids: Set(ids))
        }
        .onChange(of: courierOrdersStore.active.map(\.id)) { _, _ in
            syncUnreadCustomerChatListener()
        }
        .onChange(of: unreadCustomerChatStore.unreadOrderIds.count) { _, _ in
            updateSystemIconBadge()
        }
        .onReceive(RoomDropChatPresence.shared.$activeOrderChatOrderId.removeDuplicates()) { orderId in
            guard let orderId, !orderId.isEmpty else { return }
            unreadCustomerChatStore.markOrderRead(orderId)
            updateSystemIconBadge()
        }
        .onReceive(NotificationCenter.default.publisher(for: .roomDropHideTabBar)) { _ in
            withAnimation(.easeInOut(duration: 0.3)) { tabBarHidden = true }
        }
        .onReceive(NotificationCenter.default.publisher(for: .roomDropShowTabBar)) { _ in
            withAnimation(.easeInOut(duration: 0.3)) { tabBarHidden = false }
        }
        .onReceive(NotificationCenter.default.publisher(for: .roomDropOpenWhatsNewArticle)) { _ in
            selectedTab = .home
        }
    }

    private var baseContent: some View {
        mainTabRoot
            .tint(RoomDropTheme.cta)
            .environment(\.roomDropSelectedTab, $selectedTab)
            .environmentObject(RoomDropProfileImageCache.shared)
            .environmentObject(courierOrdersStore)
            .environmentObject(runnerConnectStatus)
            .environmentObject(dropPlacementCooldownStore)
            .safeAreaInset(edge: .bottom, spacing: 0) { tabBarInset }
    }

    private var sheetContent: some View {
        baseContent
            .onChange(of: runnerNotificationRouter.pendingSheetOrder) { _, newValue in
                if newValue != nil, courierCapability.showDeliveriesTab {
                    selectedTab = .deliveries
                }
            }
            .sheet(item: $runnerNotificationRouter.pendingSheetOrder) { pending in
                NavigationStack {
                    CourierOrderDetailView(orderId: pending.id)
                        .environmentObject(courierOrdersStore)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button {
                                    runnerNotificationRouter.dismissSheet()
                                } label: {
                                    Label("Close", systemImage: "xmark")
                                }
                                .labelStyle(.iconOnly)
                                .foregroundStyle(RoomDropTheme.cta)
                            }
                        }
                }
            }
            .sheet(isPresented: Binding(
                get: { runnerNotificationRouter.pendingInterceptedCheckOrderId != nil },
                set: { if !$0 { runnerNotificationRouter.dismissInterceptedCheck() } }
            )) {
                if let orderId = runnerNotificationRouter.pendingInterceptedCheckOrderId {
                    RunnerInterceptedCheckSheet(orderId: orderId)
                }
            }
            .sheet(isPresented: Binding(
                get: { runnerNotificationRouter.pendingOrderChatOrderId != nil },
                set: { if !$0 { runnerNotificationRouter.dismissOrderChat() } }
            )) {
                if let orderId = runnerNotificationRouter.pendingOrderChatOrderId {
                    NavigationStack {
                        OrderChatSheet(orderId: orderId)
                    }
                }
            }
            .eraseToAnyView()
    }

    @ViewBuilder
    private var mainTabRoot: some View {
        TabView(selection: $selectedTab) {
            HomeView(dropRequestsPaused: newDropRequestsPaused, welcomeOfferEnabled: welcomeOfferEnabled)
                .tag(RoomDropTab.home)
                .toolbarVisibility(.hidden, for: .tabBar)

            if courierCapability.showDeliveriesTab {
                CourierDeliveriesView()
                    .tag(RoomDropTab.deliveries)
                    .toolbarVisibility(.hidden, for: .tabBar)
            }

            OrdersView()
                .tag(RoomDropTab.orders)
                .toolbarVisibility(.hidden, for: .tabBar)

            AccountView()
                .tag(RoomDropTab.account)
                .toolbarVisibility(.hidden, for: .tabBar)
        }
    }

    private var tabBarVisibleTabs: [RoomDropTab] {
        var tabs: [RoomDropTab] = [.home]
        if courierCapability.showDeliveriesTab {
            tabs.append(.deliveries)
        }
        tabs.append(.orders)
        tabs.append(.account)
        return tabs
    }

    @ViewBuilder
    private var tabBarInset: some View {
        let activeDropVisible = activeDropMonitor.activeDrop != nil
        let runsPayoutBadgeVisible = runnerConnectStatus.shouldShowPayoutSetupReminder(courierCapability: courierCapability)
        RoomDropGlassTabStrip(
            selectedTab: $selectedTab,
            visibleTabs: tabBarVisibleTabs,
            showQuickAction: true,
            isViewDropQuickAction: activeDropVisible,
            dropRequestsPaused: newDropRequestsPaused || !activeDropMonitor.runnersAvailable,
            requestQuickActionDisabled: courierOrdersStore.hasActiveRun && !activeDropVisible,
            showRunsPayoutBadge: runsPayoutBadgeVisible,
            showRunsNewDropBadge: !unseenAvailableRunIDs.isEmpty,
            showRunsUnreadChatBadge: !unreadCustomerChatStore.unreadOrderIds.isEmpty
        ) {
            if activeDropVisible {
                NotificationCenter.default.post(name: .roomDropQuickResumeDrop, object: nil)
            } else {
                NotificationCenter.default.post(name: .roomDropQuickRequestDrop, object: nil)
            }
        }
        .roomDropTabBarPinnedUnderKeyboard()
        .opacity(tabBarHidden ? 0 : 1)
        .offset(y: tabBarHidden ? 80 : 0)
    }

    private func syncRunnerConnectListen() {
        runnerConnectStatus.listen(courierDocId: courierCapability.effectiveCourierDocIdForStripe)
    }

    private func syncCourierRunListener() {
        guard courierCapability.showDeliveriesTab, let uid = Auth.auth().currentUser?.uid else {
            courierOrdersStore.stop()
            hasSeededAvailableRuns = false
            lastAvailableRunIDs = []
            clearUnseenAvailableRuns()
            unreadCustomerChatStore.stop()
            return
        }
        let key = courierCapability.courierDocId ?? uid
        courierOrdersStore.listen(courierDocId: key)
    }

    private func syncUnreadCustomerChatListener() {
        guard courierCapability.showDeliveriesTab, let uid = Auth.auth().currentUser?.uid else {
            unreadCustomerChatStore.stop()
            updateSystemIconBadge()
            return
        }
        unreadCustomerChatStore.sync(runnerUid: uid, activeOrderIds: courierOrdersStore.active.map(\.id))
        updateSystemIconBadge()
    }

    private func handleAvailableRunsChanged(ids: Set<String>) {
        guard courierCapability.showDeliveriesTab else {
            hasSeededAvailableRuns = false
            lastAvailableRunIDs = []
            clearUnseenAvailableRuns()
            return
        }

        if !hasSeededAvailableRuns {
            hasSeededAvailableRuns = true
            lastAvailableRunIDs = ids
            clearUnseenAvailableRuns()
            return
        }

        let newlyAvailable = ids.subtracting(lastAvailableRunIDs)
        if !newlyAvailable.isEmpty {
            unseenAvailableRunIDs.formUnion(newlyAvailable)
        }
        unseenAvailableRunIDs = unseenAvailableRunIDs.intersection(ids)
        lastAvailableRunIDs = ids

        if selectedTab == .deliveries {
            clearUnseenAvailableRuns()
        } else {
            updateSystemIconBadge()
        }
    }

    private func clearUnseenAvailableRuns() {
        if unseenAvailableRunIDs.isEmpty {
            updateSystemIconBadge()
            return
        }
        unseenAvailableRunIDs.removeAll()
        updateSystemIconBadge()
    }

    private func updateSystemIconBadge() {
        let badgeValue = max(0, unseenAvailableRunIDs.count + unreadCustomerChatStore.unreadOrderIds.count)
        UIApplication.shared.applicationIconBadgeNumber = badgeValue
    }

    private func refreshNewDropRequestsPaused() async {
        do {
            let s = try await RoomDropFunctionsService.getCustomerDropSettings()
            await MainActor.run {
                newDropRequestsPaused = s.newDropRequestsPaused
                welcomeOfferEnabled = s.welcomeOfferEnabled
            }
        } catch {
            await MainActor.run {
                newDropRequestsPaused = false
                welcomeOfferEnabled = false
            }
        }
    }
}

private extension View {
    func eraseToAnyView() -> AnyView {
        AnyView(self)
    }
}

#Preview {
    MainTabView()
        .environmentObject(AuthState())
        .environmentObject(RoomDropRouter())
        .environmentObject(CourierCapability())
        .environmentObject(RoomDropRunnerNotificationRouter())
        .environmentObject(RoomDropCustomerRatingRouter())
        .environmentObject(RunnerConnectStatusStore())
        .environmentObject(CourierOrdersStore())
        .environmentObject(DropPlacementCooldownStore())
}
