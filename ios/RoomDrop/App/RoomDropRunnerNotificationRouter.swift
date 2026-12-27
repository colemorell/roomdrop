import Combine
import SwiftUI

extension Notification.Name {
    static let roomDropOpenRunnerOrder = Notification.Name("roomDropOpenRunnerOrder")
    static let roomDropOpenOrderChat = Notification.Name("roomDropOpenOrderChat")
    static let roomDropOpenInterceptedCheck = Notification.Name("roomDropOpenInterceptedCheck")
    static let roomDropQuickRequestDrop = Notification.Name("roomDropQuickRequestDrop")
    static let roomDropQuickResumeDrop = Notification.Name("roomDropQuickResumeDrop")
    static let roomDropHideTabBar = Notification.Name("roomDropHideTabBar")
    static let roomDropShowTabBar = Notification.Name("roomDropShowTabBar")
    static let roomDropOpenWhatsNewArticle = Notification.Name("roomDropOpenWhatsNewArticle")
}

struct PendingRunnerOrderSheet: Identifiable, Hashable {
    let id: String
}

@MainActor
final class RoomDropRunnerNotificationRouter: ObservableObject {
    @Published var pendingSheetOrder: PendingRunnerOrderSheet?
    @Published var pendingInterceptedCheckOrderId: String?
    @Published var pendingOrderChatOrderId: String?

    func consumePostedNotification(_ note: Notification) {
        guard let id = note.userInfo?["orderId"] as? String, !id.isEmpty else { return }
        if let type = note.userInfo?["type"] as? String, type == "intercepted_check" {
            pendingInterceptedCheckOrderId = id
            return
        }
        pendingSheetOrder = PendingRunnerOrderSheet(id: id)
    }

    func dismissSheet() {
        pendingSheetOrder = nil
    }

    func dismissInterceptedCheck() {
        pendingInterceptedCheckOrderId = nil
    }

    func dismissOrderChat() {
        pendingOrderChatOrderId = nil
    }
}

enum RoomDropPushUserInfo {
    static func newDropOrderId(from userInfo: [AnyHashable: Any]) -> String? {
        let type = userInfo["type"] as? String
        guard type == "new_drop_order" || type == "order_text_linked" else { return nil }
        guard let orderId = userInfo["orderId"] as? String, !orderId.isEmpty else { return nil }
        return orderId
    }

    static func ratingReminderOrderId(from userInfo: [AnyHashable: Any]) -> String? {
        guard (userInfo["type"] as? String) == "rate_runner" else { return nil }
        guard let orderId = userInfo["orderId"] as? String, !orderId.isEmpty else { return nil }
        return orderId
    }

    static func interceptedCheckOrderId(from userInfo: [AnyHashable: Any]) -> String? {
        guard (userInfo["type"] as? String) == "intercepted_check" else { return nil }
        guard let orderId = userInfo["orderId"] as? String, !orderId.isEmpty else { return nil }
        return orderId
    }

    static func orderChatTapOrderId(from userInfo: [AnyHashable: Any]) -> String? {
        let t = userInfo["type"] as? String
        guard t == "staff_chat" || t == "order_chat" else { return nil }
        guard let orderId = userInfo["orderId"] as? String, !orderId.isEmpty else { return nil }
        return orderId
    }

    struct EngagementAnnouncement {
        let whatsNewId: String?
    }

    static func engagementAnnouncementFromUserInfo(_ userInfo: [AnyHashable: Any]) -> EngagementAnnouncement? {
        guard (userInfo["type"] as? String) == "engagement_announcement" else { return nil }
        let wid = userInfo["whatsNewId"] as? String
        return EngagementAnnouncement(whatsNewId: wid.flatMap { $0.isEmpty ? nil : $0 })
    }
}
