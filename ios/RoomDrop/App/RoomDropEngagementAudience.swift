import Foundation

enum RoomDropEngagementAudience {
    static func isDocumentVisibleToUser(
        data: [String: Any],
        addresses: [RoomDropSavedAddress]
    ) -> Bool {
        guard let raw = data["engagementAudience"] as? [String: Any] else { return true }
        let entire = raw["entireApp"] as? Bool ?? false
        if entire { return true }
        guard let campusRows = raw["campuses"] as? [[String: Any]], !campusRows.isEmpty else { return true }
        return matchesSavedAddresses(addresses: addresses, campusRows: campusRows)
    }

    private static func matchesSavedAddresses(
        addresses: [RoomDropSavedAddress],
        campusRows: [[String: Any]]
    ) -> Bool {
        for row in campusRows {
            let campusId = (row["campusId"] as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if campusId.isEmpty { continue }
            let bidsRaw = row["buildingIds"] as? [String]
            let buildingIds: [String] = (bidsRaw ?? []).map {
                $0.trimmingCharacters(in: .whitespacesAndNewlines)
            }.filter { !$0.isEmpty }
            let allBuildings = buildingIds.isEmpty

            for addr in addresses {
                guard let addrCampus = addr.campusId?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !addrCampus.isEmpty,
                      addrCampus == campusId
                else { continue }
                let key = addr.buildingKey.trimmingCharacters(in: .whitespacesAndNewlines)
                if allBuildings { return true }
                if buildingIds.contains(key) { return true }
            }
        }
        return false
    }
}
