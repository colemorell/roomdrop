import Foundation
import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
import FirebaseFunctions

enum RoomDropService {
    static let usersCollection = "users"
    static let userAnonymousSubcollection = "anonymous"
    static let userAnonymousGuestDocId = "guest"

    static func signInAnonymously() async throws {
        _ = try await Auth.auth().signInAnonymously()
    }

    static func recordAnonymousSession() async throws {
        guard let user = Auth.auth().currentUser, user.isAnonymous else { return }
        let ver = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        let ref = Firestore.firestore()
            .collection(usersCollection)
            .document(user.uid)
            .collection(userAnonymousSubcollection)
            .document(userAnonymousGuestDocId)
        let data: [String: Any] = [
            "createdAt": FieldValue.serverTimestamp(),
            "platform": "ios",
            "appVersion": ver,
            "convertedAt": NSNull(),
        ]
        try await ref.setData(data)
    }

    static func deleteAnonymousSessionDataIfNeeded() async {
        guard let user = Auth.auth().currentUser, user.isAnonymous else { return }
        let uid = user.uid
        let db = Firestore.firestore()
        let userRef = db.collection(usersCollection).document(uid)

        do {
            let addressSnap = try await userRef.collection("addresses").getDocuments()
            for doc in addressSnap.documents {
                try await doc.reference.delete()
            }
        } catch {
        }

        do {
            try await userRef.collection(userAnonymousSubcollection).document(userAnonymousGuestDocId).delete()
        } catch {
        }

        await MainActor.run {
            RoomDropHomeAddressCache.savePrimary(nil, for: uid)
        }
    }

    static func ensureUserProfileCallable() async throws {
        guard let app = FirebaseApp.app() else { return }
        let functions = Functions.functions(app: app, region: "us-central1")
        let callable = functions.httpsCallable("ensureUserProfile")
        _ = try await callable.call([:] as [String: Any])
    }

    static func commitDisplayName(first: String, last: String) async throws {
        guard let user = Auth.auth().currentUser else { return }
        let request = user.createProfileChangeRequest()
        let combined = "\(first.trimmingCharacters(in: .whitespaces)) \(last.trimmingCharacters(in: .whitespaces))"
            .trimmingCharacters(in: .whitespaces)
        request.displayName = combined.isEmpty ? nil : combined
        try await request.commitChanges()
    }

    static func userDocumentRef() -> DocumentReference? {
        guard let uid = Auth.auth().currentUser?.uid else { return nil }
        return Firestore.firestore().collection(usersCollection).document(uid)
    }

    static func updateProfileFields(firstName: String, lastName: String) async throws {
        guard let ref = userDocumentRef() else { return }
        try await ref.updateData([
            "firstName": firstName.trimmingCharacters(in: .whitespaces),
            "lastName": lastName.trimmingCharacters(in: .whitespaces),
            "updatedAt": FieldValue.serverTimestamp(),
        ])
    }

    static func updateEmailReceiptsPreference(_ enabled: Bool) async throws {
        guard let ref = userDocumentRef() else { return }
        try await ref.setData(
            ["emailReceiptsEnabled": enabled, "updatedAt": FieldValue.serverTimestamp()],
            merge: true
        )
    }

    static func updateDropDeliveryPreference(_ raw: String) async throws {
        guard let ref = userDocumentRef() else { return }
        let v = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = (v == "hand_to_me") ? "hand_to_me" : "leave_at_door"
        try await ref.setData(
            ["dropDeliveryPreference": normalized, "updatedAt": FieldValue.serverTimestamp()],
            merge: true
        )
    }
}
