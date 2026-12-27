import UIKit
import FirebaseAuth
import FirebaseStorage
import FirebaseFirestore

enum RoomDropProfileService {
    static func profileStorageRef() -> StorageReference? {
        guard let uid = Auth.auth().currentUser?.uid else { return nil }
        return Storage.storage().reference().child("users/\(uid)/profile.jpg")
    }

    @discardableResult
    static func uploadProfilePhoto(_ image: UIImage) async throws -> String {
        guard let ref = profileStorageRef() else {
            throw NSError(domain: "RoomDropProfile", code: 1, userInfo: [NSLocalizedDescriptionKey: "Not signed in"])
        }
        guard let data = image.jpegData(compressionQuality: 0.88) else {
            throw NSError(domain: "RoomDropProfile", code: 2, userInfo: [NSLocalizedDescriptionKey: "Could not encode image"])
        }
        let metadata = StorageMetadata()
        metadata.contentType = "image/jpeg"
        _ = try await ref.putDataAsync(data, metadata: metadata)
        let url = try await ref.downloadURL()
        let urlString = url.absoluteString
        guard let doc = RoomDropService.userDocumentRef() else { return urlString }
        try await doc.setData(
            ["profilePhotoUrl": urlString, "updatedAt": FieldValue.serverTimestamp()],
            merge: true
        )
        return urlString
    }
}
