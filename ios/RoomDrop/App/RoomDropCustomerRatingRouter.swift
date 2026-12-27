import Combine
import SwiftUI

extension Notification.Name {
    static let roomDropOpenRunnerRating = Notification.Name("roomDropOpenRunnerRating")
}

struct CustomerRatingSheetPayload: Identifiable, Equatable {
    let id: String
    let firstName: String
    let selfieUrl: String?
    let initialStars: Int?
}

@MainActor
final class RoomDropCustomerRatingRouter: ObservableObject {
    @Published var pendingPayload: CustomerRatingSheetPayload?

    func presentAfterHandoffIfNeeded(orderId: String) async {
        do {
            let p = try await RoomDropFunctionsService.getPostDeliveryRatingPrompt(orderId: orderId)
            guard p.shouldPrompt else { return }
            pendingPayload = CustomerRatingSheetPayload(
                id: orderId,
                firstName: p.firstName,
                selfieUrl: p.selfieUrl,
                initialStars: nil
            )
        } catch {}
    }

    func presentFromNotification(orderId: String) async {
        await presentAfterHandoffIfNeeded(orderId: orderId)
    }

    func makeHistoryRatingPayload(orderId: String) async -> CustomerRatingSheetPayload? {
        do {
            let c = try await RoomDropFunctionsService.getOrderRunnerRatingContext(orderId: orderId)
            guard c.delivered, c.hasRunner else { return nil }
            return CustomerRatingSheetPayload(
                id: orderId,
                firstName: c.firstName,
                selfieUrl: c.selfieUrl,
                initialStars: c.stars
            )
        } catch {
            return nil
        }
    }

    func presentForHistoryOrder(orderId: String) async {
        if let p = await makeHistoryRatingPayload(orderId: orderId) {
            pendingPayload = p
        }
    }

    func clearPending() {
        pendingPayload = nil
    }
}
