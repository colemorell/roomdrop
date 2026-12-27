import FirebaseAuth
import FirebaseFirestore
import MapKit
import SwiftUI

struct CustomerPastDropDetailSheet: View {
    let orderId: String

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var customerRatingRouter: RoomDropCustomerRatingRouter

    @State private var loading = true
    @State private var errorMessage: String?
    @State private var orderData: [String: Any] = [:]
    @State private var ratingContext: RoomDropFunctionsService.OrderRunnerRatingContext?
    @State private var mapPosition: MapCameraPosition = .region(
        MKCoordinateRegion(center: RoomDropResidenceMapLocations.defaultCampusCenter, span: Self.mapSpan)
    )

    private static let mapSpan = MKCoordinateSpan(latitudeDelta: 0.00175, longitudeDelta: 0.00175)

    private var amountPaidLabel: String {
        if (orderData["paymentComped"] as? Bool) == true { return "Free" }
        let cents = (orderData["paymentAmountCents"] as? NSNumber)?.intValue ?? 399
        return String(format: "$%.2f", Double(cents) / 100)
    }

    private var dropBuildingLabel: String {
        (orderData["dropBuildingLabel"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    private var merchantName: String {
        (orderData["merchantName"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    private var status: String {
        (orderData["status"] as? String) ?? ""
    }

    private var buildingLine: String {
        if !dropBuildingLabel.isEmpty { return dropBuildingLabel }
        if !merchantName.isEmpty { return merchantName }
        return "—"
    }

    private var statusHeadline: String {
        switch status {
        case "canceled": return "Canceled"
        case "delivered": return "Delivered"
        default: return status.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    private var placedAt: Date? {
        Self.dateFromFirestore(orderData["createdAt"])
    }

    private var terminalAt: Date? {
        Self.dateFromFirestore(orderData["updatedAt"])
    }

    private var pinCoordinate: CLLocationCoordinate2D {
        RoomDropResidenceMapLocations.coordinate(
            campusId: orderData["campusId"] as? String,
            buildingKey: orderData["dropBuildingId"] as? String ?? ""
        )
    }

    private var pinRegion: MKCoordinateRegion {
        MKCoordinateRegion(center: pinCoordinate, span: Self.mapSpan)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                RoomDropTheme.background.ignoresSafeArea()
                if loading {
                    pastDropDetailSkeleton
                } else if let errorMessage {
                    ScrollView {
                        Text(errorMessage)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(24)
                    }
                } else {
                    ScrollView {
                        VStack(spacing: 0) {
                            Map(position: $mapPosition) {
                                Marker("Drop-off", coordinate: pinCoordinate)
                                    .tint(RoomDropTheme.cta)
                            }
                            .mapStyle(.standard)
                            .frame(height: 280)
                            .frame(maxWidth: .infinity)
                            .allowsHitTesting(false)

                            VStack(alignment: .leading, spacing: 20) {
                                Text("Drop details")
                                    .font(.title3.weight(.semibold))
                                    .foregroundStyle(RoomDropTheme.primaryLabel)

                                detailField(title: "Building", value: buildingLine)
                                detailField(title: "Status", value: statusHeadline)

                                if let placedAt {
                                    detailField(
                                        title: "Order placed",
                                        value: placedAt.formatted(date: .long, time: .shortened)
                                    )
                                }

                                if let terminalAt {
                                    detailField(
                                        title: status == "canceled" ? "Canceled" : "Fulfilled",
                                        value: terminalAt.formatted(date: .long, time: .shortened)
                                    )
                                }

                                if status == "delivered" {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("Amount paid")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(RoomDropTheme.secondaryLabel75)
                                        Text(amountPaidLabel)
                                            .font(.body.weight(.semibold))
                                            .foregroundStyle(RoomDropTheme.primaryLabel)
                                    }

                                    if let ctx = ratingContext, ctx.delivered, ctx.hasRunner {
                                        runnerCard(ctx)
                                    }
                                }

                                if let urlStr = orderData["trackingUrl"] as? String, !urlStr.isEmpty,
                                   let url = URL(string: urlStr) {
                                    Link("Open delivery tracking", destination: url)
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(RoomDropTheme.cta)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, RoomDropTheme.screenEdgePadding)
                            .padding(.top, 18)
                            .padding(.bottom, 28)
                        }
                    }
                    .contentMargins(.top, 0, for: .scrollContent)
                    .ignoresSafeArea(edges: .top)
                    .scrollIndicators(.visible)
                }
            }
            .navigationTitle("Drop")
            .navigationBarTitleDisplayMode(.inline)
            .liquidGlassNavigationBarChrome()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("", systemImage: "xmark") {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        dismiss()
                    }
                    .accessibilityLabel("Close")
                }
            }
        }
        .tint(RoomDropTheme.cta)
        .presentationDragIndicator(.visible)
        .task(id: orderId) { await loadOrder() }
        .onChange(of: customerRatingRouter.pendingPayload) { old, new in
            if new == nil, old?.id == orderId {
                Task { await reloadRunnerRatingOnly() }
            }
        }
    }

    private var pastDropDetailSkeleton: some View {
        ScrollView {
            VStack(spacing: 0) {
                RoundedRectangle(cornerRadius: 0, style: .continuous)
                    .fill(RoomDropTheme.groupedFill)
                    .frame(height: 280)
                    .frame(maxWidth: .infinity)

                VStack(alignment: .leading, spacing: 20) {
                    Text("Drop details")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(RoomDropTheme.primaryLabel)
                        .redacted(reason: .placeholder)

                    detailField(title: "Building", value: "Riverside Hall")
                        .redacted(reason: .placeholder)
                    detailField(title: "Status", value: "Delivered")
                        .redacted(reason: .placeholder)
                    detailField(title: "Order placed", value: "January 1, 2026 at 12:00 PM")
                        .redacted(reason: .placeholder)
                    detailField(title: "Fulfilled", value: "January 1, 2026 at 12:24 PM")
                        .redacted(reason: .placeholder)

                    VStack(alignment: .leading, spacing: 12) {
                        Text("Your runner")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(RoomDropTheme.secondaryLabel75)
                            .redacted(reason: .placeholder)

                        HStack(alignment: .center, spacing: 14) {
                            Circle()
                                .fill(RoomDropTheme.groupedFill)
                                .frame(width: 56, height: 56)
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Runner name")
                                Text("5 stars")
                            }
                            .font(.body.weight(.semibold))
                            .foregroundStyle(RoomDropTheme.primaryLabel)
                            .redacted(reason: .placeholder)
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoomDropTheme.groupedFill)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, RoomDropTheme.screenEdgePadding)
                .padding(.top, 18)
                .padding(.bottom, 28)
            }
        }
        .contentMargins(.top, 0, for: .scrollContent)
        .ignoresSafeArea(edges: .top)
        .scrollIndicators(.hidden)
        .allowsHitTesting(false)
    }

    private func detailField(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(RoomDropTheme.secondaryLabel75)
            Text(value)
                .font(.body)
                .foregroundStyle(RoomDropTheme.primaryLabel)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func runnerCard(_ ctx: RoomDropFunctionsService.OrderRunnerRatingContext) -> some View {
        let displayName: String = {
            let t = ctx.firstName.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? "Your runner" : t
        }()

        VStack(alignment: .leading, spacing: 12) {
            Text("Your runner")
                .font(.caption.weight(.semibold))
                .foregroundStyle(RoomDropTheme.secondaryLabel75)

            HStack(alignment: .center, spacing: 14) {
                runnerPhoto(selfieUrl: ctx.selfieUrl)
                VStack(alignment: .leading, spacing: 6) {
                    Text(displayName)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(RoomDropTheme.primaryLabel)
                    if let s = ctx.stars {
                        RunnerDisplayStarRow(rating: Double(s), starSize: 20)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    Task { await customerRatingRouter.presentForHistoryOrder(orderId: orderId) }
                } label: {
                    Text(ctx.stars != nil ? "Update" : "Rate")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(RoomDropTheme.cta)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoomDropTheme.groupedFill)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func runnerPhoto(selfieUrl: String?) -> some View {
        Group {
            if let s = selfieUrl, let url = URL(string: s) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let img):
                        img.resizable().scaledToFill()
                    default:
                        Circle().fill(RoomDropTheme.groupedFill)
                            .overlay {
                                Image(systemName: "person.fill")
                                    .foregroundStyle(RoomDropTheme.secondaryLabel75)
                            }
                    }
                }
                .frame(width: 56, height: 56)
                .clipShape(Circle())
            } else {
                Circle()
                    .fill(RoomDropTheme.groupedFill)
                    .frame(width: 56, height: 56)
                    .overlay {
                        Image(systemName: "person.fill")
                            .font(.system(size: 24))
                            .foregroundStyle(RoomDropTheme.secondaryLabel75)
                    }
            }
        }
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

    @MainActor
    private func loadOrder() async {
        loading = true
        errorMessage = nil
        defer { loading = false }
        guard let uid = Auth.auth().currentUser?.uid, !uid.isEmpty else {
            errorMessage = "Not signed in."
            return
        }
        do {
            let snap = try await Firestore.firestore()
                .collection("users")
                .document(uid)
                .collection("orders")
                .document(orderId)
                .getDocument()
            guard snap.exists, let data = snap.data() else {
                errorMessage = "This order couldn’t be found."
                return
            }
            orderData = data
            ratingContext = nil
            await RoomDropCampusGeoCache.shared.loadIfNeeded(campusId: data["campusId"] as? String)
            mapPosition = .region(pinRegion)
            if (data["status"] as? String) == "delivered" {
                do {
                    ratingContext = try await RoomDropFunctionsService.getOrderRunnerRatingContext(orderId: orderId)
                } catch {
                    ratingContext = nil
                }
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @MainActor
    private func reloadRunnerRatingOnly() async {
        guard (orderData["status"] as? String) == "delivered" else { return }
        do {
            ratingContext = try await RoomDropFunctionsService.getOrderRunnerRatingContext(orderId: orderId)
        } catch {
            ratingContext = nil
        }
    }
}
