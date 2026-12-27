import FirebaseAuth
import FirebaseFirestore
import SwiftUI

struct CustomerOrderHistoryDetailView: View {
    let orderId: String

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var customerRatingRouter: RoomDropCustomerRatingRouter

    @State private var loading = true
    @State private var errorMessage: String?
    @State private var orderData: [String: Any] = [:]
    @State private var ratingContext: RoomDropFunctionsService.OrderRunnerRatingContext?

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

    private var buildingHeadline: String {
        if !dropBuildingLabel.isEmpty { return dropBuildingLabel }
        if !merchantName.isEmpty { return merchantName }
        return "Delivery"
    }

    private var terminalDate: Date? {
        Self.dateFromFirestore(orderData["updatedAt"])
    }

    private var statusHeadline: String {
        switch status {
        case "canceled": return "Canceled"
        case "delivered": return "Delivered"
        default: return status.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                RoomDropTheme.background.ignoresSafeArea()
                if loading {
                    ProgressView()
                        .controlSize(.large)
                        .tint(RoomDropTheme.cta)
                } else if let errorMessage {
                    ScrollView {
                        Text(errorMessage)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(24)
                    }
                    .roomDropTabRootScrollStyle()
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 20) {
                            Text(statusHeadline)
                                .font(.title2.weight(.semibold))
                                .foregroundStyle(RoomDropTheme.primaryLabel)

                            Text(buildingHeadline)
                                .font(.body)
                                .foregroundStyle(RoomDropTheme.primaryLabel)
                                .fixedSize(horizontal: false, vertical: true)

                            if let terminalDate {
                                Text(terminalDate.formatted(date: .long, time: .shortened))
                                    .font(.subheadline)
                                    .foregroundStyle(RoomDropTheme.secondaryLabel75)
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
                                    historyRunnerCard(ctx)
                                }
                            }

                            if let url = orderData["trackingUrl"] as? String, !url.isEmpty {
                                Link("Open tracking link", destination: URL(string: url) ?? URL(string: "https://roomdrop.example.com")!)
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(RoomDropTheme.cta)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, RoomDropTheme.screenEdgePadding)
                        .padding(.vertical, 16)
                    }
                    .roomDropTabRootScrollStyle()
                }
            }
            .navigationTitle("Order details")
            .navigationBarTitleDisplayMode(.inline)
            .liquidGlassNavigationBarChrome()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("", systemImage: "xmark") {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        dismiss()
                    }
                }
            }
        }
        .presentationDragIndicator(.visible)
        .task(id: orderId) { await loadOrder() }
        .onChange(of: customerRatingRouter.pendingPayload) { old, new in
            if new == nil, old?.id == orderId {
                Task { await reloadRunnerRatingOnly() }
            }
        }
    }

    @ViewBuilder
    private func historyRunnerCard(_ ctx: RoomDropFunctionsService.OrderRunnerRatingContext) -> some View {
        let displayName: String = {
            let t = ctx.firstName.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? "Your runner" : t
        }()

        VStack(alignment: .leading, spacing: 12) {
            Text("Your runner")
                .font(.caption.weight(.semibold))
                .foregroundStyle(RoomDropTheme.secondaryLabel75)

            HStack(alignment: .center, spacing: 14) {
                historyRunnerPhoto(selfieUrl: ctx.selfieUrl)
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

    private func historyRunnerPhoto(selfieUrl: String?) -> some View {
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
