import Combine
import FirebaseFirestore
import Foundation

final class DropPlacementCooldownStore: ObservableObject {
    @Published private(set) var customerBlockedUntil: Date?
    @Published private(set) var staffBlockedUntil: Date?

    private var listener: ListenerRegistration?

    func listen(uid: String?) {
        listener?.remove()
        listener = nil
        guard let uid, !uid.isEmpty else {
            customerBlockedUntil = nil
            staffBlockedUntil = nil
            return
        }
        let ref = Firestore.firestore().collection("users").document(uid)
        listener = ref.addSnapshotListener { [weak self] snap, _ in
            guard let self else { return }
            let raw = snap?.data()?["dropPlacementCooldown"] as? [String: Any]
            DispatchQueue.main.async {
                self.customerBlockedUntil = Self.date(from: raw?["customerBlockedUntil"])
                self.staffBlockedUntil = Self.date(from: raw?["staffBlockedUntil"])
            }
        }
    }

    deinit {
        listener?.remove()
    }

    private static func date(from value: Any?) -> Date? {
        if let t = value as? Timestamp {
            return t.dateValue()
        }
        return nil
    }
}
