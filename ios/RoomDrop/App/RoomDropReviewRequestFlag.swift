import Foundation

enum RoomDropReviewRequestFlag {
    private static func storageKey(uid: String) -> String {
        "roomDrop.appStoreReviewRequested.\(uid)"
    }

    static func hasRequested(uid: String) -> Bool {
        guard !uid.isEmpty else { return false }
        return UserDefaults.standard.bool(forKey: storageKey(uid: uid))
    }

    static func markRequested(uid: String) {
        guard !uid.isEmpty else { return }
        UserDefaults.standard.set(true, forKey: storageKey(uid: uid))
    }
}
