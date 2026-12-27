import Combine
import FirebaseAuth
import FirebaseFirestore
import SwiftUI

@MainActor
final class RoomDropRouter: ObservableObject {
    @Published var splashActive = true
    @Published var onboardingActive = false
    @Published var onboardingMode: RoomDropOnboardingMode = .signUp
    @Published var stripeConnectOnboardingReturnPending = false

    private let profileCompleteKey = "roomDropProfileComplete"

    var profileCompleteFlag: Bool {
        get { UserDefaults.standard.bool(forKey: profileCompleteKey) }
        set { UserDefaults.standard.set(newValue, forKey: profileCompleteKey) }
    }

    init() {}

    func completeSplash() {
        splashActive = false
    }

    func beginOnboardingFromWelcome(signUp: Bool = true) {
        onboardingMode = signUp ? .signUp : .signIn
        onboardingActive = true
    }

    func openSignUpFromGuest() {
        profileCompleteFlag = false
        Task {
            await RoomDropService.deleteAnonymousSessionDataIfNeeded()
            await MainActor.run {
                try? Auth.auth().signOut()
                beginOnboardingFromWelcome(signUp: true)
            }
        }
    }

    func finishOnboarding() {
        onboardingActive = false
        profileCompleteFlag = true
    }

    func cancelOnboardingSigningOut() {
        withAnimation(.easeInOut(duration: 0.35)) {
            onboardingActive = false
        }
        Task {
            await RoomDropService.deleteAnonymousSessionDataIfNeeded()
            await MainActor.run {
                try? Auth.auth().signOut()
            }
        }
    }

    func clearLocalProfileFlag() {
        UserDefaults.standard.removeObject(forKey: profileCompleteKey)
    }

    func reconcileAfterAuth(user: User?) async {
        guard user != nil, !profileCompleteFlag else { return }
        if user?.isAnonymous == true {
            profileCompleteFlag = true
            onboardingActive = false
            return
        }
        guard let ref = RoomDropService.userDocumentRef() else { return }
        do {
            let snap = try await ref.getDocument()
            let data = snap.data() ?? [:]
            let first = (data["firstName"] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
            let last = (data["lastName"] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
            let incomplete = first.isEmpty || last.isEmpty
            if incomplete {
                onboardingActive = true
            } else {
                profileCompleteFlag = true
            }
        } catch {
            onboardingActive = true
        }
    }
}
