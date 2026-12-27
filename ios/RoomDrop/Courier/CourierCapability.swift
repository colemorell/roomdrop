import Combine
import FirebaseAuth
import FirebaseFirestore
import SwiftUI

@MainActor
final class CourierCapability: ObservableObject {
    @Published private(set) var courierDocId: String?
    @Published private(set) var showDeliveriesTab = false
    @Published private(set) var userRole: String = "user"
    @Published private(set) var isDevUser: Bool = false
    @Published private(set) var isStaff: Bool = false
    @Published private(set) var runnerBanned: Bool = false

    var bypassesDropPayment: Bool {
        userRole == "admin" || isDevUser
    }
    @Published private(set) var runnerApplicationStatus: RunnerApplicationStatus?

    var canAccessRunnerPayoutSetup: Bool {
        guard !runnerBanned else { return false }
        if userRole == "courier" || userRole == "admin" { return true }
        guard let status = runnerApplicationStatus else { return false }
        switch status {
        case .approved, .pendingReview, .draft:
            return true
        case .rejected, .withdrawn:
            return false
        }
    }

    var effectiveCourierDocIdForStripe: String? {
        if let id = courierDocId, !id.isEmpty { return id }
        guard let uid = observedUid else { return nil }
        guard let status = runnerApplicationStatus else { return nil }
        switch status {
        case .pendingReview, .draft, .approved:
            return uid
        case .rejected, .withdrawn:
            return nil
        }
    }

    private var userListener: ListenerRegistration?
    private var runnerListener: ListenerRegistration?
    private var observedUid: String?

    func start(uid: String) {
        stop()
        observedUid = uid
        let userRef = Firestore.firestore().collection(RoomDropService.usersCollection).document(uid)

        userListener = userRef.addSnapshotListener { [weak self] snap, _ in
            guard let self else { return }
            let data = snap?.data()
            let role = data?["role"] as? String ?? "user"
            let dev = data?["dev"] as? Bool ?? false
            let staff = Self.isStaffTruthy(data?["staff"])
            let banned = data?["runnerBanned"] as? Bool ?? false
            Task { @MainActor in
                self.userRole = role
                self.isDevUser = dev
                self.isStaff = staff
                self.runnerBanned = banned
                self.recomputeTab()
            }
        }

        runnerListener = userRef.collection(RunnerApplicationRecord.subcollectionName)
            .document(RunnerApplicationRecord.applicationDocId)
            .addSnapshotListener { [weak self] snap, _ in
                guard let self else { return }
                let status: RunnerApplicationStatus? = {
                    guard let snap, snap.exists else { return nil }
                    return RunnerApplicationRecord(snapshot: snap).status
                }()
                Task { @MainActor in
                    self.runnerApplicationStatus = status
                    self.recomputeTab()
                }
            }

        Task { await resolveCourierDocId(uid: uid) }
    }

    func stop() {
        userListener?.remove()
        userListener = nil
        runnerListener?.remove()
        runnerListener = nil
        observedUid = nil
        courierDocId = nil
        userRole = "user"
        isDevUser = false
        isStaff = false
        runnerBanned = false
        runnerApplicationStatus = nil
        showDeliveriesTab = false
    }

    private func recomputeTab() {
        let approvedRunner = runnerApplicationStatus == .approved
        let courierRole = userRole == "courier" || userRole == "admin"
        showDeliveriesTab = !runnerBanned && (courierRole || approvedRunner)
        if showDeliveriesTab, let uid = observedUid {
            Task { await resolveCourierDocId(uid: uid) }
        }
    }

    private static func isStaffTruthy(_ value: Any?) -> Bool {
        switch value {
        case let b as Bool:
            return b
        case let s as String:
            return s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "true"
        case let n as Int:
            return n == 1
        case let n as NSNumber:
            return n.intValue == 1
        default:
            return false
        }
    }

    private func resolveCourierDocId(uid: String) async {
        let db = Firestore.firestore()
        do {
            let q = try await db.collection("couriers").whereField("userId", isEqualTo: uid).limit(to: 1).getDocuments()
            if let id = q.documents.first?.documentID {
                courierDocId = id
                return
            }
            let direct = try await db.collection("couriers").document(uid).getDocument()
            if direct.exists {
                courierDocId = uid
            } else {
                courierDocId = nil
            }
        } catch {
            courierDocId = nil
        }
    }
}
