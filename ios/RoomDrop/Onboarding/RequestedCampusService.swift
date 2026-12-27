import FirebaseAuth
import FirebaseFirestore

struct RequestedCampusService {
    static func submitCampusInterest(campusId: String, campusTitle: String) async throws {
        guard let uid = Auth.auth().currentUser?.uid else {
            throw CampusInterestError.notSignedIn
        }
        let db = Firestore.firestore()
        let campusRef = db.collection("requestedCampuses").document(campusId)
        let userRef = campusRef.collection("interestedUsers").document(uid)

        let existing = try await userRef.getDocument()
        if !existing.exists {
            try await campusRef.setData([
                "title": campusTitle,
                "updatedAt": FieldValue.serverTimestamp(),
            ], merge: true)
            try await userRef.setData([
                "uid": uid,
                "createdAt": FieldValue.serverTimestamp(),
            ])
        }
    }

    enum CampusInterestError: LocalizedError {
        case notSignedIn
        var errorDescription: String? {
            "You must be signed in to submit campus interest."
        }
    }
}
