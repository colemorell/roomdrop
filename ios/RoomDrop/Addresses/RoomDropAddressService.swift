import Foundation
import FirebaseAuth
import FirebaseFirestore

enum RoomDropAddressService {
    static let addressesSubcollection = "addresses"

    static func addressesCollection() -> CollectionReference? {
        guard let uid = Auth.auth().currentUser?.uid else { return nil }
        return Firestore.firestore()
            .collection(RoomDropService.usersCollection)
            .document(uid)
            .collection(addressesSubcollection)
    }

    static func fetchAddresses() async throws -> [RoomDropSavedAddress] {
        guard let col = addressesCollection() else { return [] }
        let snap = try await col.getDocuments()
        return snap.documents
            .map { RoomDropSavedAddress(id: $0.documentID, data: $0.data()) }
            .sorted { a, b in
                let ad = a.updatedAt ?? a.createdAt ?? .distantPast
                let bd = b.updatedAt ?? b.createdAt ?? .distantPast
                return ad > bd
            }
    }

    static func touchAddress(id: String) async throws {
        guard let col = addressesCollection() else {
            throw NSError(domain: "RoomDropAddress", code: 1, userInfo: [NSLocalizedDescriptionKey: "Not signed in"])
        }
        try await col.document(id).updateData([
            "updatedAt": FieldValue.serverTimestamp(),
        ])
    }

    static func saveAddress(
        campusId: String?,
        buildingKey: String,
        buildingDisplayName: String,
        room: String
    ) async throws -> String {
        guard let col = addressesCollection() else {
            throw NSError(domain: "RoomDropAddress", code: 1, userInfo: [NSLocalizedDescriptionKey: "Not signed in"])
        }
        let trimmedRoom = room.trimmingCharacters(in: .whitespaces)
        guard !trimmedRoom.isEmpty else {
            throw NSError(domain: "RoomDropAddress", code: 2, userInfo: [NSLocalizedDescriptionKey: "Enter a room or apartment number."])
        }
        let ref = col.document()
        var payload: [String: Any] = [
            "buildingKey": buildingKey,
            "buildingDisplayName": buildingDisplayName,
            "room": trimmedRoom,
            "createdAt": FieldValue.serverTimestamp(),
            "updatedAt": FieldValue.serverTimestamp(),
        ]
        if let campusId, !campusId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            payload["campusId"] = campusId
        }
        try await ref.setData(payload)
        return ref.documentID
    }

    static func deleteAddress(id: String) async throws {
        guard let col = addressesCollection() else { return }
        try await col.document(id).delete()
    }
}
