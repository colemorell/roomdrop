import Foundation
import FirebaseFirestore

struct RoomDropSavedAddress: Identifiable, Equatable {
    var id: String
    var campusId: String?
    var buildingKey: String
    var buildingDisplayName: String
    var room: String
    var createdAt: Date?
    var updatedAt: Date?

    init(id: String, data: [String: Any]) {
        self.id = id
        let cid = data["campusId"] as? String
        campusId = (cid?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false) ? cid : nil
        buildingKey = data["buildingKey"] as? String ?? ""
        buildingDisplayName = data["buildingDisplayName"] as? String ?? ""
        room = data["room"] as? String ?? ""
        createdAt = (data["createdAt"] as? Timestamp)?.dateValue()
        updatedAt = (data["updatedAt"] as? Timestamp)?.dateValue()
    }

    init(
        id: String,
        campusId: String? = nil,
        buildingKey: String,
        buildingDisplayName: String,
        room: String,
        createdAt: Date? = nil,
        updatedAt: Date? = nil
    ) {
        self.id = id
        self.campusId = campusId
        self.buildingKey = buildingKey
        self.buildingDisplayName = buildingDisplayName
        self.room = room
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}
