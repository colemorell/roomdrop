import Foundation

extension Notification.Name {
    static let roomDropStripeConnectOnboardingReturned = Notification.Name("roomDropStripeConnectOnboardingReturned")
}

enum RoomDropStripeConnectDeepLink {
    private static let lock = NSLock()
    private static var lastKey: String?
    private static var lastTime: Date?

    static func handleIncomingURL(_ url: URL) {
        guard matches(url) else { return }
        let key = url.absoluteString
        lock.lock()
        let duplicate: Bool
        if lastKey == key, let t = lastTime, Date().timeIntervalSince(t) < 2 {
            duplicate = true
        } else {
            duplicate = false
            lastKey = key
            lastTime = Date()
        }
        lock.unlock()
        if duplicate { return }
        NotificationCenter.default.post(name: .roomDropStripeConnectOnboardingReturned, object: nil)
    }

    static func matches(_ url: URL) -> Bool {
        if url.scheme?.lowercased() == "roomdrop" {
            guard url.host?.lowercased() == "runner" else { return false }
            let path = url.path.lowercased()
            return path == "/connect/return"
                || path == "/connect/refresh"
                || path.hasSuffix("/connect/return")
                || path.hasSuffix("/connect/refresh")
        }
        if url.scheme?.lowercased() == "https", let host = url.host?.lowercased() {
            let isProd = host == "roomdrop.example.com" || host.hasSuffix(".roomdrop.example.com")
            if isProd {
                let p = url.path.lowercased()
                return p.hasSuffix("/runner/connect/return") || p.hasSuffix("/runner/connect/refresh")
            }
        }
        return false
    }
}
