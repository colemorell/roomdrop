import FirebaseAuth
import FirebaseFirestore
import MapKit
import SwiftUI

struct OrdersView: View {
    @EnvironmentObject private var activeDropMonitor: HomeActiveDropMonitor
    @EnvironmentObject private var customerRatingRouter: RoomDropCustomerRatingRouter
    @EnvironmentObject private var courierCapability: CourierCapability
    @EnvironmentObject private var profileCache: RoomDropProfileImageCache

    @State private var showAddressSheet = false
    @State private var pastDropDetailSelection: PastDropDetailSelection?
    @State private var addresses: [RoomDropSavedAddress] = []
    @State private var dropSession: CreateOrderSessionResult?
    @State private var showHandoffConfirmation = false
    @State private var resumingHandoff = false
    @State private var showDelayedHandoffSpinner = false
    @State private var handoffResumeSpinnerDelayTask: Task<Void, Never>?
    @State private var dropError: String?

    @State private var pastOrders: [CustomerPastOrderRow] = []
    @State private var loadingPast = true
    @Namespace private var namespace

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if let _ = activeDropMonitor.activeDrop {
                        HomeDropOffSection(
                            activeDrop: activeDropMonitor.activeDrop,
                            buildingKey: addresses.first?.buildingKey,
                            selectedAddress: addresses.first,
                            onOpenDeliveryAddress: {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                showAddressSheet = true
                            },
                            onRequestDrop: {},
                            onResumeActiveDrop: { resumeActiveDrop() },
                            handoffTransitionNamespace: namespace,
                            handoffTransitionSourceId: RoomDropHandoffCardTransition.sourceId
                        )
                        .padding(.bottom, 28)
                    }

                    if loadingPast {
                        ordersSectionTitle("Previous drops")
                        OrdersPreviousDropsSkeleton()
                    } else if !pastOrders.isEmpty {
                        ordersSectionTitle("Previous drops")

                        VStack(spacing: 12) {
                            ForEach(pastOrders) { row in
                                Button {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    pastDropDetailSelection = PastDropDetailSelection(id: row.id)
                                } label: {
                                    CustomerPastDropCard(row: row)
                                }
                                .buttonStyle(.plain)
                                .matchedTransitionSource(id: PastDropDetailTransition.sourceId(orderId: row.id), in: namespace)
                            }
                        }
                    } else if activeDropMonitor.activeDrop == nil {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("No active order")
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(RoomDropTheme.primaryLabel)
                            Text("Request a drop from the Home tab. Completed deliveries will appear here.")
                                .font(.subheadline)
                                .foregroundStyle(RoomDropTheme.secondaryLabel75)
                        }
                        .padding(.top, 4)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, RoomDropTheme.screenEdgePadding)
                .padding(.vertical, 16)
                .padding(.bottom, RoomDropTheme.tabBarScrollBottomExtra)
            }
            .roomDropTabRootScrollStyle()
            .refreshable { await loadPastOrders() }
            .navigationTitle("Drops")
            .roomDropInlineLargeNavigationTitle()
            .liquidGlassNavigationBarChrome()
            .sheet(item: $pastDropDetailSelection) { sel in
                CustomerPastDropDetailSheet(orderId: sel.id)
                    .environmentObject(customerRatingRouter)
                    .navigationTransition(.zoom(sourceID: PastDropDetailTransition.sourceId(orderId: sel.id), in: namespace))
            }
            .sheet(isPresented: $showAddressSheet) {
                DeliveryAddressSheetView()
                    .navigationTransition(.zoom(sourceID: "orders-address-sheet", in: namespace))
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
                                guard wasDelivered else { return }
                                Task { await customerRatingRouter.presentAfterHandoffIfNeeded(orderId: orderId) }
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
            .task {
                await loadAddresses()
                await loadPastOrders()
            }
            .onChange(of: showAddressSheet) { _, open in
                if !open {
                    Task { await loadAddresses() }
                }
            }
            .alert("Couldn’t open handoff", isPresented: Binding(
                get: { dropError != nil },
                set: { if !$0 { dropError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(dropError ?? "")
            }
        }
    }

    private var addressSubtitle: String? {
        guard let a = addresses.first else { return nil }
        return "\(a.buildingDisplayName) · \(a.room)"
    }

    private func ordersSectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.title3.weight(.semibold))
            .foregroundStyle(RoomDropTheme.primaryLabel)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, 10)
    }

    private func loadAddresses() async {
        do {
            let list = try await RoomDropAddressService.fetchAddresses()
            await MainActor.run { addresses = list }
        } catch {
            await MainActor.run { addresses = [] }
        }
    }

    @MainActor
    private func loadPastOrders() async {
        loadingPast = true
        defer { loadingPast = false }

        guard let uid = Auth.auth().currentUser?.uid, !uid.isEmpty else {
            pastOrders = []
            return
        }

        do {
            let snapshot = try await Firestore.firestore()
                .collection("users")
                .document(uid)
                .collection("orders")
                .order(by: "updatedAt", descending: true)
                .limit(to: 40)
                .getDocuments()

            var rows: [CustomerPastOrderRow] = []
            for doc in snapshot.documents {
                let data = doc.data()
                let status = (data["status"] as? String) ?? ""
                guard Self.isTerminalStatus(status) else { continue }

                let updated =
                    Self.dateFromFirestore(data["updatedAt"])
                    ?? Self.dateFromFirestore(data["createdAt"])
                    ?? Date()

                rows.append(
                    CustomerPastOrderRow(
                        id: doc.documentID,
                        campusId: data["campusId"] as? String,
                        dropBuildingId: data["dropBuildingId"] as? String,
                        dropBuildingLabel: data["dropBuildingLabel"] as? String,
                        merchantName: data["merchantName"] as? String,
                        etaText: data["etaText"] as? String,
                        status: status,
                        updatedAt: updated
                    )
                )
            }
            pastOrders = rows
        } catch {
            pastOrders = []
        }
    }

    private static func isTerminalStatus(_ status: String) -> Bool {
        status == "delivered" || status == "canceled"
    }

    private static func dateFromFirestore(_ value: Any?) -> Date? {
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

    private func resumeActiveDrop() {
        guard let drop = activeDropMonitor.activeDrop else { return }
        guard Auth.auth().currentUser != nil, Auth.auth().currentUser?.isAnonymous == false else {
            dropError = "Sign in with your phone number to continue."
            return
        }
        handoffResumeSpinnerDelayTask?.cancel()
        showDelayedHandoffSpinner = false
        resumingHandoff = true
        dropError = nil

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
                await MainActor.run {
                    showDelayedHandoffSpinner = false
                    resumingHandoff = false
                    handoffResumeSpinnerDelayTask = nil
                    dropSession = result
                    showHandoffConfirmation = true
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
        let snap = try await Firestore.firestore()
            .collection("orderSessions")
            .document(drop.sessionId)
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
            sessionId: drop.sessionId,
            orderId: drop.orderId,
            twilioNumberE164: twilio,
            reservedUntil: reserved
        )
    }
}

private enum PastDropDetailTransition {
    static func sourceId(orderId: String) -> String {
        "roomdrop-past-drop-\(orderId)"
    }
}

private struct PastDropDetailSelection: Identifiable {
    let id: String
}

private struct CustomerPastOrderRow: Identifiable, Equatable {
    let id: String
    let campusId: String?
    let dropBuildingId: String?
    let dropBuildingLabel: String?
    let merchantName: String?
    let etaText: String?
    let status: String
    let updatedAt: Date
}

private struct CustomerPastDropCard: View {
    let row: CustomerPastOrderRow

    private let cardCorner: CGFloat = 20
    private static let mapSpan = MKCoordinateSpan(latitudeDelta: 0.0025, longitudeDelta: 0.0025)

    @State private var mapPosition: MapCameraPosition = .region(
        MKCoordinateRegion(center: RoomDropResidenceMapLocations.defaultCampusCenter, span: CustomerPastDropCard.mapSpan)
    )

    private var mapTopClip: UnevenRoundedRectangle {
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

    private var pinCoordinate: CLLocationCoordinate2D {
        RoomDropResidenceMapLocations.coordinate(campusId: row.campusId, buildingKey: row.dropBuildingId ?? "")
    }

    private var pinRegion: MKCoordinateRegion {
        MKCoordinateRegion(center: pinCoordinate, span: Self.mapSpan)
    }

    private var headline: String {
        if row.status == "canceled" {
            return "Canceled"
        }
        if row.status == "delivered" {
            return "Delivered"
        }
        return row.status.replacingOccurrences(of: "_", with: " ").capitalized
    }

    private var detailLine: String {
        var parts: [String] = []
        if let m = row.merchantName, !m.isEmpty { parts.append(m) }
        if let d = row.dropBuildingLabel, !d.isEmpty { parts.append(d) }
        if parts.isEmpty {
            return row.updatedAt.formatted(date: .abbreviated, time: .omitted)
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(spacing: 0) {
            Map(position: $mapPosition) {
                Marker("Drop-off", coordinate: pinCoordinate)
                    .tint(RoomDropTheme.cta)
            }
            .mapStyle(.standard)
            .frame(height: 200)
            .frame(maxWidth: .infinity)
            .clipShape(mapTopClip)
            .allowsHitTesting(false)

            VStack(alignment: .leading, spacing: 14) {
                Text(headline)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(RoomDropTheme.primaryLabel)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Text(detailLine)
                    .font(.subheadline)
                    .foregroundStyle(RoomDropTheme.secondaryLabel75)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)

                Text(row.updatedAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(RoomDropTheme.cta)
                    .padding(.top, 2)
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(RoomDropTheme.cardStrokeLineWidth)
        .background(RoomDropTheme.background)
        .overlay {
            RoundedRectangle(cornerRadius: cardCorner, style: .continuous)
                .strokeBorder(RoomDropTheme.primaryLabel.opacity(0.5), lineWidth: RoomDropTheme.cardStrokeLineWidth)
        }
        .task(id: row.id) {
            await RoomDropCampusGeoCache.shared.loadIfNeeded(campusId: row.campusId)
            mapPosition = .region(pinRegion)
        }
    }
}

private struct OrdersPreviousDropsSkeleton: View {
    private let cardCorner: CGFloat = 20

    var body: some View {
        VStack(spacing: 12) {
            ForEach(0 ..< 2, id: \.self) { _ in
                VStack(spacing: 0) {
                    RoundedRectangle(cornerRadius: 0)
                        .fill(RoomDropTheme.groupedFill)
                        .frame(height: 200)
                        .clipShape(
                            UnevenRoundedRectangle(
                                cornerRadii: RectangleCornerRadii(
                                    topLeading: cardCorner,
                                    bottomLeading: 0,
                                    bottomTrailing: 0,
                                    topTrailing: cardCorner
                                ),
                                style: .continuous
                            )
                        )
                    VStack(alignment: .leading, spacing: 14) {
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(RoomDropTheme.groupedFill)
                            .frame(width: 100, height: 18)
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(RoomDropTheme.groupedFill)
                            .frame(height: 14)
                            .frame(maxWidth: .infinity)
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(RoomDropTheme.groupedFill)
                            .frame(width: 120, height: 12)
                    }
                    .padding(18)
                }
                .padding(RoomDropTheme.cardStrokeLineWidth)
                .overlay {
                    RoundedRectangle(cornerRadius: cardCorner, style: .continuous)
                        .strokeBorder(RoomDropTheme.primaryLabel.opacity(0.22), lineWidth: RoomDropTheme.cardStrokeLineWidth)
                }
            }
        }
    }
}

#Preview {
    OrdersView()
        .environmentObject(HomeActiveDropMonitor())
        .environmentObject(RoomDropCustomerRatingRouter())
}
