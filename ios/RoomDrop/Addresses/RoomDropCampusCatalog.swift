import Combine
import CoreLocation
import FirebaseFirestore
import Foundation

struct RoomDropCampusSummary: Identifiable, Hashable {
    var id: String
    var name: String
    var isLive: Bool
    var sortIndex: Int
}

struct RoomDropBuildingSummary: Identifiable, Hashable {
    var id: String
    var campusId: String
    var title: String
    var sortIndex: Int
    var isActive: Bool
    var lat: Double
    var lng: Double
    var streetLine: String?
    var legacyKey: String?
}

enum RoomDropCampusCatalog {
    private static let campusesCollection = "campuses"
    private static let buildingsSubcollection = "buildings"

    static func fetchLiveCampuses() async throws -> [RoomDropCampusSummary] {
        let db = Firestore.firestore()
        let q = db.collection(campusesCollection)
            .whereField("isLive", isEqualTo: true)
            .order(by: "sortIndex", descending: false)
        let snap = try await q.getDocuments()
        var out: [RoomDropCampusSummary] = []
        for d in snap.documents {
            let data = d.data()
            let name = (data["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? d.documentID
            let sort = (data["sortIndex"] as? NSNumber)?.intValue ?? 0
            let live = (data["isLive"] as? Bool) ?? false
            out.append(RoomDropCampusSummary(id: d.documentID, name: name, isLive: live, sortIndex: sort))
        }
        return out.sorted { $0.sortIndex < $1.sortIndex }
    }

    static func fetchBuildings(campusId: String) async throws -> [RoomDropBuildingSummary] {
        let db = Firestore.firestore()
        let col = db.collection(campusesCollection).document(campusId).collection(buildingsSubcollection)
        let q = col.order(by: "sortIndex", descending: false)
        let snap = try await q.getDocuments()
        var out: [RoomDropBuildingSummary] = []
        for d in snap.documents {
            let data = d.data()
            let active = (data["isActive"] as? Bool) ?? true
            guard active else { continue }
            let title = (data["title"] as? String) ?? d.documentID
            let sort = (data["sortIndex"] as? NSNumber)?.intValue ?? 0
            let map = data["map"] as? [String: Any] ?? [:]
            let lat = (map["lat"] as? NSNumber)?.doubleValue ?? 0
            let lng = (map["lng"] as? NSNumber)?.doubleValue ?? 0
            let street = data["streetLine"] as? String
            let legacy = data["legacyKey"] as? String
            out.append(
                RoomDropBuildingSummary(
                    id: d.documentID,
                    campusId: campusId,
                    title: title,
                    sortIndex: sort,
                    isActive: active,
                    lat: lat,
                    lng: lng,
                    streetLine: street,
                    legacyKey: legacy
                )
            )
        }
        RoomDropCampusGeoCache.shared.ingest(buildings: out)
        return out
    }
}

final class RoomDropCampusGeoCache: ObservableObject, @unchecked Sendable {
    static let shared = RoomDropCampusGeoCache()

    @Published private(set) var updateCount: UInt = 0

    private var coords: [String: CLLocationCoordinate2D] = [:]
    private var streets: [String: String] = [:]
    private var loads: [String: Task<Void, Never>] = [:]
    private let lock = NSLock()

    private func key(campusId: String, buildingId: String) -> String {
        "\(campusId)|\(buildingId)"
    }

    @MainActor
    func loadIfNeeded(campusId: String?) async {
        guard let campusId, !campusId.isEmpty else { return }
        let task = loads[campusId] ?? Task {
            _ = try? await RoomDropCampusCatalog.fetchBuildings(campusId: campusId)
        }
        loads[campusId] = task
        await task.value
    }

    func ingest(buildings: [RoomDropBuildingSummary]) {
        lock.lock()
        defer { lock.unlock() }
        for b in buildings {
            let k = key(campusId: b.campusId, buildingId: b.id)
            coords[k] = CLLocationCoordinate2D(latitude: b.lat, longitude: b.lng)
            if let s = b.streetLine?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
                streets[k] = s
            } else {
                streets.removeValue(forKey: k)
            }
        }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.updateCount &+= 1
        }
    }

    func coordinate(campusId: String, buildingId: String) -> CLLocationCoordinate2D? {
        lock.lock()
        defer { lock.unlock() }
        return coords[key(campusId: campusId, buildingId: buildingId)]
    }

    func streetLine(campusId: String, buildingId: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return streets[key(campusId: campusId, buildingId: buildingId)]
    }
}
