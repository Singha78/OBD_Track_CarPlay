import Foundation
import CoreLocation
import Combine

@MainActor
final class LocationService: NSObject, ObservableObject {
    @Published var authorizationStatus: CLAuthorizationStatus = .notDetermined
    @Published var lastLocation: CLLocation?
    @Published var isRecordingTrack: Bool = false
    @Published var recordedPoints: [TrackPoint] = []
    @Published var recordedDistanceMeters: Double = 0

    var onLocationUpdate: ((CLLocation) -> Void)?

    private let manager = CLLocationManager()
    private var isTrackingActive = false

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.activityType = .automotiveNavigation
        manager.distanceFilter = kCLDistanceFilterNone
        manager.pausesLocationUpdatesAutomatically = false
        authorizationStatus = manager.authorizationStatus
    }

    func requestPermission() {
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        } else if manager.authorizationStatus == .authorizedWhenInUse {
            manager.requestAlwaysAuthorization()
        }
    }

    func startUpdating() {
        requestPermission()
        isTrackingActive = true
        enableBackgroundIfPossible()
        manager.startUpdatingLocation()
    }

    func stopUpdating() {
        isTrackingActive = false
        manager.stopUpdatingLocation()
    }

    func startTrackRecording() {
        recordedPoints = []
        recordedDistanceMeters = 0
        isRecordingTrack = true
        startUpdating()
    }

    func stopTrackRecording() -> [TrackPoint] {
        isRecordingTrack = false
        return recordedPoints
    }

    private func enableBackgroundIfPossible() {
        if manager.authorizationStatus == .authorizedAlways || manager.authorizationStatus == .authorizedWhenInUse {
            if Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") != nil {
                manager.allowsBackgroundLocationUpdates = true
                manager.showsBackgroundLocationIndicator = true
            }
        }
    }
}

extension LocationService: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.authorizationStatus = status
            if self.isTrackingActive && (status == .authorizedAlways || status == .authorizedWhenInUse) {
                self.enableBackgroundIfPossible()
                self.manager.startUpdatingLocation()
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last else { return }
        // Ignore invalid or very stale fixes
        guard latest.horizontalAccuracy >= 0 && latest.horizontalAccuracy <= 60 else { return }

        Task { @MainActor in
            self.lastLocation = latest
            if self.isRecordingTrack {
                self.appendRecordedPoint(latest)
            }
            self.onLocationUpdate?(latest)
        }
    }

    private func appendRecordedPoint(_ location: CLLocation) {
        let newPoint = TrackPoint(
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude,
            elevation: location.altitude
        )
        if let prev = recordedPoints.last {
            let d = TrackGeometry.distanceMeters(from: prev.coordinate, to: newPoint.coordinate)
            // Keep points spaced by at least 8 meters for clean track geometry
            guard d >= 8.0 else { return }
            recordedDistanceMeters += d
        }
        recordedPoints.append(newPoint)
    }
}
