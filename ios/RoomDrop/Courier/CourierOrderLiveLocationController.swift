import Combine
import CoreLocation
import FirebaseAuth
import FirebaseDatabase
import Foundation

@MainActor
final class CourierOrderLiveLocationController: NSObject, ObservableObject {
    private let orderId: String
    private let locationManager = CLLocationManager()
    private var pushTimer: Timer?
    private var metaHandle: DatabaseHandle?
    private var latestLocation: CLLocation?
    private var didStartPushing = false
    private var lastPushAt: TimeInterval = 0
    private let minIntervalBetweenPushes: TimeInterval = 1.25
    private let timerInterval: TimeInterval = 2.0

    init(orderId: String) {
        self.orderId = orderId
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        locationManager.distanceFilter = 5
    }

    func updateTracking(shouldTrack: Bool) {
        if shouldTrack {
            attachMetaObserverIfNeeded()
        } else {
            stopAll()
        }
    }

    private func attachMetaObserverIfNeeded() {
        guard metaHandle == nil else { return }
        guard Auth.auth().currentUser != nil else { return }

        let metaRef = Database.database().reference(withPath: "courierOrderLocations/\(orderId)/meta")
        metaHandle = metaRef.observe(.value) { [weak self] snapshot in
            guard let self else { return }
            Task { @MainActor in
                if snapshot.exists(), self.didStartPushing == false {
                    self.startPushingLocation()
                }
            }
        }
    }

    private func startPushingLocation() {
        guard didStartPushing == false else { return }
        didStartPushing = true
        locationManager.requestWhenInUseAuthorization()
        locationManager.startUpdatingLocation()

        pushTimer?.invalidate()
        pushTimer = Timer.scheduledTimer(withTimeInterval: timerInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.pushLatestToRealtimeDatabase()
            }
        }
        pushLatestToRealtimeDatabase()
    }

    private func pushLatestToRealtimeDatabase() {
        guard let loc = latestLocation else { return }
        guard Auth.auth().currentUser != nil else { return }
        let now = Date().timeIntervalSince1970
        guard now - lastPushAt >= minIntervalBetweenPushes else { return }

        lastPushAt = now
        let ref = Database.database().reference(withPath: "courierOrderLocations/\(orderId)/location")
        ref.setValue([
            "lat": loc.coordinate.latitude,
            "lng": loc.coordinate.longitude,
            "updatedAt": now * 1000,
        ])
    }

    private func stopAll() {
        if let metaHandle {
            Database.database().reference(withPath: "courierOrderLocations/\(orderId)/meta").removeObserver(withHandle: metaHandle)
        }
        metaHandle = nil
        pushTimer?.invalidate()
        pushTimer = nil
        locationManager.stopUpdatingLocation()
        latestLocation = nil
        didStartPushing = false
        lastPushAt = 0
    }
}

extension CourierOrderLiveLocationController: CLLocationManagerDelegate {
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        Task { @MainActor in
            self.latestLocation = loc
            self.pushLatestToRealtimeDatabase()
        }
    }
}
