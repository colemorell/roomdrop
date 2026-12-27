import Combine
import Foundation

@MainActor
final class RoomDropChatPresence: ObservableObject {
    static let shared = RoomDropChatPresence()

    @Published var activeOrderChatOrderId: String?
}
