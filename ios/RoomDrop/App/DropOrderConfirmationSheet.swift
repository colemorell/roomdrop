import CoreLocation
import FirebaseAuth
import FirebaseDatabase
import FirebaseFirestore
import MapKit
import SwiftUI
import UIKit

struct DropOrderConfirmationSheet: View {
    var buildingKey: String?
    var campusId: String?
    var deliverySummary: String?
    var twilioNumberE164: String?
    var orderId: String?
    var onOrderCanceled: (() -> Void)? = nil
    var onHandoffDismissed: ((String, Bool) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var customerRatingRouter: RoomDropCustomerRatingRouter
    @EnvironmentObject private var courierCapability: CourierCapability
    @EnvironmentObject private var profileCache: RoomDropProfileImageCache
    @State private var showInstructions = false
    @State private var orderAssignedCourierId: String?
    @State private var orderStatus: String = ""
    @State private var dropDeliveryPreference: String = "leave_at_door"
    @State private var runnerArrivedAtMs: Double?
    @State private var runnerArrivedFlag: Bool = false
    @State private var hasDeliveryPhoto: Bool = false
    @State private var orderListener: ListenerRegistration?
    @State private var runnerCoordinate: CLLocationCoordinate2D?
    @State private var runnerLocationHandle: DatabaseHandle?
    @State private var showCancelDropConfirmSheet = false
    @State private var handoffBottomSheetPresented = true
    @State private var pendingPresentCancelConfirmAfterBottomDismiss = false
    @State private var pendingPresentTipSheetAfterBottomDismiss = false
    @State private var cancelInFlight = false
    @State private var cancelError: String?
    @State private var runnerFirstName: String?
    @State private var runnerSelfieUrl: String?
    @State private var handoffRunnerSelfieImage: UIImage?
    @State private var handoffRunnerSelfieImageURLKey: String = ""
    @State private var runnerPreviewLoading = false
    @State private var runnerPreviewFetchToken = 0
    @State private var customerChatBusy = false
    @State private var chatOpenError: String?
    enum HandoffPanelTier { case compact, medium, expanded }
    @State private var panelTier: HandoffPanelTier = .compact
    @State private var panelTierBeforeAlert: HandoffPanelTier = .compact
    @State private var safeAreaBottomInset: CGFloat = 0
    @State private var handoffSheetMeasuredHeight: CGFloat = 0
    @State private var handoffFloatingCapsuleOpacity: CGFloat = 1
    @State private var showRunnerInfoSheet = false
    @State private var showHandoffUserProfileSheet = false
    @State private var showContactSupport = false
    @State private var ratingPresentationBusy = false
    @State private var messageRunnerDraft = ""
    @FocusState private var messageRunnerFieldFocused: Bool
    @State private var handoffInlineChatEngaged = false
    @State private var handoffChatHasTranscript = false
    @State private var handoffMessagesProbeRef: DatabaseReference?
    @State private var handoffMessagesProbeHandle: DatabaseHandle?
    @State private var showHandoffChatSheet = false
    @State private var handoffUnreadFromRunner = false
    @State private var runnerAssignedLocalDate: Date?
    private static let handoffRunnerLateThresholdMinutes: Double = 30

    @State private var tipWindowStatus: String = ""
    @State private var tipAmountCents: Int = 0
    @State private var showTipSheet = false

    private var tipWindowOpen: Bool { tipWindowStatus == "open" && tipAmountCents == 0 }
    private var tipRunnerFirstName: String { runnerFirstName ?? "your runner" }

    @State private var handoffRecentRows: [HandoffRecentDropRow] = []
    @State private var handoffRecentDropsLoading = false
    @State private var recentDropDetailSelection: HandoffOrderDetailSheetItem?
    @State private var aroundCampusArticleItem: AroundCampusItem?
    @State private var aroundCampusItems: [AroundCampusItem] = []

    private static let handoffDetailSpan = MKCoordinateSpan(latitudeDelta: 0.002, longitudeDelta: 0.002)

    private static let handoffEdgeInset: CGFloat = 20
    private static let handoffBottomContentExtra: CGFloat = 22

    private var pinRegion: MKCoordinateRegion {
        let center: CLLocationCoordinate2D
        if let buildingKey {
            center = RoomDropResidenceMapLocations.coordinate(campusId: campusId, buildingKey: buildingKey)
        } else {
            center = RoomDropResidenceMapLocations.defaultCampusCenter
        }
        return MKCoordinateRegion(center: center, span: Self.handoffDetailSpan)
    }

    private var pinCoordinate: CLLocationCoordinate2D {
        if let buildingKey {
            return RoomDropResidenceMapLocations.coordinate(campusId: campusId, buildingKey: buildingKey)
        }
        return RoomDropResidenceMapLocations.defaultCampusCenter
    }

    @State private var mapPosition: MapCameraPosition = .region(
        MKCoordinateRegion(center: RoomDropResidenceMapLocations.defaultCampusCenter, span: DropOrderConfirmationSheet.handoffDetailSpan)
    )
    @State private var didFitHandoffMapToRunnerAndDropoff = false

    private var phoneDisplay: String? {
        guard let e = twilioNumberE164, !e.isEmpty else { return nil }
        return RoomDropE164Display.format(e)
    }

    private var handoffProgressPhase: Int {
        if orderStatus == "delivered" { return 2 }
        if let id = orderAssignedCourierId, !id.isEmpty { return 1 }
        if orderStatus == "courier_assigned" { return 1 }
        return 0
    }

    private var runnerHasInterceptedDrop: Bool {
        switch orderStatus {
        case "delivering", "delivered":
            return true
        default:
            return false
        }
    }

    private var shouldListenForRunnerLocation: Bool {
        guard let orderId, !orderId.isEmpty, orderId != "preview" else { return false }
        if orderStatus == "delivered" || orderStatus == "canceled" { return false }
        if let id = orderAssignedCourierId, !id.isEmpty { return true }
        if orderStatus == "courier_assigned" { return true }
        return false
    }

    private var canCancelOrder: Bool {
        guard let orderId, !orderId.isEmpty, orderId != "preview" else { return false }
        if orderStatus == "delivered" || orderStatus == "canceled" { return false }
        if let id = orderAssignedCourierId, !id.isEmpty { return false }
        switch orderStatus {
        case "courier_assigned", "courier_heading_to_pickup", "picked_up", "delivering":
            return false
        default:
            return true
        }
    }

    private var showRunnerHandoffChrome: Bool {
        guard let oid = orderId, !oid.isEmpty, oid != "preview",
              let cid = orderAssignedCourierId, !cid.isEmpty
        else { return false }
        return runnerPreviewLoading || runnerFirstName != nil
    }

    private var messageRunnerReady: Bool {
        runnerFirstName != nil && !runnerPreviewLoading
    }

    private var showHandoffInlineMessagesPanel: Bool {
        guard panelTier != .compact else { return false }
        guard let orderId, !orderId.isEmpty, orderId != "preview" else { return false }
        guard hasAssignedRunnerForMessaging else { return false }
        if handoffInlineChatEngaged { return true }
        if handoffChatHasTranscript { return true }
        let trimmed = messageRunnerDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        return messageRunnerFieldFocused || !trimmed.isEmpty
    }

    private var hasAssignedRunnerForMessaging: Bool {
        if let id = orderAssignedCourierId, !id.isEmpty { return true }
        if orderStatus == "courier_assigned" { return true }
        return false
    }

    private var handoffLockPanelTierAgainstGeometryCollapse: Bool {
        messageRunnerFieldFocused
            || !messageRunnerDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || handoffInlineChatEngaged
            || handoffChatHasTranscript
    }

    private var canOpenRunnerProfile: Bool {
        guard let oid = orderId, !oid.isEmpty, oid != "preview" else { return false }
        guard let cid = orderAssignedCourierId, !cid.isEmpty else { return false }
        return true
    }

    var body: some View {
        handoffMapExperience
            .tint(RoomDropTheme.cta)
            .alert("Couldn’t cancel", isPresented: Binding(
                get: { cancelError != nil },
                set: { if !$0 { cancelError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(cancelError ?? "")
            }
            .sheet(isPresented: $showCancelDropConfirmSheet) {
                cancelDropConfirmationSheet
                    .presentationDetents([.height(220)])
                    .presentationDragIndicator(.visible)
                    .interactiveDismissDisabled(true)
            }
            .onChange(of: showHandoffChatSheet) { _, open in
                if open { handoffUnreadFromRunner = false }
            }
            .sheet(isPresented: $showTipSheet, onDismiss: {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    handoffBottomSheetPresented = true
                    panelTier = panelTierBeforeAlert
                }
            }) {
                if let oid = orderId, !oid.isEmpty, oid != "preview" {
                    TipSheetView(
                        orderId: oid,
                        runnerFirstName: tipRunnerFirstName,
                        onDismiss: {
                            tipWindowStatus = "closed"
                        }
                    )
                }
            }
        .onAppear {
            didFitHandoffMapToRunnerAndDropoff = false
            mapPosition = .region(pinRegion)
            attachOrderListener()
            attachHandoffMessagesProbe()
            Task { await profileCache.loadFromUserDocumentIfNeeded() }
            if let oid = orderId, !oid.isEmpty, oid != "preview" {
                HandoffLiveActivityManager.startIfNeeded(orderId: oid)
            }
        }
        .onDisappear {
            detachOrderListener()
            detachHandoffMessagesProbe()
            detachRunnerLocationObserver()
            NotificationCenter.default.post(name: .roomDropShowTabBar, object: nil)
            messageRunnerDraft = ""
            handoffInlineChatEngaged = false
            handoffChatHasTranscript = false
            handoffUnreadFromRunner = false
            runnerAssignedLocalDate = nil
            handoffRunnerSelfieImage = nil
            handoffRunnerSelfieImageURLKey = ""
            if let oid = orderId, !oid.isEmpty, oid != "preview" {
                onHandoffDismissed?(oid, orderStatus == "delivered")
            }
        }
    }

    private var handoffToolbarHasTrailingItems: Bool {
        twilioNumberE164.map { !$0.isEmpty } ?? false
    }

    private var runnerAssignedForAvatar: Bool {
        guard let id = orderAssignedCourierId, !id.isEmpty else { return false }
        return true
    }

    private var handoffSheetMeasuredHeightForFloatingChrome: CGFloat {
        let raw = handoffSheetMeasuredHeight < 1 ? 80 : handoffSheetMeasuredHeight
        return min(raw, 350 + safeAreaBottomInset)
    }

    private var handoffFloatingChromeAnimation: Animation {
        .interpolatingSpring(duration: 0.22, bounce: 0, initialVelocity: 0)
    }

    private var handoffMapExperience: some View {
        NavigationStack {
            ZStack(alignment: .bottomTrailing) {
                Map(position: $mapPosition) {
                    Marker("Drop-off", coordinate: pinCoordinate)
                        .tint(RoomDropTheme.cta)
                    if let runner = runnerCoordinate, shouldListenForRunnerLocation {
                        Annotation(runnerFirstName ?? "Runner", coordinate: runner, anchor: .bottom) {
                            RunnerMapPin(selfieUrl: runnerSelfieUrl, cachedImage: handoffRunnerSelfieImage)
                        }
                    }
                }
                .mapStyle(.standard)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea()
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    Color.clear.frame(height: 80)
                }
                .onGeometryChange(for: CGFloat.self, of: { $0.safeAreaInsets.bottom }) { v in
                    safeAreaBottomInset = v
                }

                if handoffToolbarHasTrailingItems {
                    floatingActionCapsule
                        .opacity(handoffFloatingCapsuleOpacity)
                        .offset(y: -handoffSheetMeasuredHeightForFloatingChrome)
                        .animation(handoffFloatingChromeAnimation, value: handoffSheetMeasuredHeight)
                        .animation(handoffFloatingChromeAnimation, value: handoffFloatingCapsuleOpacity)
                        .padding(.trailing, 16)
                        .offset(y: -(safeAreaBottomInset + 10))
                }
            }
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel("Close")
                }
                if canCancelOrder {
                    ToolbarItem(placement: .topBarTrailing) {
                        handoffCancelToolbarButton()
                    }
                    if #available(iOS 26.0, *) {
                        ToolbarSpacer(.fixed, placement: .topBarTrailing)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showContactSupport = true
                    } label: {
                        Image(systemName: "person.crop.circle.badge.questionmark")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(RoomDropTheme.cta)
                    }
                    .accessibilityLabel("Contact support")
                }
            }
            .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
            .sheet(isPresented: $handoffBottomSheetPresented, onDismiss: {
                if pendingPresentCancelConfirmAfterBottomDismiss {
                    pendingPresentCancelConfirmAfterBottomDismiss = false
                    showCancelDropConfirmSheet = true
                } else if pendingPresentTipSheetAfterBottomDismiss {
                    pendingPresentTipSheetAfterBottomDismiss = false
                    showTipSheet = true
                }
            }) {
            handoffSheetContent
                .presentationDetents(handoffSheetPresentationDetents, selection: sheetDetentBinding)
                .presentationBackgroundInteraction(.enabled)
                .presentationCornerRadius(nil)
                .presentationBackground {
                    if #unavailable(iOS 26) { Rectangle().fill(.ultraThinMaterial) }
                }
                .interactiveDismissDisabled()
                .ignoresSafeArea()
                .onGeometryChange(for: CGFloat.self) {
                    max(min($0.size.height, 400 + safeAreaBottomInset), 0)
                } action: { _, newValue in
                    handoffSheetMeasuredHeight = newValue
                    let mediumBand = 350 + safeAreaBottomInset
                    let fadeProgress = max(min((newValue - mediumBand) / 50, 1), 0)
                    handoffFloatingCapsuleOpacity = 1 - fadeProgress

                    if newValue > 400 {
                        panelTier = .expanded
                    } else if newValue > 200 {
                        panelTier = .medium
                    } else if handoffLockPanelTierAgainstGeometryCollapse {
                        if panelTier == .compact { panelTier = .medium }
                    } else {
                        panelTier = .compact
                    }
                }
                .sheet(isPresented: $showInstructions) {
                    Group {
                        if let e = twilioNumberE164, let d = phoneDisplay {
                            DeliveryAppInstructionsSheet(phoneDisplay: d, phoneE164: e)
                        }
                    }
                }
                .sheet(isPresented: $showRunnerInfoSheet) {
                    if let oid = orderId, oid != "preview" {
                        RunnerProfileForCustomerSheet(orderId: oid)
                    }
                }
                .sheet(isPresented: $showHandoffUserProfileSheet) {
                    AccountProfileSheet()
                }
                .sheet(isPresented: $showContactSupport) {
                    NavigationStack { ContactSupportView() }
                }
                .sheet(item: $recentDropDetailSelection) { sel in
                    CustomerOrderHistoryDetailView(orderId: sel.id)
                }
                .sheet(item: $aroundCampusArticleItem) { item in
                    NavigationStack {
                        AroundCampusArticleView(item: item)
                    }
                    .liquidGlassNavigationBarChrome()
                }
                .sheet(isPresented: $showHandoffChatSheet) {
                    if let oid = orderId, !oid.isEmpty, oid != "preview" {
                        NavigationStack {
                            OrderChatSheet(orderId: oid, recipientName: runnerFirstName)
                        }
                        .liquidGlassNavigationBarChrome()
                    }
                }
                .alert("Couldn't open chat", isPresented: Binding(
                    get: { chatOpenError != nil },
                    set: { if !$0 { chatOpenError = nil } }
                )) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text(chatOpenError ?? "")
                }
            }
        }
    }

    private var handoffSheetPresentationDetents: Set<PresentationDetent> {
        [.height(80), .height(350), .large]
    }

    private var sheetDetentBinding: Binding<PresentationDetent> {
        Binding(
            get: {
                switch panelTier {
                case .compact: return .height(80)
                case .medium: return .height(350)
                case .expanded: return .large
                }
            },
            set: { d in
                if d == .large {
                    panelTier = .expanded
                    return
                }
                if d == .height(350) {
                    panelTier = .medium
                    return
                }
                if handoffLockPanelTierAgainstGeometryCollapse {
                    if panelTier == .expanded { return }
                    if panelTier == .medium { return }
                    panelTier = .medium
                    return
                }
                panelTier = .compact
            }
        )
    }

    private var cancelDropConfirmationSheet: some View {
        VStack(spacing: 0) {
            Text(RoomDropCustomerCancelCooldown.cancelConfirmationMessage)
                .font(.headline)
                .foregroundStyle(RoomDropTheme.primaryLabel)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 20)
                .padding(.top, 10)
                .padding(.bottom, 12)

            VStack(spacing: 10) {
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    showCancelDropConfirmSheet = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                        handoffBottomSheetPresented = true
                        panelTier = panelTierBeforeAlert
                    }
                } label: {
                    Text("Don't cancel")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .buttonStyle(.glass)

                Button {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    showCancelDropConfirmSheet = false
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 450_000_000)
                        handoffBottomSheetPresented = true
                        await performCancelOrder()
                    }
                } label: {
                    Text("Cancel order")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .buttonStyle(.glassProminent)
                .tint(RoomDropTheme.cta)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 16)
        }
        .frame(maxWidth: .infinity)
    }

    private var floatingActionCapsule: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            showInstructions = true
        } label: {
            Image(systemName: "info.circle").font(.title3)
        }
        .accessibilityLabel("Delivery app instructions")
        .foregroundStyle(Color.primary)
        .padding(.vertical, 16)
        .padding(.horizontal, 14)
        .modifier(HandoffGlassChromeModifier(cornerRadius: 999))
        .tint(RoomDropTheme.cta)
    }

    @ViewBuilder
    private func handoffCancelToolbarButton() -> some View {
        if cancelInFlight {
            ProgressView()
                .controlSize(.regular)
                .tint(RoomDropTheme.cta)
                .frame(minWidth: 44, minHeight: 36)
        } else {
            Button("Cancel") {
                beginHandoffCancelFlowFromHandoffSheet()
            }
            .foregroundStyle(RoomDropTheme.cta)
            .disabled(cancelInFlight)
        }
    }

    private var handoffPhaseHeadline: String {
        switch handoffProgressPhase {
        case 0:
            return "Finding a runner"
        case 1:
            return runnerHasInterceptedDrop ? "Handoff in progress" : "Runner assigned"
        default:
            return "Delivered"
        }
    }

    private var handoffPhaseSubline: String {
        switch handoffProgressPhase {
        case 0:
            return "Hang tight — we’ll match someone to your drop."
        case 1:
            if runnerHasInterceptedDrop, runnerArrivedAtMs != nil {
                return "Runner arrived, please meet them at the room entrance."
            }
            if runnerHasInterceptedDrop {
                return "They’re on the way with your order."
            }
            let name = runnerFirstName ?? "your runner"
            return "Waiting for \(name) to intercept the order."
        default:
            return "Thanks for using RoomDrop."
        }
    }

    private var showRunnerWaitingCTA: Bool {
        guard handoffProgressPhase == 1 else { return false }
        guard runnerHasInterceptedDrop else { return false }
        guard runnerArrivedAtMs != nil || runnerArrivedFlag else { return false }
        guard !hasDeliveryPhoto else { return false }
        return dropDeliveryPreference == "hand_to_me"
    }

    private var handoffRunnerLateDeadline: Date? {
        guard let start = runnerAssignedLocalDate else { return nil }
        guard orderStatus != "delivered", orderStatus != "canceled" else { return nil }
        return start.addingTimeInterval(Self.handoffRunnerLateThresholdMinutes * 60)
    }

    private var handoffRunnerLateCard: some View {
        Button {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            UIApplication.shared.open(RoomDropSupportRouter.supportPhoneTelURL)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Text("Your runner seems to be taking longer than expected")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Something may have come up — tap to call our team and we'll make it right.")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white.opacity(0.92))
                    .fixedSize(horizontal: false, vertical: true)
                if let oid = orderId, !oid.isEmpty, oid != "preview" {
                    Text("Order \(oid)")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.white.opacity(0.65))
                        .padding(.top, 4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(RoomDropTheme.cta.opacity(0.95))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var runnerFirstNameDisplay: String {
        let raw = (runnerFirstName ?? "Your runner").trimmingCharacters(in: .whitespacesAndNewlines)
        return raw.isEmpty ? "Your runner" : raw
    }

    private var runnerWaitingCTACard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(runnerFirstNameDisplay) has arrived with your order")
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
            Text("Please go meet them and grab it.")
                .font(.caption.weight(.medium))
                .foregroundStyle(.white.opacity(0.92))
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(RoomDropTheme.cta.opacity(0.95))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var handoffPinnedMessageRunnerChrome: some View {
        handoffGlassTopChrome
            .padding(.horizontal, Self.handoffEdgeInset)
            .padding(.top, 8)
            .padding(.bottom, 8)
    }

    private var handoffSheetContent: some View {
        ScrollView(.vertical) {
            handoffSheetScrollMainContent
                .padding(.horizontal, Self.handoffEdgeInset)
                .padding(.top, 10)
                .padding(.bottom, Self.handoffBottomContentExtra)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDisabled(panelTier == .compact)
        .modifier(HandoffScrollTopEdgeEffectModifier())
        .safeAreaInset(edge: .top, spacing: 0) {
            handoffPinnedMessageRunnerChrome
        }
        .animation(.spring(response: 0.34, dampingFraction: 0.88), value: showHandoffInlineMessagesPanel)
        .animation(.interpolatingSpring(duration: 0.3, bounce: 0, initialVelocity: 0), value: panelTier)
        .animation(.interpolatingSpring(duration: 0.3, bounce: 0, initialVelocity: 0), value: runnerAssignedForAvatar)
        .task {
            await loadHandoffRecentDrops()
            await fetchAroundCampus()
        }
        .onChange(of: messageRunnerFieldFocused) { _, focused in
            if focused {
                if panelTier == .compact {
                    panelTier = .expanded
                }
                Task { await openHandoffMessagingInline() }
            }
        }
        .onChange(of: showHandoffInlineMessagesPanel) { _, show in
            if show {
                panelTier = .expanded
            }
        }
    }

    @ViewBuilder
    private var handoffSheetScrollMainContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            if showRunnerWaitingCTA {
                runnerWaitingCTACard
            }

            handoffProgressGlassCard

            if let deadline = handoffRunnerLateDeadline {
                TimelineView(.periodic(from: deadline, by: 60)) { context in
                    if context.date >= deadline {
                        handoffRunnerLateCard
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
            }

            if showHandoffInlineMessagesPanel {
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    handoffUnreadFromRunner = false
                    showHandoffChatSheet = true
                } label: {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Messages")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(RoomDropTheme.primaryLabel)
                            Text("View your chat with \(runnerFirstNameDisplay)")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(RoomDropTheme.secondaryLabel75)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(RoomDropTheme.secondaryLabel75)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .modifier(HandoffGlassChromeModifier(cornerRadius: 16))
                }
                .buttonStyle(.plain)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            if tipWindowOpen {
                TipWindowCard(
                    orderId: orderId ?? "",
                    runnerFirstName: tipRunnerFirstName,
                    onTap: {
                        panelTierBeforeAlert = panelTier
                        pendingPresentTipSheetAfterBottomDismiss = true
                        handoffBottomSheetPresented = false
                    }
                )
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            if showRunnerHandoffChrome, orderStatus == "delivered" {
                Button {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    Task { await presentRatingSheetFromHandoff() }
                } label: {
                    Group {
                        if ratingPresentationBusy || !messageRunnerReady {
                            HStack(spacing: 10) {
                                RoomDropSplashSpinner(palette: .onCTA, diameter: 22)
                                Text("Rate your order").font(.body.weight(.semibold))
                            }
                        } else {
                            Text("Rate your order").font(.body.weight(.semibold))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                }
                .buttonStyle(.glassProminent)
                .tint(RoomDropTheme.cta)
                .disabled(ratingPresentationBusy || !messageRunnerReady)
            }

            handoffRecentsSection

            handoffAroundCampusCarouselSection

            handoffBottomActionCapsules
        }
    }

    private var handoffProgressGlassCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(handoffPhaseHeadline)
                .font(.body.weight(.semibold))
                .foregroundStyle(RoomDropTheme.primaryLabel)
                .fixedSize(horizontal: false, vertical: true)
            Text(handoffPhaseSubline)
                .font(.caption.weight(.medium))
                .foregroundStyle(RoomDropTheme.primaryLabel.opacity(0.6))
                .fixedSize(horizontal: false, vertical: true)
            DropConfirmationProgressRow(phase: handoffProgressPhase)
                .compositingGroup()
                .padding(.top, 4)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(HandoffGlassChromeModifier(cornerRadius: 16))
    }

    @ViewBuilder
    private var handoffRecentsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Recents")
                .font(.title3.weight(.semibold))
                .foregroundStyle(RoomDropTheme.primaryLabel)

            if handoffRecentDropsLoading && handoffRecentRows.isEmpty && recentDropDetailSelection == nil {
                HStack(spacing: 10) {
                    RoomDropSplashSpinner(palette: .brand, diameter: 22)
                    Text("Loading…")
                        .font(.subheadline)
                        .foregroundStyle(RoomDropTheme.secondaryLabel75)
                }
                .padding(.vertical, 8)
            } else if handoffRecentRows.isEmpty {
                Text("Past drops will show up here.")
                    .font(.subheadline)
                    .foregroundStyle(RoomDropTheme.secondaryLabel75)
            } else {
                VStack(spacing: 0) {
                    ForEach(handoffRecentRows) { row in
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            customerChatBusy = false
                            messageRunnerFieldFocused = false
                            recentDropDetailSelection = HandoffOrderDetailSheetItem(id: row.id)
                        } label: {
                            HStack(alignment: .center, spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(row.title)
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(RoomDropTheme.primaryLabel)
                                        .multilineTextAlignment(.leading)
                                    Text(row.detail)
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(RoomDropTheme.secondaryLabel75)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(RoomDropTheme.secondaryLabel75)
                            }
                            .padding(.vertical, 12)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if row.id != handoffRecentRows.last?.id {
                            Divider().opacity(0.35)
                        }
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .modifier(HandoffGlassChromeModifier(cornerRadius: 16))
            }
        }
    }

    @ViewBuilder private var handoffAroundCampusCarouselSection: some View {
        if !aroundCampusItems.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Around campus")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(RoomDropTheme.primaryLabel)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(aroundCampusItems) { item in
                            AroundCampusHandoffCarouselTile(item: item) {
                                aroundCampusArticleItem = item
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    private var handoffBottomActionCapsules: some View {
        VStack(spacing: 12) {
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                showContactSupport = true
            } label: {
                Text("Report an issue")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
            }
            .buttonStyle(.glass)
            .tint(RoomDropTheme.cta)

            if canCancelOrder {
                if cancelInFlight {
                    ProgressView()
                        .controlSize(.regular)
                        .tint(RoomDropTheme.cta)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                } else {
                    Button {
                        beginHandoffCancelFlowFromHandoffSheet()
                    } label: {
                        Text("Cancel order")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(RoomDropTheme.cta)
                }
            }
        }
        .padding(.top, 4)
    }

    private func beginHandoffCancelFlowFromHandoffSheet() {
        guard canCancelOrder else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        panelTierBeforeAlert = panelTier
        pendingPresentCancelConfirmAfterBottomDismiss = true
        handoffBottomSheetPresented = false
    }

    private var handoffGlassTopChrome: some View {
        HStack(alignment: .center, spacing: 12) {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: "bubble.left.and.bubble.right.fill")
                    .font(.body)
                    .foregroundStyle(handoffUnreadFromRunner ? RoomDropTheme.cta : .secondary)
                    .accessibilityHidden(true)
                    .overlay(alignment: .topTrailing) {
                        if handoffUnreadFromRunner {
                            Circle()
                                .fill(RoomDropTheme.cta)
                                .frame(width: 8, height: 8)
                                .offset(x: 5, y: -4)
                        }
                    }

                if !messageRunnerReady {
                    Text("Finding runner…")
                        .font(.body)
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .allowsHitTesting(false)
                } else {
                    TextField("", text: $messageRunnerDraft, prompt: Text("Message runner").foregroundStyle(.secondary))
                        .textFieldStyle(.plain)
                        .font(.body)
                        .foregroundStyle(RoomDropTheme.primaryLabel)
                        .lineLimit(1)
                        .focused($messageRunnerFieldFocused)
                        .submitLabel(.send)
                        .onSubmit { sendHandoffDraftMessage() }
                        .disabled(customerChatBusy)
                        .opacity(customerChatBusy ? 0.55 : 1)
                        .accessibilityLabel("Message runner")

                    if customerChatBusy {
                        ProgressView()
                            .controlSize(.small)
                            .tint(Color.primary)
                    } else if !messageRunnerDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Button {
                            sendHandoffDraftMessage()
                        } label: {
                            Image(systemName: "arrow.up.circle.fill")
                                .font(.system(size: 28))
                                .symbolRenderingMode(.monochrome)
                                .foregroundStyle(RoomDropTheme.cta)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Send")
                    }
                }
            }
            .simultaneousGesture(
                TapGesture().onEnded {
                    if panelTier == .compact {
                        panelTier = .expanded
                    }
                }
            )
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoomDropTheme.groupedFill)
            .clipShape(Capsule(style: .continuous))

            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                if canOpenRunnerProfile {
                    showRunnerInfoSheet = true
                } else {
                    showHandoffUserProfileSheet = true
                }
            } label: {
                handoffSheetAvatarCore
            }
            .buttonStyle(.plain)
            .accessibilityLabel(canOpenRunnerProfile ? "Runner profile" : "Your profile")
        }
        .padding(.vertical, 4)
    }

    private func sendHandoffDraftMessage() {
        guard hasAssignedRunnerForMessaging else { return }
        let trimmed = messageRunnerDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let oid = orderId, !oid.isEmpty, oid != "preview" else { return }
        let backup = messageRunnerDraft
        messageRunnerDraft = ""
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        Task { @MainActor in
            customerChatBusy = true
            defer { customerChatBusy = false }
            do {
                try await RoomDropFunctionsService.ensureOrderChatMeta(orderId: oid)
                OrderChatOutgoing.send(orderId: oid, text: trimmed) { err in
                    Task { @MainActor in
                        if err != nil {
                            messageRunnerDraft = backup
                            chatOpenError = err?.localizedDescription ?? "Couldn’t send"
                        } else {
                            handoffInlineChatEngaged = true
                            handoffUnreadFromRunner = false
                            messageRunnerFieldFocused = false
                            showHandoffChatSheet = true
                        }
                    }
                }
            } catch {
                messageRunnerDraft = backup
                chatOpenError = error.localizedDescription
            }
        }
    }

    private func openHandoffMessagingInline() async {
        guard let orderId, !orderId.isEmpty, orderId != "preview" else { return }
        customerChatBusy = true
        defer { customerChatBusy = false }
        do {
            try await RoomDropFunctionsService.ensureOrderChatMeta(orderId: orderId)
        } catch {
            await MainActor.run { chatOpenError = error.localizedDescription }
        }
    }

    private var handoffSheetAvatarCore: some View {
        Group {
            if runnerAssignedForAvatar {
                handoffSheetRunnerAvatar
                    .transition(.blurReplace)
            } else {
                handoffSheetCustomerAvatar
                    .transition(.blurReplace)
            }
        }
        .frame(width: 48, height: 48)
        .clipShape(Circle())
    }

    private var handoffSheetCustomerAvatar: some View {
        RoomDropProfilePhotoImage(
            image: profileCache.image,
            photoIdentity: profileCache.currentPhotoURL,
            placeholderStyle: .handoffLarge
        )
        .frame(width: 48, height: 48)
        .clipShape(Circle())
    }

    private var handoffSheetRunnerAvatar: some View {
        Group {
            if let img = handoffRunnerSelfieImage {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
            } else if runnerSelfieUrl != nil {
                Circle()
                    .fill(RoomDropTheme.groupedFill)
                    .overlay {
                        ProgressView()
                            .controlSize(.small)
                    }
            } else {
                Circle()
                    .fill(RoomDropTheme.groupedFill)
                    .overlay {
                        Image(systemName: "person.fill")
                            .foregroundStyle(RoomDropTheme.secondaryLabel75)
                    }
            }
        }
        .frame(width: 48, height: 48)
        .clipShape(Circle())
    }

    private func fireDeliveredHaptics() {
        let first = UIImpactFeedbackGenerator(style: .heavy)
        first.prepare()
        first.impactOccurred()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
        }
    }

    private func presentRatingSheetFromHandoff() async {
        guard let oid = orderId, !oid.isEmpty, oid != "preview" else { return }
        await MainActor.run { ratingPresentationBusy = true }
        guard let payload = await customerRatingRouter.makeHistoryRatingPayload(orderId: oid) else {
            await MainActor.run { ratingPresentationBusy = false }
            return
        }
        await MainActor.run { dismiss() }
        try? await Task.sleep(nanoseconds: 450_000_000)
        await MainActor.run {
            customerRatingRouter.pendingPayload = payload
            ratingPresentationBusy = false
        }
    }

    private func loadRunnerPreviewIfNeeded() {
        guard let orderId, !orderId.isEmpty, orderId != "preview" else { return }
        guard let cid = orderAssignedCourierId, !cid.isEmpty else {
            runnerFirstName = nil
            runnerSelfieUrl = nil
            handoffRunnerSelfieImage = nil
            handoffRunnerSelfieImageURLKey = ""
            runnerPreviewLoading = false
            return
        }
        runnerPreviewFetchToken += 1
        let token = runnerPreviewFetchToken
        runnerPreviewLoading = true
        Task {
            do {
                let p = try await RoomDropFunctionsService.getOrderRunnerPreview(orderId: orderId)
                await MainActor.run {
                    guard token == runnerPreviewFetchToken else { return }
                    runnerFirstName = p.firstName
                    runnerSelfieUrl = p.selfieUrl
                    runnerPreviewLoading = false
                }
                await prefetchHandoffRunnerSelfieIfNeeded(urlString: p.selfieUrl)
            } catch {
                await MainActor.run {
                    guard token == runnerPreviewFetchToken else { return }
                    runnerFirstName = "Runner"
                    runnerSelfieUrl = nil
                    handoffRunnerSelfieImage = nil
                    handoffRunnerSelfieImageURLKey = ""
                    runnerPreviewLoading = false
                }
            }
        }
    }

    private func prefetchHandoffRunnerSelfieIfNeeded(urlString: String?) async {
        let trimmed = urlString?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmed.isEmpty, let url = URL(string: trimmed) else {
            await MainActor.run {
                handoffRunnerSelfieImage = nil
                handoffRunnerSelfieImageURLKey = ""
            }
            return
        }
        if handoffRunnerSelfieImageURLKey == trimmed, handoffRunnerSelfieImage != nil { return }
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard let http = response as? HTTPURLResponse, (200 ... 299).contains(http.statusCode), !data.isEmpty else { return }
            guard let img = UIImage(data: data) else { return }
            await MainActor.run {
                handoffRunnerSelfieImageURLKey = trimmed
                handoffRunnerSelfieImage = img
            }
        } catch {
        }
    }

    private func attachOrderListener() {
        detachOrderListener()
        guard let orderId, !orderId.isEmpty, orderId != "preview" else { return }
        guard let uid = Auth.auth().currentUser?.uid, !uid.isEmpty else { return }
        let ref = Firestore.firestore()
            .collection("users")
            .document(uid)
            .collection("orders")
            .document(orderId)
        orderListener = ref.addSnapshotListener { snap, _ in
            Task { @MainActor in
                guard let data = snap?.data() else { return }
                let previousStatus = orderStatus
                let newCourierId = data["assignedCourierId"] as? String
                if let cid = newCourierId, !cid.isEmpty {
                    if runnerAssignedLocalDate == nil { runnerAssignedLocalDate = Date() }
                } else {
                    runnerAssignedLocalDate = nil
                }
                orderAssignedCourierId = newCourierId
                let newStatus = (data["status"] as? String) ?? ""
                orderStatus = newStatus
                dropDeliveryPreference = (data["dropDeliveryPreference"] as? String) ?? "leave_at_door"
                runnerArrivedFlag = (data["runnerArrived"] as? Bool) == true
                let photo = (data["deliveryPhotoUrl"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                hasDeliveryPhoto = !photo.isEmpty
                if let ts = data["runnerArrivedAt"] as? Timestamp {
                    runnerArrivedAtMs = ts.dateValue().timeIntervalSince1970 * 1000
                } else if let n = data["runnerArrivedAt"] as? NSNumber {
                    runnerArrivedAtMs = n.doubleValue
                } else if let d = data["runnerArrivedAt"] as? Double {
                    runnerArrivedAtMs = d
                } else {
                    runnerArrivedAtMs = nil
                }

                tipWindowStatus = (data["tipWindowStatus"] as? String) ?? ""
                if let tc = data["tipAmountCents"] as? Int {
                    tipAmountCents = tc
                } else if let tn = data["tipAmountCents"] as? NSNumber {
                    tipAmountCents = tn.intValue
                } else {
                    tipAmountCents = 0
                }

                if newStatus == "delivered", previousStatus != "delivered" {
                    fireDeliveredHaptics()
                }
                loadRunnerPreviewIfNeeded()
                syncRunnerLocationObserver()
                if orderStatus == "canceled" {
                    onOrderCanceled?()
                    dismiss()
                }
            }
        }
        syncRunnerLocationObserver()
    }

    private func detachOrderListener() {
        orderListener?.remove()
        orderListener = nil
    }

    private func attachHandoffMessagesProbe() {
        guard let orderId, !orderId.isEmpty, orderId != "preview" else { return }
        detachHandoffMessagesProbe()
        let attachTimeMs = Date().timeIntervalSince1970 * 1000
        let myUid = Auth.auth().currentUser?.uid ?? ""
        let ref = Database.database()
            .reference()
            .child("orderChats/\(orderId)/messages")
        handoffMessagesProbeRef = ref
        var settled = false
        let handle = ref.queryLimited(toLast: 10).observe(.value) { [self] snapshot in
            Task { @MainActor in
                var hasTranscript = false
                var hasNewFromRunner = false
                for child in snapshot.children {
                    guard let snap = child as? DataSnapshot,
                          let dict = snap.value as? [String: Any],
                          let senderUid = dict["senderUid"] as? String
                    else { continue }
                    hasTranscript = true
                    guard settled,
                          senderUid != myUid,
                          let ts = dict["createdAt"] as? Double,
                          ts > attachTimeMs
                    else { continue }
                    hasNewFromRunner = true
                }
                handoffChatHasTranscript = hasTranscript
                if hasNewFromRunner { handoffUnreadFromRunner = true }
                if !settled { settled = true }
            }
        }
        handoffMessagesProbeHandle = handle
    }

    private func detachHandoffMessagesProbe() {
        if let ref = handoffMessagesProbeRef, let handle = handoffMessagesProbeHandle {
            ref.removeObserver(withHandle: handle)
        }
        handoffMessagesProbeRef = nil
        handoffMessagesProbeHandle = nil
    }

    private func syncRunnerLocationObserver() {
        detachRunnerLocationObserver()
        guard shouldListenForRunnerLocation, let orderId, !orderId.isEmpty, orderId != "preview" else {
            runnerCoordinate = nil
            didFitHandoffMapToRunnerAndDropoff = false
            mapPosition = .region(pinRegion)
            return
        }

        let ref = Database.database().reference(withPath: "courierOrderLocations/\(orderId)/location")
        runnerLocationHandle = ref.observe(.value) { snap in
            Task { @MainActor in
                guard let raw = snap.value else {
                    runnerCoordinate = nil
                    didFitHandoffMapToRunnerAndDropoff = false
                    mapPosition = .region(pinRegion)
                    return
                }
                let lat: Double?
                let lng: Double?
                if let d = raw as? [String: Any] {
                    lat = (d["lat"] as? Double) ?? (d["lat"] as? NSNumber)?.doubleValue
                    lng = (d["lng"] as? Double) ?? (d["lng"] as? NSNumber)?.doubleValue
                } else {
                    lat = nil
                    lng = nil
                }
                guard let lat, let lng else {
                    runnerCoordinate = nil
                    didFitHandoffMapToRunnerAndDropoff = false
                    mapPosition = .region(pinRegion)
                    return
                }
                runnerCoordinate = CLLocationCoordinate2D(latitude: lat, longitude: lng)
                updateMapPositionForRunnerAndDropOffIfNeeded()
            }
        }
    }

    private func detachRunnerLocationObserver() {
        guard let handle = runnerLocationHandle else { return }
        if let oid = orderId, !oid.isEmpty {
            Database.database().reference(withPath: "courierOrderLocations/\(oid)/location")
                .removeObserver(withHandle: handle)
        }
        runnerLocationHandle = nil
    }

    private func updateMapPositionForRunnerAndDropOffIfNeeded() {
        guard let runner = runnerCoordinate else {
            didFitHandoffMapToRunnerAndDropoff = false
            mapPosition = .region(pinRegion)
            return
        }
        guard !didFitHandoffMapToRunnerAndDropoff else { return }
        didFitHandoffMapToRunnerAndDropoff = true
        let region = Self.regionCovering(coordinates: [pinCoordinate, runner])
        withAnimation(.easeInOut(duration: 0.45)) {
            mapPosition = .region(region)
        }
    }

    private static func regionCovering(coordinates: [CLLocationCoordinate2D]) -> MKCoordinateRegion {
        guard let first = coordinates.first else {
            return MKCoordinateRegion(
                center: RoomDropResidenceMapLocations.defaultCampusCenter,
                span: RoomDropResidenceMapLocations.defaultSpan
            )
        }
        var minLat = first.latitude
        var maxLat = first.latitude
        var minLon = first.longitude
        var maxLon = first.longitude
        for c in coordinates.dropFirst() {
            minLat = min(minLat, c.latitude)
            maxLat = max(maxLat, c.latitude)
            minLon = min(minLon, c.longitude)
            maxLon = max(maxLon, c.longitude)
        }
        let center = CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2)
        let latDelta = max((maxLat - minLat) * 1.45, 0.0022)
        let lonDelta = max((maxLon - minLon) * 1.45, 0.0022)
        return MKCoordinateRegion(center: center, span: MKCoordinateSpan(latitudeDelta: latDelta, longitudeDelta: lonDelta))
    }

    private func loadHandoffRecentDrops() async {
        await MainActor.run { handoffRecentDropsLoading = true }
        defer { Task { @MainActor in handoffRecentDropsLoading = false } }
        guard let uid = Auth.auth().currentUser?.uid, !uid.isEmpty else {
            await MainActor.run { handoffRecentRows = [] }
            return
        }
        do {
            let snapshot = try await Firestore.firestore()
                .collection("users")
                .document(uid)
                .collection("orders")
                .order(by: "updatedAt", descending: true)
                .limit(to: 24)
                .getDocuments()

            var built: [HandoffRecentDropRow] = []
            for doc in snapshot.documents {
                let data = doc.data()
                let status = (data["status"] as? String) ?? ""
                guard status == "delivered" || status == "canceled" else { continue }
                if let cur = orderId, !cur.isEmpty, cur != "preview", doc.documentID == cur { continue }

                let updated =
                    Self.handoffDateFromFirestore(data["updatedAt"])
                    ?? Self.handoffDateFromFirestore(data["createdAt"])
                    ?? Date()
                let merchant = (data["merchantName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let building = (data["dropBuildingLabel"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)

                let title: String
                if let b = building, !b.isEmpty {
                    title = b
                } else if let m = merchant, !m.isEmpty {
                    title = m
                } else {
                    title = "Delivery"
                }
                let statusLabel = status == "canceled" ? "Canceled" : "Delivered"
                let detail = "\(statusLabel) · \(updated.formatted(date: .abbreviated, time: .omitted))"
                built.append(HandoffRecentDropRow(id: doc.documentID, title: title, detail: detail))
                if built.count >= 5 { break }
            }
            await MainActor.run { handoffRecentRows = built }
        } catch {
            await MainActor.run { handoffRecentRows = [] }
        }
    }

    private static func handoffDateFromFirestore(_ value: Any?) -> Date? {
        if let ts = value as? Timestamp {
            return ts.dateValue()
        }
        if let ms = value as? Double {
            return Date(timeIntervalSince1970: ms / 1000)
        }
        if let num = value as? NSNumber {
            return Date(timeIntervalSince1970: num.doubleValue / 1000)
        }
        return nil
    }

    private func performCancelOrder() async {
        guard canCancelOrder, let orderId, !orderId.isEmpty, orderId != "preview" else { return }
        cancelInFlight = true
        defer { cancelInFlight = false }
        do {
            try await RoomDropFunctionsService.updateOrderStatusManual(orderId: orderId, nextStatus: "canceled")
            onOrderCanceled?()
            dismiss()
        } catch {
            await MainActor.run {
                cancelError = error.localizedDescription
            }
        }
    }
}

private struct HandoffRecentDropRow: Identifiable {
    let id: String
    let title: String
    let detail: String
}

private struct HandoffOrderDetailSheetItem: Identifiable, Hashable {
    let id: String
}

private struct HandoffScrollTopEdgeEffectModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.scrollEdgeEffectStyle(.automatic, for: .top)
        } else {
            content
        }
    }
}

struct HandoffGlassChromeModifier: ViewModifier {
    var cornerRadius: CGFloat = 16

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else {
            content.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
    }
}

private struct DropConfirmationProgressRow: View {
    var phase: Int

    private var clampedPhase: Int { min(max(phase, 0), 2) }

    private let trackConnector = Color(red: 194 / 255, green: 194 / 255, blue: 194 / 255)
    private let dotDiameter: CGFloat = 30
    private let iconPointSize: CGFloat = 14

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 0) {
                stepDot(index: 0, symbol: "bag.fill")
                connector(fromStep: 0)
                stepDot(index: 1, symbol: "figure.walk")
                connector(fromStep: 1)
                stepDot(index: 2, symbol: "checkmark.circle.fill")
            }
            .frame(maxWidth: .infinity)

            HStack(spacing: 0) {
                Text("Finding runner")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Color.black.opacity(0.78))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("Handoff in progress")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Color.black.opacity(0.78))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, alignment: .center)
                Text("Delivered")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Color.black.opacity(0.78))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func stepDot(index i: Int, symbol: String) -> some View {
        let reached = clampedPhase >= i
        return ZStack {
            Circle()
                .fill(reached ? RoomDropTheme.cta : RoomDropTheme.groupedFill)
                .frame(width: dotDiameter, height: dotDiameter)
            Image(systemName: symbol)
                .font(.system(size: iconPointSize, weight: .semibold))
                .foregroundStyle(reached ? Color.white : RoomDropTheme.cta)
        }
        .frame(width: dotDiameter, height: dotDiameter)
        .accessibilityLabel(dotAccessibilityLabel(index: i))
    }

    private func connector(fromStep: Int) -> some View {
        let progressedPast = clampedPhase > fromStep
        return Capsule()
            .fill(progressedPast ? RoomDropTheme.cta : trackConnector)
            .frame(height: 4)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 2)
    }

    private func dotAccessibilityLabel(index i: Int) -> String {
        switch i {
        case 0: return "Finding runner"
        case 1: return "Handoff in progress"
        default: return "Delivered"
        }
    }
}

private struct RunnerMapPin: View {
    let selfieUrl: String?
    var cachedImage: UIImage?
    private let size: CGFloat = 42

    var body: some View {
        Group {
            if let img = cachedImage {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
            } else if let urlStr = selfieUrl, let url = URL(string: urlStr) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    default:
                        Color.gray.opacity(0.3)
                    }
                }
            } else {
                Image(systemName: "person.fill")
                    .resizable()
                    .scaledToFit()
                    .padding(8)
                    .foregroundStyle(.white)
                    .background(Color.blue)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(.white, lineWidth: 3))
        .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
    }
}

extension DropOrderConfirmationSheet {
    private func fetchAroundCampus() async {
        let cid = campusId?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !cid.isEmpty else {
            await MainActor.run { aroundCampusItems = [] }
            return
        }
        do {
            let snap = try await Firestore.firestore()
                .collection("campuses").document(cid)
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
        }
    }
}
