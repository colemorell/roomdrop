import Foundation

enum RoomDropHomeAddressCache {
    private struct Payload: Codable {
        let id: String
        var campusId: String?
        let buildingKey: String
        let buildingDisplayName: String
        let room: String
    }

    private static func storageKey(uid: String) -> String {
        "roomDropHomePrimaryAddress.v2.\(uid)"
    }

    static func cachedPrimary(for uid: String) -> RoomDropSavedAddress? {
        guard !uid.isEmpty else { return nil }
        let key = storageKey(uid: uid)
        if let data = UserDefaults.standard.data(forKey: key),
           let p = try? JSONDecoder().decode(Payload.self, from: data) {
            return RoomDropSavedAddress(
                id: p.id,
                campusId: p.campusId,
                buildingKey: p.buildingKey,
                buildingDisplayName: p.buildingDisplayName,
                room: p.room,
                createdAt: nil,
                updatedAt: nil
            )
        }
        let legacyKey = "roomDropHomePrimaryAddress.v1.\(uid)"
        guard let data = UserDefaults.standard.data(forKey: legacyKey),
              let legacy = try? JSONDecoder().decode(LegacyPayloadV1.self, from: data)
        else { return nil }
        return RoomDropSavedAddress(
            id: legacy.id,
            campusId: nil,
            buildingKey: legacy.buildingKey,
            buildingDisplayName: legacy.buildingDisplayName,
            room: legacy.room,
            createdAt: nil,
            updatedAt: nil
        )
    }

    private struct LegacyPayloadV1: Codable {
        let id: String
        let buildingKey: String
        let buildingDisplayName: String
        let room: String
    }

    static func savePrimary(_ address: RoomDropSavedAddress?, for uid: String) {
        guard !uid.isEmpty else { return }
        let key = storageKey(uid: uid)
        guard let address else {
            UserDefaults.standard.removeObject(forKey: key)
            return
        }
        let p = Payload(
            id: address.id,
            campusId: address.campusId,
            buildingKey: address.buildingKey,
            buildingDisplayName: address.buildingDisplayName,
            room: address.room
        )
        guard let data = try? JSONEncoder().encode(p) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}
