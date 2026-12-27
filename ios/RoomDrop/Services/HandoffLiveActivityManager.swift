import ActivityKit
import FirebaseAuth
import FirebaseFirestore
import Foundation
import RoomDropLiveActivityKit

@MainActor
enum HandoffLiveActivityManager {
    private static var orderListener: ListenerRegistration?
    private static var monitoredOrderId: String?
    private static var activity: Activity<HandoffOrderAttributes>?

    static func startIfNeeded(orderId: String) {
        guard !orderId.isEmpty, orderId != "preview" else { return }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        guard let uid = Auth.auth().currentUser?.uid, !uid.isEmpty else { return }

        Task {
            if monitoredOrderId == orderId, orderListener != nil { return }
            if let prev = monitoredOrderId, prev != orderId {
                await tearDown(endActivity: true)
            }
            monitoredOrderId = orderId
            await ensureActivityAndListen(orderId: orderId, uid: uid)
        }
    }

    private static func ensureActivityAndListen(orderId: String, uid: String) async {
        await reconcileActivity(orderId: orderId)

        orderListener?.remove()
        let ref = Firestore.firestore()
            .collection("users")
            .document(uid)
            .collection("orders")
            .document(orderId)

        orderListener = ref.addSnapshotListener { snapshot, _ in
            Task { @MainActor in
                guard monitoredOrderId == orderId else { return }
                guard let data = snapshot?.data() else { return }
                let status = (data["status"] as? String) ?? ""
                let assigned = data["assignedCourierId"] as? String
                let runnerArrived = data["runnerArrivedAt"] != nil

                if status == "canceled" || status == "delivered" {
                    await tearDown(endActivity: true)
                    return
                }

                let state = contentState(
                    status: status,
                    assignedCourierId: assigned,
                    runnerArrived: runnerArrived
                )
                await updateActivity(state: state)
            }
        }

        do {
            let snap = try await ref.getDocument()
            guard let data = snap.data() else { return }
            let status = (data["status"] as? String) ?? ""
            let assigned = data["assignedCourierId"] as? String
            let runnerArrived = data["runnerArrivedAt"] != nil
            if status == "canceled" || status == "delivered" {
                await tearDown(endActivity: true)
                return
            }
            let state = contentState(
                status: status,
                assignedCourierId: assigned,
                runnerArrived: runnerArrived
            )
            await updateActivity(state: state)
        } catch {
            return
        }
    }

    private static func reconcileActivity(orderId: String) async {
        let existing = Activity<HandoffOrderAttributes>.activities.first { $0.attributes.orderId == orderId }
        if let existing {
            activity = existing
            return
        }

        for stray in Activity<HandoffOrderAttributes>.activities where stray.attributes.orderId != orderId {
            await stray.end(nil, dismissalPolicy: .immediate)
        }

        let attributes = HandoffOrderAttributes(orderId: orderId)
        let initial = contentState(status: "", assignedCourierId: nil, runnerArrived: false)
        let content = ActivityContent(state: initial, staleDate: nil)
        do {
            activity = try Activity.request(attributes: attributes, content: content, pushType: nil)
        } catch {
            activity = nil
        }
    }

    private static func updateActivity(state: HandoffOrderAttributes.ContentState) async {
        guard let act = activity ?? Activity<HandoffOrderAttributes>.activities.first(where: { $0.attributes.orderId == monitoredOrderId }) else {
            return
        }
        activity = act
        let content = ActivityContent(state: state, staleDate: nil)
        await act.update(content)
    }

    private static func tearDown(endActivity: Bool) async {
        orderListener?.remove()
        orderListener = nil
        let oid = monitoredOrderId
        monitoredOrderId = nil

        guard endActivity else {
            activity = nil
            return
        }

        let act = activity ?? (oid.flatMap { id in Activity<HandoffOrderAttributes>.activities.first { $0.attributes.orderId == id } })
        activity = nil
        await act?.end(nil, dismissalPolicy: .immediate)
    }

    private static func phaseFromOrder(status: String, assignedCourierId: String?) -> Int {
        if status == "delivered" { return 2 }
        if let id = assignedCourierId, !id.isEmpty { return 1 }
        if status == "courier_assigned" { return 1 }
        return 0
    }

    private static func contentState(
        status: String,
        assignedCourierId: String?,
        runnerArrived: Bool
    ) -> HandoffOrderAttributes.ContentState {
        if status == "awaiting_order_text" {
            return HandoffOrderAttributes.ContentState(
                phase: 0,
                stepTitle: "Place your delivery order",
                stepSubtitle: "Use your RoomDrop number as the recipient phone"
            )
        }
        let phase = phaseFromOrder(status: status, assignedCourierId: assignedCourierId)
        switch phase {
        case 0:
            return HandoffOrderAttributes.ContentState(
                phase: 0,
                stepTitle: "Finding runner",
                stepSubtitle: "Hang tight — we’re matching your drop."
            )
        case 1:
            let intercepted = status == "delivering"
            return HandoffOrderAttributes.ContentState(
                phase: 1,
                stepTitle: intercepted ? "Handoff in progress" : "Runner assigned",
                stepSubtitle: intercepted
                    ? (runnerArrived
                        ? "Runner arrived — please meet them at the room entrance."
                        : "Your runner is on the way with your order.")
                    : "Waiting for your runner to intercept the order."
            )
        default:
            return HandoffOrderAttributes.ContentState(
                phase: 2,
                stepTitle: "Delivered",
                stepSubtitle: "Drop complete."
            )
        }
    }
}
