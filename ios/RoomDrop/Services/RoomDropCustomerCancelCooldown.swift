import Foundation

enum RoomDropCustomerCancelCooldown {
    static func blockedPlacementMessage(
        customerBlockedUntil: Date?,
        staffBlockedUntil: Date?,
        from now: Date = Date(),
        skipsOrderCooldowns: Bool = false
    ) -> String? {
        if skipsOrderCooldowns { return nil }
        let custMs = customerBlockedUntil?.timeIntervalSince1970 ?? 0
        let staffMs = staffBlockedUntil?.timeIntervalSince1970 ?? 0
        let blockEnd = max(custMs, staffMs)
        let nowMs = now.timeIntervalSince1970
        guard blockEnd > nowMs else { return nil }

        let mins = max(1, Int(ceil((blockEnd - nowMs) / 60)))
        let staffActive = staffMs > nowMs
        if staffActive {
            if mins >= 120 {
                let hrs = Int(ceil(Double(mins) / 60))
                return "Drop requests are paused on your account for about \(hrs) hours. Contact support if you need help."
            }
            return "Drop requests are paused on your account for \(mins) minute\(mins == 1 ? "" : "s"). Contact support if you need help."
        }
        if mins >= 120 {
            let hrs = Int(ceil(Double(mins) / 60))
            return "You can’t place another drop for about \(hrs) hours."
        }
        return "You can’t place another drop for \(mins) minute\(mins == 1 ? "" : "s")."
    }

    static let cancelConfirmationMessage = "Are you sure you want to cancel this drop?"
}
