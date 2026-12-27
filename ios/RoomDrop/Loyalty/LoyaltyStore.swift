import Combine
import FirebaseAuth
import FirebaseFirestore
import SwiftUI

@MainActor
final class LoyaltyStore: ObservableObject {
    static let shared = LoyaltyStore()

    @Published var points: Int = 0
    @Published var lifetimePoints: Int = 0
    @Published var vipStatus: Bool = false
    @Published var vipExpiresAt: Date? = nil
    @Published var freeOrdersAvailable: Int = 0
    @Published var isLoaded: Bool = false
    @Published var loadError: String? = nil

    private var listener: ListenerRegistration?
    private var authStateHandle: AuthStateDidChangeListenerHandle?

    private init() {
        authStateHandle = Auth.auth().addStateDidChangeListener { [weak self] _, user in
            guard let self else { return }
            Task { @MainActor in
                if let user, !user.isAnonymous {
                    self.startListening(uid: user.uid)
                } else {
                    self.stopListening()
                }
            }
        }
    }

    deinit {
        listener?.remove()
        if let handle = authStateHandle {
            Auth.auth().removeStateDidChangeListener(handle)
        }
    }

    private func startListening(uid: String) {
        listener?.remove()
        let ref = Firestore.firestore().collection("users").document(uid)
        listener = ref.addSnapshotListener { [weak self] snap, error in
            guard let self else { return }
            Task { @MainActor in
                if let error {
                    self.loadError = error.localizedDescription
                    return
                }
                guard let data = snap?.data() else {
                    self.applyLoyaltyMap([:])
                    self.isLoaded = true
                    return
                }
                guard let loyalty = data["loyalty"] as? [String: Any] else {
                    self.applyLoyaltyMap([:])
                    self.isLoaded = true
                    self.loadError = nil
                    return
                }
                self.applyLoyaltyMap(loyalty)
                self.isLoaded = true
                self.loadError = nil
            }
        }
    }

    private func stopListening() {
        listener?.remove()
        listener = nil
        points = 0
        lifetimePoints = 0
        vipStatus = false
        vipExpiresAt = nil
        freeOrdersAvailable = 0
        isLoaded = false
    }

    private func applyLoyaltyMap(_ loyalty: [String: Any]) {
        points = Self.firestoreInt(loyalty["points"])
        lifetimePoints = Self.firestoreInt(loyalty["lifetimePoints"])
        vipStatus = loyalty["vipStatus"] as? Bool ?? false
        freeOrdersAvailable = Self.firestoreInt(loyalty["freeOrdersAvailable"])

        if let expiresTs = loyalty["vipExpiresAt"] as? Timestamp {
            vipExpiresAt = expiresTs.dateValue()
        } else {
            vipExpiresAt = nil
        }
    }

    private static func firestoreInt(_ value: Any?) -> Int {
        switch value {
        case let i as Int: return i
        case let i as Int64: return Int(i)
        case let i as UInt32: return Int(i)
        case let i as UInt64: return Int(i)
        case let n as NSNumber: return n.intValue
        case let d as Double where d.isFinite: return Int(d.rounded())
        default: return 0
        }
    }

    func refresh() async {
        do {
            let status = try await RoomDropFunctionsService.getLoyaltyStatus()
            await MainActor.run {
                self.points = status.points
                self.lifetimePoints = status.lifetimePoints
                self.vipStatus = status.vipStatus
                self.vipExpiresAt = status.vipExpiresAt
                self.freeOrdersAvailable = status.freeOrdersAvailable
                self.isLoaded = true
                self.loadError = nil
            }
        } catch {
            await MainActor.run {
                self.loadError = error.localizedDescription
            }
        }
    }
}
