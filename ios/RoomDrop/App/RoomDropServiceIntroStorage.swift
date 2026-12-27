import Foundation

enum RoomDropServiceIntroStorage {
    private static func key(for uid: String) -> String { "roomDropServiceIntroSeen.\(uid)" }

    static func hasSeen(uid: String) -> Bool {
        UserDefaults.standard.bool(forKey: key(for: uid))
    }

    static func markSeen(uid: String) {
        UserDefaults.standard.set(true, forKey: key(for: uid))
    }
}
