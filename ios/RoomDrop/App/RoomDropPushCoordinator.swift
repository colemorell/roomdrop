import Foundation
import FirebaseAuth
import FirebaseMessaging
import UIKit

final class RoomDropPushCoordinator: NSObject, MessagingDelegate {
    static let shared = RoomDropPushCoordinator()

    func configure() {
        Messaging.messaging().delegate = self
    }

    func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
        guard let token = fcmToken, !token.isEmpty else { return }
        guard Auth.auth().currentUser != nil else { return }
        Task {
            try? await RoomDropFunctionsService.registerFcmToken(token)
        }
    }

    func syncTokenIfNeeded() {
        guard Messaging.messaging().apnsToken != nil else { return }
        guard Auth.auth().currentUser != nil else { return }
        Messaging.messaging().token { token, _ in
            guard let token, !token.isEmpty else { return }
            Task {
                try? await RoomDropFunctionsService.registerFcmToken(token)
            }
        }
    }
}
