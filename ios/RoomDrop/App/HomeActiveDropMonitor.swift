import Combine
import FirebaseFirestore
import Foundation

struct ActiveHomeDrop: Equatable {
    let orderId: String
    let sessionId: String
    let status: String
    let dropBuildingLabel: String?
    let merchantName: String?
    let etaText: String?
    let tipWindowStatus: String?
    let tipAmountCents: Int
    let assignedCourierDisplayName: String?

    var tipWindowOpen: Bool { tipWindowStatus == "open" && tipAmountCents == 0 }
    var runnerFirstName: String {
        let name = assignedCourierDisplayName?.trimmingCharacters(in: .whitespaces) ?? ""
        return name.split(separator: " ").first.map(String.init) ?? "your runner"
    }
}

@MainActor
final class HomeActiveDropMonitor: ObservableObject {
    @Published private(set) var activeDrop: ActiveHomeDrop?
    @Published private(set) var listenError: String?
    @Published var runnersAvailable: Bool = true

    private var registration: ListenerRegistration?

    func start(uid: String) {
        stop()
        listenError = nil
        guard !uid.isEmpty else {
            activeDrop = nil
            return
        }

        let query = Firestore.firestore()
            .collection("users")
            .document(uid)
            .collection("orders")
            .order(by: "updatedAt", descending: true)
            .limit(to: 24)

        registration = query.addSnapshotListener { [weak self] snapshot, error in
            Task { @MainActor in
                guard let self else { return }
                if let error {
                    self.listenError = error.localizedDescription
                    self.activeDrop = nil
                    return
                }
                self.listenError = nil
                guard let docs = snapshot?.documents else {
                    self.activeDrop = nil
                    return
                }
                for doc in docs {
                    let data = doc.data()
                    let status = (data["status"] as? String) ?? ""
                    if Self.isTerminalStatus(status) { continue }
                    guard let sessionId = data["sessionId"] as? String, !sessionId.isEmpty else { continue }
                    let tipCents: Int = {
                        if let i = data["tipAmountCents"] as? Int { return i }
                        if let n = data["tipAmountCents"] as? NSNumber { return n.intValue }
                        return 0
                    }()
                    self.activeDrop = ActiveHomeDrop(
                        orderId: doc.documentID,
                        sessionId: sessionId,
                        status: status,
                        dropBuildingLabel: data["dropBuildingLabel"] as? String,
                        merchantName: data["merchantName"] as? String,
                        etaText: data["etaText"] as? String,
                        tipWindowStatus: data["tipWindowStatus"] as? String,
                        tipAmountCents: tipCents,
                        assignedCourierDisplayName: data["assignedCourierDisplayName"] as? String
                    )
                    return
                }
                self.activeDrop = nil
            }
        }
    }

    func stop() {
        registration?.remove()
        registration = nil
        activeDrop = nil
        listenError = nil
    }

    private static func isTerminalStatus(_ status: String) -> Bool {
        status == "delivered" || status == "canceled"
    }
}
