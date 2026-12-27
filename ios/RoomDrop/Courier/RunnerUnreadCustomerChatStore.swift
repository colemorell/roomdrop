import Combine
import FirebaseAuth
import FirebaseDatabase
import Foundation

@MainActor
final class RunnerUnreadCustomerChatStore: ObservableObject {
    @Published private(set) var unreadOrderIds: Set<String> = []

    private var observedRunnerUid: String?
    private var listenerRefs: [String: DatabaseReference] = [:]
    private var listenerHandles: [String: DatabaseHandle] = [:]
    private var latestCustomerMessageMsByOrder: [String: Double] = [:]

    func sync(runnerUid: String?, activeOrderIds: [String]) {
        guard let runnerUid, !runnerUid.isEmpty else {
            stop()
            return
        }
        if observedRunnerUid != runnerUid {
            stop()
            observedRunnerUid = runnerUid
        }

        let target = Set(activeOrderIds.filter { !$0.isEmpty })
        for orderId in Set(listenerHandles.keys).subtracting(target) {
            detach(orderId: orderId)
        }
        for orderId in target where listenerHandles[orderId] == nil {
            attach(orderId: orderId, runnerUid: runnerUid)
        }

        unreadOrderIds = unreadOrderIds.intersection(target)
    }

    func markOrderRead(_ orderId: String) {
        guard !orderId.isEmpty else { return }
        let latestMs = latestCustomerMessageMsByOrder[orderId] ?? nowMs()
        setLastReadMs(latestMs, for: orderId)
        unreadOrderIds.remove(orderId)
    }

    func stop() {
        for orderId in Array(listenerHandles.keys) {
            detach(orderId: orderId)
        }
        observedRunnerUid = nil
        unreadOrderIds = []
        latestCustomerMessageMsByOrder = [:]
    }

    private func attach(orderId: String, runnerUid: String) {
        let ref = Database.database().reference().child("orderChats/\(orderId)/messages")
        listenerRefs[orderId] = ref
        var settled = false
        let handle = ref.observe(.childAdded) { [weak self] snapshot in
            Task { @MainActor in
                guard let self, settled else { return }
                guard let dict = snapshot.value as? [String: Any],
                      let senderUid = dict["senderUid"] as? String,
                      senderUid != runnerUid
                else { return }
                let msgTs = (dict["createdAt"] as? Double) ?? 0
                let prev = self.latestCustomerMessageMsByOrder[orderId] ?? 0
                if msgTs > prev { self.latestCustomerMessageMsByOrder[orderId] = msgTs }
                if msgTs > self.lastReadMs(for: orderId) { self.unreadOrderIds.insert(orderId) }
            }
        }
        listenerHandles[orderId] = handle
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { settled = true }
    }

    private func detach(orderId: String) {
        if let ref = listenerRefs[orderId], let handle = listenerHandles[orderId] {
            ref.removeObserver(withHandle: handle)
        }
        listenerRefs.removeValue(forKey: orderId)
        listenerHandles.removeValue(forKey: orderId)
        latestCustomerMessageMsByOrder.removeValue(forKey: orderId)
        unreadOrderIds.remove(orderId)
    }

    private func readKey(for orderId: String) -> String {
        let uid = observedRunnerUid ?? (Auth.auth().currentUser?.uid ?? "")
        return "roomdrop.runnerChatLastRead.\(uid).\(orderId)"
    }

    private func lastReadMs(for orderId: String) -> Double {
        UserDefaults.standard.double(forKey: readKey(for: orderId))
    }

    private func setLastReadMs(_ ms: Double, for orderId: String) {
        UserDefaults.standard.set(ms, forKey: readKey(for: orderId))
    }

    private func nowMs() -> Double {
        Date().timeIntervalSince1970 * 1000
    }
}
