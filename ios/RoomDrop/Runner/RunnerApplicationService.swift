import Foundation
import UIKit
import FirebaseAuth
import FirebaseFirestore
import FirebaseStorage

enum RunnerApplicationService {
    static func canonicalStudentIdNumber(from raw: String?) -> String? {
        guard let raw = raw, !raw.isEmpty else { return nil }
        let digits = raw.filter { $0.isNumber }
        return digits.isEmpty ? nil : String(digits)
    }

    static let minimumStudentIdDigitCount = 5

    static func completeCanonicalStudentIdNumber(from raw: String?) -> String? {
        guard let c = canonicalStudentIdNumber(from: raw), c.count >= minimumStudentIdDigitCount else { return nil }
        return c
    }

    static func applicationDocument() -> DocumentReference? {
        guard let uid = Auth.auth().currentUser?.uid else { return nil }
        return Firestore.firestore()
            .collection(RoomDropService.usersCollection)
            .document(uid)
            .collection(RunnerApplicationRecord.subcollectionName)
            .document(RunnerApplicationRecord.applicationDocId)
    }

    static func studentIdStorageRef() -> StorageReference? {
        guard let uid = Auth.auth().currentUser?.uid else { return nil }
        return Storage.storage().reference().child("users/\(uid)/runner/student_id.jpg")
    }

    static func selfieStorageRef() -> StorageReference? {
        guard let uid = Auth.auth().currentUser?.uid else { return nil }
        return Storage.storage().reference().child("users/\(uid)/runner/selfie.jpg")
    }

    static func fetchApplication() async throws -> RunnerApplicationRecord? {
        guard let ref = applicationDocument() else { return nil }
        let snap = try await ref.getDocument()
        guard snap.exists else { return nil }
        return RunnerApplicationRecord(snapshot: snap)
    }

    static func saveDraft(
        status: RunnerApplicationStatus = .draft,
        applicantEmail: String? = nil,
        selfieImageUrl: String? = nil,
        studentIdImageUrl: String? = nil,
        studentIdNumber: String? = nil,
        residenceKey: String? = nil,
        residenceDisplayName: String? = nil
    ) async throws {
        guard let ref = applicationDocument() else { return }
        var data: [String: Any] = [
            "status": status.rawValue,
            "updatedAt": FieldValue.serverTimestamp(),
        ]
        if status == .draft { data["reapplyAllowed"] = FieldValue.delete() }
        if let applicantEmail { data["applicantEmail"] = applicantEmail }
        if let selfieImageUrl { data["selfieImageUrl"] = selfieImageUrl }
        if let studentIdImageUrl { data["studentIdImageUrl"] = studentIdImageUrl }
        if let studentIdNumber {
            data["studentIdNumber"] = studentIdNumber
            if let c = canonicalStudentIdNumber(from: studentIdNumber) {
                data["studentIdNumberCanonical"] = c
            }
        }
        if let residenceKey { data["residenceKey"] = residenceKey }
        if let residenceDisplayName { data["residenceDisplayName"] = residenceDisplayName }
        try await ref.setData(data, merge: true)
    }

    static func uploadSelfiePhoto(_ image: UIImage) async throws -> String {
        guard let ref = selfieStorageRef() else {
            throw NSError(domain: "RunnerApplication", code: 1, userInfo: [NSLocalizedDescriptionKey: "Not signed in"])
        }
        guard let data = image.jpegData(compressionQuality: 0.88) else {
            throw NSError(domain: "RunnerApplication", code: 2, userInfo: [NSLocalizedDescriptionKey: "Could not encode image"])
        }
        let metadata = StorageMetadata()
        metadata.contentType = "image/jpeg"
        _ = try await ref.putDataAsync(data, metadata: metadata)
        let url = try await ref.downloadURL()
        return url.absoluteString
    }

    static func uploadStudentIdPhoto(_ image: UIImage) async throws -> String {
        guard let ref = studentIdStorageRef() else {
            throw NSError(domain: "RunnerApplication", code: 1, userInfo: [NSLocalizedDescriptionKey: "Not signed in"])
        }
        guard let data = image.jpegData(compressionQuality: 0.85) else {
            throw NSError(domain: "RunnerApplication", code: 2, userInfo: [NSLocalizedDescriptionKey: "Could not encode image"])
        }
        let metadata = StorageMetadata()
        metadata.contentType = "image/jpeg"
        _ = try await ref.putDataAsync(data, metadata: metadata)
        let url = try await ref.downloadURL()
        return url.absoluteString
    }

    static func submitApplication(
        applicantEmail: String,
        selfieImageUrl: String,
        studentIdImageUrl: String,
        studentIdNumber: String?,
        residenceKey: String,
        residenceDisplayName: String
    ) async throws {
        guard let ref = applicationDocument() else { return }
        var payload: [String: Any] = [
            "status": RunnerApplicationStatus.pendingReview.rawValue,
            "applicantEmail": applicantEmail,
            "selfieImageUrl": selfieImageUrl,
            "studentIdImageUrl": studentIdImageUrl,
            "residenceKey": residenceKey,
            "residenceDisplayName": residenceDisplayName,
            "submittedAt": FieldValue.serverTimestamp(),
            "updatedAt": FieldValue.serverTimestamp(),
        ]
        if let studentIdNumber, !studentIdNumber.isEmpty {
            payload["studentIdNumber"] = studentIdNumber
            if let c = canonicalStudentIdNumber(from: studentIdNumber) {
                payload["studentIdNumberCanonical"] = c
            }
        }
        payload["rejectionNote"] = FieldValue.delete()
        payload["reapplyAllowed"] = FieldValue.delete()
        try await ref.setData(payload, merge: true)
    }

    static func updateRunnerResidence(residenceKey: String, residenceDisplayName: String) async throws {
        guard let ref = applicationDocument() else { return }
        try await ref.setData(
            [
                "residenceKey": residenceKey,
                "residenceDisplayName": residenceDisplayName,
                "updatedAt": FieldValue.serverTimestamp(),
            ],
            merge: true
        )
    }
}
