import ActivityKit
import SwiftUI

public struct HandoffOrderAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable, Sendable {
        public var phase: Int
        public var stepTitle: String
        public var stepSubtitle: String

        public init(phase: Int, stepTitle: String, stepSubtitle: String) {
            self.phase = phase
            self.stepTitle = stepTitle
            self.stepSubtitle = stepSubtitle
        }
    }

    public var orderId: String

    public init(orderId: String) {
        self.orderId = orderId
    }
}

public enum RoomDropBrandColors {
    public static let cta = Color(red: 225 / 255, green: 0 / 255, blue: 0 / 255)
}
