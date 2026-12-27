import Foundation

enum RoomDropCustomerSuccessfulDropFlag {
    private static func storageKey(uid: String) -> String {
        "roomDrop.customerHasCompletedSuccessfulDrop.\(uid)"
    }

    static func hasCompleted(uid: String) -> Bool {
        guard !uid.isEmpty else { return false }
        return UserDefaults.standard.bool(forKey: storageKey(uid: uid))
    }

    static func markCompleted(uid: String) {
        guard !uid.isEmpty else { return }
        UserDefaults.standard.set(true, forKey: storageKey(uid: uid))
    }
}
