import Combine
import FirebaseFirestore
import Foundation

struct RunnerConnectExternalAccount {
    let id: String
    let objectType: String
    let last4: String
    let bankName: String?
    let brand: String?

    var displayName: String {
        if objectType == "card", let brand {
            return "\(brand) ···· \(last4)"
        }
        if let bank = bankName, !bank.isEmpty {
            return "\(bank) ···· \(last4)"
        }
        return "Account ···· \(last4)"
    }
}

@MainActor
final class RunnerConnectStatusStore: ObservableObject {
    @Published private(set) var stripeConnectAccountId: String?
    @Published private(set) var stripeAccountType: String?
    @Published private(set) var stripePayoutsEnabled = false
    @Published private(set) var stripeRequirementsPastDue = false
    @Published private(set) var connectDraftTosDone = false
    @Published private(set) var primaryExternalAccount: RunnerConnectExternalAccount?
    @Published private(set) var listenError: String?
    @Published private(set) var hasReceivedCourierConnectSnapshot = false

    var isLegacyStripeExpressAccount: Bool { stripeAccountType == "express" }


    var usesNativePayoutOnboarding: Bool { !isLegacyStripeExpressAccount }

    func shouldShowPayoutSetupReminder(courierCapability: CourierCapability) -> Bool {
        guard hasReceivedCourierConnectSnapshot else { return false }
        guard courierCapability.canAccessRunnerPayoutSetup,
              courierCapability.effectiveCourierDocIdForStripe != nil
        else {
            return false
        }
        if stripePayoutsEnabled { return false }
        if connectDraftTosDone && !stripeRequirementsPastDue { return false }
        return true
    }

    private var registration: ListenerRegistration?

    func listen(courierDocId: String?) {
        registration?.remove()
        registration = nil
        hasReceivedCourierConnectSnapshot = false
        guard let courierDocId, !courierDocId.isEmpty else {
            reset()
            return
        }

        let ref = Firestore.firestore().collection("couriers").document(courierDocId)
        registration = ref.addSnapshotListener { [weak self] snap, err in
            Task { @MainActor in
                guard let self else { return }
                if let err {
                    self.listenError = err.localizedDescription
                    return
                }
                self.listenError = nil
                self.hasReceivedCourierConnectSnapshot = true
                let d = snap?.data()
                self.stripeAccountType = d?["stripeAccountType"] as? String
                let acct = d?["stripeConnectAccountId"] as? String
                self.stripeConnectAccountId = (acct?.hasPrefix("acct_") == true) ? acct : nil
                self.stripePayoutsEnabled = d?["stripePayoutsEnabled"] as? Bool ?? false
                self.stripeRequirementsPastDue = d?["stripeRequirementsPastDue"] as? Bool ?? false
                let draft = d?["connectDraft"] as? [String: Any]
                self.connectDraftTosDone = draft?["tosDone"] as? Bool ?? false
                if let ea = (d?["primaryExternalAccount"] as? [String: Any]) {
                    self.primaryExternalAccount = RunnerConnectExternalAccount(
                        id: ea["id"] as? String ?? "",
                        objectType: ea["objectType"] as? String ?? "",
                        last4: ea["last4"] as? String ?? "",
                        bankName: ea["bankName"] as? String,
                        brand: ea["brand"] as? String
                    )
                } else {
                    self.primaryExternalAccount = nil
                }


                RoomDropConnectDiagnostics.logFirestoreMirror(
                    courierDocId: courierDocId,
                    stripeAccountType: self.stripeAccountType,
                    stripeConnectAccountId: self.stripeConnectAccountId,
                    stripePayoutsEnabled: self.stripePayoutsEnabled,
                    stripeRequirementsPastDue: self.stripeRequirementsPastDue
                )
            }
        }
    }

    private func reset() {
        stripeConnectAccountId = nil
        stripeAccountType = nil
        stripePayoutsEnabled = false
        stripeRequirementsPastDue = false
        connectDraftTosDone = false
        primaryExternalAccount = nil
        hasReceivedCourierConnectSnapshot = false
    }

    deinit {
        registration?.remove()
    }
}
