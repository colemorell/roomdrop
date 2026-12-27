import CoreLocation
import MapKit

enum RoomDropResidenceMapLocations {
    static let defaultCampusCenter = CLLocationCoordinate2D(latitude: 39.8283, longitude: -98.5795)

    static let defaultSpan = MKCoordinateSpan(latitudeDelta: 0.003, longitudeDelta: 0.003)

    static let homeCardMapSpan = MKCoordinateSpan(latitudeDelta: 0.0004, longitudeDelta: 0.0004)

    static func coordinate(campusId: String?, buildingKey: String) -> CLLocationCoordinate2D {
        if let cid = campusId?.trimmingCharacters(in: .whitespacesAndNewlines), !cid.isEmpty,
           let c = RoomDropCampusGeoCache.shared.coordinate(campusId: cid, buildingId: buildingKey) {
            return c
        }
        return defaultCampusCenter
    }

    static func region(campusId: String?, buildingKey: String) -> MKCoordinateRegion {
        MKCoordinateRegion(center: coordinate(campusId: campusId, buildingKey: buildingKey), span: defaultSpan)
    }

    static func homeCardRegion(campusId: String?, buildingKey: String) -> MKCoordinateRegion {
        MKCoordinateRegion(center: coordinate(campusId: campusId, buildingKey: buildingKey), span: homeCardMapSpan)
    }

    static func streetLine(campusId: String?, buildingKey: String) -> String? {
        guard let cid = campusId?.trimmingCharacters(in: .whitespacesAndNewlines), !cid.isEmpty else {
            return nil
        }
        return RoomDropCampusGeoCache.shared.streetLine(campusId: cid, buildingId: buildingKey)
    }
}
