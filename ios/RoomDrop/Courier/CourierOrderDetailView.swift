import SwiftUI
import FirebaseAuth
import FirebaseDatabase
import FirebaseFunctions
import FirebaseStorage
import MapKit
import UIKit

struct CourierOrderDetailView: View {
    let orderId: String
    var isModal: Bool = false

    @EnvironmentObject private var courierOrdersStore: CourierOrdersStore
    @EnvironmentObject private var courierCapability: CourierCapability
    @StateObject private var liveLocation: CourierOrderLiveLocationController
    @Environment(\.dismiss) private var dismiss

    @State private var loading = true
    @State private var errorMessage: String?
    @State private var orderPayload: [String: Any] = [:]
    @State private var rawMessages: [[String: Any]] = []
    @State private var mode: String = ""
    @State private var actionBusy = false
    @State private var pickedDeliveryImage: UIImage?
    @State private var uploadBusy = false
    @State private var showChatSheet = false
    @State private var showCameraSheet = false
    @State private var showCancelPush = false
    @State private var hasUnreadFromCustomer = false
    @State private var customerChatListenRef: DatabaseReference?
    @State private var customerChatListenHandle: DatabaseHandle?
    @State private var mapPosition: MapCameraPosition = .region(
        MKCoordinateRegion(center: RoomDropResidenceMapLocations.defaultCampusCenter, span: RoomDropResidenceMapLocations.defaultSpan)
    )
    @State private var showMissedOrderAlert = false

    @State private var showHandToMePhotoConfirmAlert = false
    @State private var arrivedAtForHandToMe: Date?
    @State private var handToMeReminderTask: Task<Void, Never>?
    @State private var didSendHandToMeReminder = false

    init(orderId: String, isModal: Bool = false) {
        self.orderId = orderId
        self.isModal = isModal
        _liveLocation = StateObject(wrappedValue: CourierOrderLiveLocationController(orderId: orderId))
    }

    private var status: String {
        orderPayload["status"] as? String ?? ""
    }

    private var dropDeliveryPreferenceRaw: String {
        (orderPayload["dropDeliveryPreference"] as? String) ?? "leave_at_door"
    }

    private var customerDropOffPreferenceLine: String {
        dropDeliveryPreferenceRaw == "hand_to_me"
            ? "Customer preference: Hand it to me"
            : "Customer preference: Leave at door"
    }

    private var handToMeWaitDeadline: Date? {
        guard dropDeliveryPreferenceRaw == "hand_to_me" else { return nil }
        guard status == "delivering", canManageDelivery else { return nil }
        let arrivedAt = arrivedAtForHandToMe ?? runnerArrivedDateFromOrderPayload
        guard let arrivedAt else { return nil }
        return arrivedAt.addingTimeInterval(60)
    }

    private var runnerArrivedDateFromOrderPayload: Date? {
        if let ts = orderPayload["runnerArrivedAt"] as? Double {
            return Date(timeIntervalSince1970: ts / 1000)
        }
        if let ms = millisFromOrderPayload("runnerArrivedAt") {
            return Date(timeIntervalSince1970: ms / 1000)
        }
        return nil
    }

    private var runnerArrivedFlagFromOrderPayload: Bool {
        (orderPayload["runnerArrived"] as? Bool) == true
    }

    private var canManageDelivery: Bool {
        mode == "assigned" || mode == "admin"
    }

    private var shouldBroadcastCourierLocation: Bool {
        guard mode == "assigned" else { return false }
        switch status {
        case "delivered", "canceled":
            return false
        default:
            return true
        }
    }

    private var isTakenByOther: Bool {
        mode == "taken"
    }

    private var hasAnotherActiveRunBlockingAccept: Bool {
        !courierOrdersStore.active.isEmpty && !courierOrdersStore.active.contains(where: { $0.id == orderId })
    }

    private var showCourierFullDetail: Bool {
        mode == "assigned" || mode == "admin"
    }

    private var showRunnerCancelInToolbar: Bool {
        guard canManageDelivery else { return false }
        guard status != "delivered", status != "canceled" else { return false }
        return status != "delivering"
    }

    private var dropOffCoordinate: CLLocationCoordinate2D {
        RoomDropResidenceMapLocations.coordinate(
            campusId: orderPayload["campusId"] as? String,
            buildingKey: orderPayload["dropBuildingId"] as? String ?? ""
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                heroMap

                VStack(alignment: .leading, spacing: 20) {
                    if loading {
                        courierOrderDetailSkeleton
                    } else if let errorMessage {
                        Text(errorMessage)
                            .font(.subheadline)
                            .foregroundStyle(.red)
                    } else if showCourierFullDetail {
                        courierFullDetailContent
                    } else {
                        courierPreAcceptContent
                    }
                }
                .padding(.horizontal, RoomDropTheme.screenEdgePadding)
                .padding(.top, 20)
                .padding(.bottom, RoomDropTheme.tabBarScrollBottomExtra + 44)
            }
        }
        .background(RoomDropTheme.background)
        .tint(RoomDropTheme.cta)
        .roomDropTabRootScrollStyle()
        .modifier(RunnerDeliveryScrollTopEdgeEffectModifier(enabled: isModal))
        .ignoresSafeArea(edges: isModal ? .top : [])
        .refreshable {
            await loadDetail()
        }
        .navigationTitle("Delivery")
        .navigationBarTitleDisplayMode(.inline)
        .liquidGlassNavigationBarChrome()
        .toolbar {
            if isModal {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(RoomDropTheme.cta)
                    }
                    .accessibilityLabel("Close")
                }
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                Link(destination: RoomDropSupportRouter.supportPhoneTelURL) {
                    Image(systemName: "exclamationmark.bubble")
                        .font(.body.weight(.semibold))
                }
                .accessibilityLabel("Call support at \(RoomDropSupportRouter.supportPhoneDisplay)")
            }

            if #available(iOS 26.0, *) {
                ToolbarSpacer(.fixed)
            }

            if showRunnerCancelInToolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("Cancel") {
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        showCancelPush = true
                    }
                }
            }
        }
        .task(id: orderId) {
            await loadDetail()
            await courierOrdersStore.refresh()
        }
        .onAppear {
            liveLocation.updateTracking(shouldTrack: shouldBroadcastCourierLocation)
            attachCustomerChatListener()
        }
        .onDisappear {
            liveLocation.updateTracking(shouldTrack: false)
            handToMeReminderTask?.cancel()
            detachCustomerChatListener()
        }
        .onChange(of: showChatSheet) { _, open in
            if open { hasUnreadFromCustomer = false }
        }
        .onChange(of: status) { _, newStatus in
            liveLocation.updateTracking(shouldTrack: shouldBroadcastCourierLocation)
            if newStatus == "delivering" {
                if showCancelPush { showCancelPush = false }
            }
            if newStatus == "delivered" || newStatus == "canceled" {
                handToMeReminderTask?.cancel()
            }
        }
        .onChange(of: mode) { _, _ in
            liveLocation.updateTracking(shouldTrack: shouldBroadcastCourierLocation)
        }
        .sheet(isPresented: $showChatSheet) {
            NavigationStack {
                OrderChatSheet(orderId: orderId, recipientName: customerFirstNameForReminder)
            }
            .liquidGlassNavigationBarChrome()
        }
        .sheet(isPresented: $showCameraSheet) {
            NavigationStack {
                RoomDropDeliveryPhotoCaptureView(
                    onPhoto: { img in
                        showCameraSheet = false
                        pickedDeliveryImage = img
                    },
                    onDismiss: {
                        showCameraSheet = false
                    }
                )
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.hidden)
            .interactiveDismissDisabled()
        }
        .sheet(isPresented: $showCancelPush) {
            NavigationStack {
                RunnerCancelOrderView(
                    orderId: orderId,
                    courierDocId: courierCapability.effectiveCourierDocIdForStripe ?? Auth.auth().currentUser?.uid ?? "",
                    onCanceled: {
                        Task {
                            await courierOrdersStore.refresh()
                            await loadDetail()
                        }
                    }
                )
            }
            .liquidGlassNavigationBarChrome()
        }
        .onChange(of: pickedDeliveryImage) { _, img in
            guard let img else { return }
            Task {
                await uploadDeliveryPhoto(img)
                await MainActor.run { pickedDeliveryImage = nil }
            }
        }
        .alert("You didn’t get this order", isPresented: $showMissedOrderAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Another runner claimed this drop first. Pull to refresh to see the latest status.")
        }
        .alert("Confirm handoff", isPresented: $showHandToMePhotoConfirmAlert) {
            Button("Yes, handed off") {
                openDeliveryCameraIfAvailable()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Did you hand the order to \(customerFirstNameForReminderDisplay)?")
        }
    }

    private var heroMap: some View {
        Map(position: $mapPosition) {
            Marker("Drop-off", coordinate: dropOffCoordinate)
                .tint(RoomDropTheme.cta)
            UserAnnotation()
        }
        .mapStyle(.standard)
        .frame(height: 340)
        .frame(maxWidth: .infinity)
    }

    private var courierPreAcceptContent: some View {
        VStack(alignment: .leading, spacing: 20) {
            preAcceptDropOffCard
            if hasAnotherActiveRunBlockingAccept {
                Text("Finish your current drop before accepting another.")
                    .font(.subheadline)
                    .foregroundStyle(RoomDropTheme.secondaryLabel75)
                    .fixedSize(horizontal: false, vertical: true)
            }
            acceptPillButton
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var preAcceptDropOffCard: some View {
        let building = (orderPayload["dropBuildingLabel"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let hasBuilding = !building.isEmpty

        return VStack(alignment: .leading, spacing: 8) {
            Text("Deliver to")
                .font(.caption.weight(.semibold))
                .foregroundStyle(RoomDropTheme.secondaryLabel75)
            if hasBuilding {
                Text(building)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(RoomDropTheme.primaryLabel)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("When we have order details, the building will show here.")
                    .font(.subheadline)
                    .foregroundStyle(RoomDropTheme.secondaryLabel75)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("Room or apartment number appears after you accept.")
                .font(.caption)
                .foregroundStyle(RoomDropTheme.secondaryLabel75)
                .fixedSize(horizontal: false, vertical: true)

            Text(customerDropOffPreferenceLine)
                .font(.caption)
                .foregroundStyle(RoomDropTheme.secondaryLabel75)
                .padding(.top, 6)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(RoomDropTheme.groupedFill)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var courierOrderDetailSkeleton: some View {
        VStack(alignment: .leading, spacing: 20) {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(RoomDropTheme.groupedFill)
                .frame(height: 100)
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(RoomDropTheme.groupedFill)
                .frame(height: 54)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var formattedArrivalETAForCourier: String? {
        if let fromSms = arrivalWindowFromParsedSMS {
            return Self.prettyArrivalETA(fromSms)
        }
        if let raw = orderPayload["etaText"] as? String, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return Self.prettyArrivalETA(raw)
        }
        return nil
    }

    private var arrivalWindowFromParsedSMS: String? {
        for msg in rawMessages {
            let inner = msg["data"] as? [String: Any]
            let text = inner?["body"] as? String ?? msg["body"] as? String ?? ""
            guard !text.isEmpty else { continue }
            let parsed = DeliverySMSParser.parse(text)
            if let w = parsed.arrivalWindow, !w.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return w.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return nil
    }

    private static func prettyArrivalETA(_ raw: String) -> String {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return raw }
        if t.count <= 80 { return t }
        return String(t.prefix(77)) + "…"
    }

    private static let interceptedDeliveryWindowSeconds: TimeInterval = 600

    private func millisFromOrderPayload(_ key: String) -> Double? {
        if let d = orderPayload[key] as? Double { return d }
        if let i = orderPayload[key] as? Int { return Double(i) }
        if let n = orderPayload[key] as? NSNumber { return n.doubleValue }
        return nil
    }

    private var interceptedDeliveryDeadline: Date? {
        guard status == "delivering", canManageDelivery else { return nil }
        let ms = millisFromOrderPayload("deliveringStartedAt") ?? millisFromOrderPayload("updatedAt")
        guard let ms else { return nil }
        return Date(timeIntervalSince1970: ms / 1000 + Self.interceptedDeliveryWindowSeconds)
    }

    @ViewBuilder
    private var interceptedDeliveryCountdownBanner: some View {
        if let deadline = interceptedDeliveryDeadline {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let remaining = max(0, deadline.timeIntervalSince(context.date))
                let totalSeconds = Int(remaining.rounded(.down))
                let mm = totalSeconds / 60
                let ss = totalSeconds % 60
                let urgent = remaining <= 120 && remaining > 0
                let overdue = remaining <= 0

                VStack(alignment: .leading, spacing: 6) {
                    Text("Time to deliver")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(RoomDropTheme.secondaryLabel75)
                    Text(String(format: "%d:%02d", mm, ss))
                        .font(.title2.monospacedDigit().weight(.bold))
                        .foregroundStyle(overdue ? Color.red : (urgent ? Color.orange : RoomDropTheme.primaryLabel))
                    Text("From when you tapped Intercepted drop — add a door photo to finish.")
                        .font(.caption)
                        .foregroundStyle(RoomDropTheme.secondaryLabel75)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(RoomDropTheme.groupedFill)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .accessibilityElement(children: .combine)
                .accessibilityLabel(
                    overdue
                        ? "Delivery window ended; add a door photo to finish."
                        : "Time left to deliver, \(mm) minutes \(ss) seconds."
                )
            }
        }
    }

    @ViewBuilder
    private var courierFullDetailContent: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                if let arrival = formattedArrivalETAForCourier, !arrival.isEmpty {
                    Text("Meet the driver")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(RoomDropTheme.secondaryLabel75)
                    Text(arrival)
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(RoomDropTheme.primaryLabel)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(titleText)
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(RoomDropTheme.primaryLabel)
                }
                Text(importantRunnerStatusLine)
                    .font(.subheadline)
                    .foregroundStyle(RoomDropTheme.secondaryLabel75)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            dropOffDetailSection

            customerDropOffPreferencePanel

            interceptedDeliveryCountdownBanner

            handToMeHandoffWaitBanner

            detailBlock(title: "Merchant", text: orderPayload["merchantName"] as? String)
            if let url = orderPayload["trackingUrl"] as? String, let trackingURL = URL(string: url) {
                Link("Open tracking link", destination: trackingURL)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(RoomDropTheme.cta)
            }

            if let photo = orderPayload["deliveryPhotoUrl"] as? String, !photo.isEmpty {
                Text("Delivery photo on file")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(RoomDropTheme.primaryLabel)
                AsyncImage(url: URL(string: photo)) { phase in
                    switch phase {
                    case .success(let img):
                        img.resizable().scaledToFit()
                    default:
                        RoomDropTheme.secondaryLabel75.opacity(0.3).frame(height: 120)
                    }
                }
                .frame(maxHeight: 220)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }

            if showDeliveryPhotoCamera {
                deliveryPhotoButtonBlock
            }

            if showInterceptedPill {
                Button {
                    Task { await markInterceptedDrop() }
                } label: {
                    HStack(spacing: 10) {
                        if actionBusy {
                            RoomDropSplashSpinner(palette: .onCTA, diameter: 22)
                        }
                        Text(actionBusy ? "Updating…" : "Intercepted drop")
                            .font(.body.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                }
                .buttonStyle(.glassProminent)
                .tint(RoomDropTheme.cta)
                .disabled(actionBusy)
            }

            if showCustomerChatEntry {
                Button {
                    prepareAndOpenChat()
                } label: {
                    HStack(spacing: 10) {
                        Text("Message customer")
                            .font(.body.weight(.semibold))
                        if hasUnreadFromCustomer {
                            Circle()
                                .fill(RoomDropTheme.cta)
                                .frame(width: 8, height: 8)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                }
                .buttonStyle(.glass)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var dropOffDetailSection: some View {
        let building = (orderPayload["dropBuildingLabel"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let roomRaw = (orderPayload["room"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let hasBuilding = !building.isEmpty
        let hasRoom = !roomRaw.isEmpty
        let roomRedundant = hasBuilding && hasRoom && building.localizedCaseInsensitiveContains(roomRaw)

        if hasBuilding || (hasRoom && !roomRedundant) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Drop-off")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(RoomDropTheme.secondaryLabel75)
                if hasBuilding {
                    Text(building)
                        .font(.body)
                        .foregroundStyle(RoomDropTheme.primaryLabel)
                }
                if hasRoom && !roomRedundant {
                    Text("Room \(roomRaw)")
                        .font(.body)
                        .foregroundStyle(RoomDropTheme.primaryLabel)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var acceptPillButton: some View {
        Button {
            Task { await accept() }
        } label: {
            HStack(spacing: 10) {
                if actionBusy {
                    RoomDropSplashSpinner(palette: .onCTA, diameter: 22)
                }
                Text("Accept")
                    .font(.body.weight(.semibold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
        }
        .buttonStyle(.glassProminent)
        .tint(RoomDropTheme.cta)
        .disabled(isTakenByOther || actionBusy || loading || hasAnotherActiveRunBlockingAccept)
        .opacity((isTakenByOther || hasAnotherActiveRunBlockingAccept) ? 0.55 : 1)
        .accessibilityLabel(
            isTakenByOther
                ? "Accept unavailable, order claimed by another runner"
                : hasAnotherActiveRunBlockingAccept
                    ? "Accept unavailable, finish your current drop first"
                    : "Accept order"
        )
    }

    private var titleText: String {
        if let m = orderPayload["merchantName"] as? String, !m.isEmpty { return m }
        if let d = orderPayload["dropBuildingLabel"] as? String, !d.isEmpty { return d }
        return "Order"
    }

    private var importantRunnerStatusLine: String {
        switch status {
        case "courier_assigned":
            return "Head to the store and tap Intercepted drop once you have the order."
        case "courier_heading_to_pickup":
            return "You’re on the way to pickup. Tap Intercepted drop after pickup."
        case "picked_up":
            return "You have the order. Head to drop-off and finish with delivery photo."
        case "delivering":
            return "Finish delivery and add the delivery photo."
        case "delivered":
            return "Delivered."
        case "canceled":
            return "Canceled."
        default:
            return status.replacingOccurrences(of: "_", with: " ")
        }
    }

    @ViewBuilder
    private func detailBlock(title: String, text: String?) -> some View {
        if let t = text, !t.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(RoomDropTheme.secondaryLabel75)
                Text(t)
                    .font(.body)
                    .foregroundStyle(RoomDropTheme.primaryLabel)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var customerDropOffPreferencePanel: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(customerDropOffPreferenceLine)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(RoomDropTheme.primaryLabel)
            if dropDeliveryPreferenceRaw == "hand_to_me" {
                Text(
                    "Customer wants an in-person handoff. Tap I arrived when you’re at their spot."
                )
                .font(.caption)
                .foregroundStyle(RoomDropTheme.secondaryLabel75)
                .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("This customer is fine with a door drop-off when you arrive.")
                    .font(.caption)
                    .foregroundStyle(RoomDropTheme.secondaryLabel75)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(RoomDropTheme.groupedFill)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    @ViewBuilder
    private var handToMeHandoffWaitBanner: some View {
        if let deadline = handToMeWaitDeadline {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let remaining = max(0, deadline.timeIntervalSince(context.date))
                if remaining > 0 {
                    let totalSeconds = Int(remaining.rounded(.down))
                    let mm = totalSeconds / 60
                    let ss = totalSeconds % 60
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Hand-off wait")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(RoomDropTheme.secondaryLabel75)
                        Text(String(format: "%d:%02d", mm, ss))
                            .font(.title2.monospacedDigit().weight(.bold))
                            .foregroundStyle(RoomDropTheme.cta)
                        Text("Please wait until \(customerFirstNameForReminderDisplay) grabs the order or this countdown is done.")
                            .font(.caption)
                            .foregroundStyle(RoomDropTheme.secondaryLabel75)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(RoomDropTheme.groupedFill)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Hand-off wait complete")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(RoomDropTheme.secondaryLabel75)
                        Text("You’re good to head out. Thanks for delivering — make sure to snap a picture.")
                            .font(.caption)
                            .foregroundStyle(RoomDropTheme.secondaryLabel75)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(RoomDropTheme.groupedFill)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
        }
    }

    @ViewBuilder
    private var deliveryPhotoButtonBlock: some View {
        if dropDeliveryPreferenceRaw == "hand_to_me", status == "delivering" {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let arrivalRecorded =
                    (arrivedAtForHandToMe ?? runnerArrivedDateFromOrderPayload) != nil
                    || runnerArrivedFlagFromOrderPayload
                let remaining: TimeInterval = {
                    guard let deadline = handToMeWaitDeadline else { return 0 }
                    return max(0, deadline.timeIntervalSince(context.date))
                }()
                let blockPhoto = arrivalRecorded && remaining > 0
                VStack(spacing: 10) {
                    Button {
                        if !arrivalRecorded {
                            startHandToMeArrivalTimer()
                            return
                        }
                        if blockPhoto {
                            showHandToMePhotoConfirmAlert = true
                            return
                        }
                        openDeliveryCameraIfAvailable()
                    } label: {
                        HStack(spacing: 10) {
                            if uploadBusy {
                                RoomDropSplashSpinner(palette: .onCTA, diameter: 22)
                            }
                            Text(uploadBusy ? "Uploading…" : (arrivalRecorded ? "Add delivery photo" : "Arrived"))
                                .font(.body.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(RoomDropTheme.cta)
                    .disabled(uploadBusy)
                }
            }
        } else {
            Button {
                openDeliveryCameraIfAvailable()
            } label: {
                HStack(spacing: 10) {
                    if uploadBusy {
                        RoomDropSplashSpinner(palette: .onCTA, diameter: 22)
                    }
                    Text(uploadBusy ? "Uploading…" : "Add delivery photo")
                        .font(.body.weight(.semibold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
            }
            .buttonStyle(.glassProminent)
            .tint(RoomDropTheme.cta)
            .disabled(uploadBusy)
        }
    }

    private var showInterceptedPill: Bool {
        guard canManageDelivery else { return false }
        switch status {
        case "courier_assigned", "courier_heading_to_pickup", "picked_up":
            return true
        default:
            return false
        }
    }

    private var showDeliveryPhotoCamera: Bool {
        guard canManageDelivery else { return false }
        guard status == "delivering" else { return false }
        let photo = orderPayload["deliveryPhotoUrl"] as? String
        return photo == nil || photo?.isEmpty == true
    }

    private var showCustomerChatEntry: Bool {
        guard canManageDelivery else { return false }
        if status == "delivered" || status == "canceled" { return false }
        return true
    }

    private func markInterceptedDrop() async {
        actionBusy = true
        defer { actionBusy = false }
        do {
            try await RoomDropFunctionsService.updateOrderStatusManual(orderId: orderId, nextStatus: "delivering")
            await loadDetail()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private var customerFirstNameForReminder: String? {
        if let hint = orderPayload["customerNameHint"] as? String, !hint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return hint
        }
        if let first = orderPayload["customerFirstName"] as? String, !first.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return first
        }
        if let display = orderPayload["customerDisplayName"] as? String, !display.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return display
        }
        return nil
    }

    private var customerFirstNameForReminderDisplay: String {
        if let raw = customerFirstNameForReminder?.trimmingCharacters(in: .whitespacesAndNewlines),
           !raw.isEmpty {
            return raw.split(separator: " ").first.map(String.init) ?? "the customer"
        }
        return "the customer"
    }

    private func openDeliveryCameraIfAvailable() {
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            errorMessage = "Camera isn’t available on this device."
            return
        }
        showCameraSheet = true
    }

    private func startHandToMeArrivalTimer() {
        if arrivedAtForHandToMe == nil {
            arrivedAtForHandToMe = runnerArrivedDateFromOrderPayload ?? Date()
        }
        orderPayload["runnerArrived"] = true
        didSendHandToMeReminder = false
        handToMeReminderTask?.cancel()
        Task {
            do {
                try await RoomDropFunctionsService.markRunnerArrived(orderId: orderId)
                await loadDetail()
            } catch {
                await MainActor.run {
                    errorMessage = error.localizedDescription
                }
            }
        }
        handToMeReminderTask = Task {
            try? await Task.sleep(nanoseconds: 60_000_000_000)
            guard !Task.isCancelled else { return }
            guard !didSendHandToMeReminder else { return }
            guard status != "delivered", status != "canceled" else { return }
            let sent: Void? = try? await RoomDropFunctionsService.notifyRunnerCanHeadOut(
                orderId: orderId,
                customerFirstName: customerFirstNameForReminder
            )
            guard sent != nil else { return }
            await MainActor.run {
                didSendHandToMeReminder = true
            }
        }
    }

    private func prepareAndOpenChat() {
        hasUnreadFromCustomer = false
        showChatSheet = true
        Task {
            try? await RoomDropFunctionsService.ensureOrderChatMeta(orderId: orderId)
        }
    }

    private func attachCustomerChatListener() {
        guard !orderId.isEmpty else { return }
        let ref = Database.database()
            .reference()
            .child("orderChats/\(orderId)/messages")
        customerChatListenRef = ref
        let myUid = Auth.auth().currentUser?.uid ?? ""
        var settled = false
        let handle = ref.queryLimited(toLast: 50).observe(.childAdded) { [self] snapshot in
            Task { @MainActor in
                guard settled else { return }
                guard let dict = snapshot.value as? [String: Any],
                      let senderUid = dict["senderUid"] as? String,
                      senderUid != myUid
                else { return }
                if !showChatSheet {
                    hasUnreadFromCustomer = true
                }
            }
        }
        customerChatListenHandle = handle
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { settled = true }
    }

    private func detachCustomerChatListener() {
        if let ref = customerChatListenRef, let handle = customerChatListenHandle {
            ref.removeObserver(withHandle: handle)
        }
        customerChatListenRef = nil
        customerChatListenHandle = nil
    }

    private func syncMapCamera() async {
        await RoomDropCampusGeoCache.shared.loadIfNeeded(campusId: orderPayload["campusId"] as? String)
        let region = MKCoordinateRegion(center: dropOffCoordinate, span: RoomDropResidenceMapLocations.defaultSpan)
        mapPosition = .region(region)
    }

    private func loadDetail() async {
        loading = true
        errorMessage = nil
        do {
            let data = try await RoomDropFunctionsService.getCourierOrderDetail(orderId: orderId)
            mode = data["mode"] as? String ?? ""
            if let order = data["order"] as? [String: Any] {
                orderPayload = order
            }
            if let raw = data["rawMessages"] as? [Any] {
                rawMessages = raw.compactMap { $0 as? [String: Any] }
            } else {
                rawMessages = []
            }
            if let arrivedMs = millisFromOrderPayload("runnerArrivedAt") {
                arrivedAtForHandToMe = Date(timeIntervalSince1970: arrivedMs / 1000)
            } else if runnerArrivedFlagFromOrderPayload, arrivedAtForHandToMe == nil {
                arrivedAtForHandToMe = Date()
            } else if !runnerArrivedFlagFromOrderPayload {
                arrivedAtForHandToMe = nil
            }
            await syncMapCamera()
        } catch {
            errorMessage = friendlyCourierDetailError(error)
        }
        loading = false
    }

    private func friendlyCourierDetailError(_ error: Error) -> String {
        let ns = error as NSError
        if ns.domain == FunctionsErrorDomain, ns.code == FunctionsErrorCode.internal.rawValue {
            return "Couldn’t load this delivery. Try again, or update the app if this keeps happening."
        }
        return error.localizedDescription
    }

    private func friendlyCourierUploadError(_ error: Error) -> String {
        let ns = error as NSError
        if ns.domain == FunctionsErrorDomain, ns.code == FunctionsErrorCode.internal.rawValue {
            return "Couldn’t save the delivery photo. Try again, or update the app if this keeps happening."
        }
        return error.localizedDescription
    }

    private func accept() async {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        actionBusy = true
        defer { actionBusy = false }
        do {
            try await RoomDropFunctionsService.acceptOrderForCourier(orderId: orderId)
            async let reloadDetail: Void = loadDetail()
            async let reloadLists: Void = courierOrdersStore.refresh()
            _ = await (reloadDetail, reloadLists)
        } catch {
            if isMissedOrderBecauseSomeoneElseClaimed(error) {
                showMissedOrderAlert = true
                await loadDetail()
            } else {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func isMissedOrderBecauseSomeoneElseClaimed(_ error: Error) -> Bool {
        let ns = error as NSError
        guard ns.domain == FunctionsErrorDomain else { return false }
        if ns.code == FunctionsErrorCode.notFound.rawValue { return true }
        guard ns.code == FunctionsErrorCode.failedPrecondition.rawValue else { return false }
        let msg = ns.localizedDescription.lowercased()
        if msg.contains("already assigned") { return true }
        if msg.contains("no longer available") { return true }
        return false
    }

    private func uploadDeliveryPhoto(_ image: UIImage) async {
        guard let uid = Auth.auth().currentUser?.uid else { return }
        uploadBusy = true
        defer { uploadBusy = false }
        do {
            let ref = Storage.storage().reference().child("users/\(uid)/runner/delivery_\(orderId).jpg")
            guard let data = image.jpegData(compressionQuality: 0.85) else { return }
            let meta = StorageMetadata()
            meta.contentType = "image/jpeg"
            _ = try await ref.putDataAsync(data, metadata: meta)
            let url = try await ref.downloadURL().absoluteString
            try await RoomDropFunctionsService.setCourierDeliveryPhotoUrl(orderId: orderId, downloadUrl: url)
            await loadDetail()
        } catch {
            errorMessage = friendlyCourierUploadError(error)
        }
    }
}

private struct RunnerDeliveryScrollTopEdgeEffectModifier: ViewModifier {
    var enabled: Bool

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *), enabled {
            content.scrollEdgeEffectStyle(.automatic, for: .top)
        } else {
            content
        }
    }
}
