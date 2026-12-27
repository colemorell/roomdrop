import Foundation
import FirebaseFirestore

enum RunnerApplicationStatus: String, CaseIterable {
    case draft
    case pendingReview = "pending_review"
    case approved
    case rejected
    case withdrawn
}

struct RunnerApplicationRecord: Equatable {
    var status: RunnerApplicationStatus
    var applicantEmail: String?
    var selfieImageUrl: String?
    var studentIdImageUrl: String?
    var studentIdNumber: String?
    var residenceKey: String?
    var residenceDisplayName: String?
    var submittedAt: Date?
    var updatedAt: Date?
    var rejectionNote: String?
    var reapplyAllowed: Bool?

    static let applicationDocId = "application"
    static let subcollectionName = "runner"

    init(snapshot: DocumentSnapshot) {
        let data = snapshot.data() ?? [:]
        let statusRaw = data["status"] as? String ?? ""
        status = RunnerApplicationStatus(rawValue: statusRaw) ?? .draft
        applicantEmail = data["applicantEmail"] as? String
        if let s = data["selfieImageUrl"] as? String, !s.isEmpty {
            selfieImageUrl = s
        } else {
            selfieImageUrl = nil
        }
        if let u = data["studentIdImageUrl"] as? String, !u.isEmpty {
            studentIdImageUrl = u
        } else if let legacy = data["studentIdStoragePath"] as? String,
                  legacy.hasPrefix("http") {
            studentIdImageUrl = legacy
        } else {
            studentIdImageUrl = nil
        }
        studentIdNumber = data["studentIdNumber"] as? String
        residenceKey = data["residenceKey"] as? String
        residenceDisplayName = data["residenceDisplayName"] as? String
        submittedAt = (data["submittedAt"] as? Timestamp)?.dateValue()
        updatedAt = (data["updatedAt"] as? Timestamp)?.dateValue()
        if let n = data["rejectionNote"] as? String, !n.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            rejectionNote = n.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            rejectionNote = nil
        }
        if let r = data["reapplyAllowed"] as? Bool {
            reapplyAllowed = r
        } else {
            reapplyAllowed = nil
        }
    }

    var canReapplyAfterRejection: Bool {
        reapplyAllowed == true
    }
}
