import Combine
import Core
import CoreLocation
import Foundation

// MARK: - LocationService

/// GPS-слой: сырые скорости поезда → оценка отставания.
///
/// Живёт только на главном акторе. Делегатные колбэки CoreLocation приходят
/// в `nonisolated` методах и переносятся сюда через `Task { @MainActor in ... }`,
/// поэтому подписчики `ObservableObject` всегда получают обновления на main thread.
@MainActor
final class LocationService: NSObject, ObservableObject {

    // MARK: Types

    enum Authorization: Equatable {
        case notDetermined
        case denied
        case authorized
    }

    // MARK: Tunables

    private enum Limits {
        static let maxSamples = 12
        static let publishInterval: TimeInterval = 60
        static let maxHorizontalAccuracy: Double = 50
        static let distanceFilter: CLLocationDistance = 20
    }

    /// Значения одного `CLLocation`, подготовленные для передачи через актор.
    private struct RawSample: Sendable {
        let speed: Double
        let accuracy: Double
        let timestamp: Date
    }

    // MARK: Published

    @Published private(set) var authorization: Authorization = .notDetermined
    @Published private(set) var isTracking = false
    @Published private(set) var estimatedDelayMinutes: Int?
    @Published private(set) var lastSampleAt: Date?

    // MARK: Private

    private let manager = CLLocationManager()
    private var samples: [SpeedSample] = []
    private var lastPublishedAt: Date?
    /// Пользователь включил отслеживание: после выдачи разрешения стартуем автоматически.
    private var wantsTracking = false

    // MARK: Lifecycle

    override init() {
        super.init()

        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.distanceFilter = Limits.distanceFilter
        manager.activityType = .automotiveNavigation
        manager.allowsBackgroundLocationUpdates = false
        manager.pausesLocationUpdatesAutomatically = false

        authorization = Self.map(manager.authorizationStatus)
    }

    // MARK: Public API

    func requestAuthorization() {
        guard authorization == .notDetermined else {
            authorization = Self.map(manager.authorizationStatus)
            return
        }
        manager.requestWhenInUseAuthorization()
    }

    func start() {
        wantsTracking = true
        switch authorization {
        case .authorized:
            beginUpdates()
        case .notDetermined:
            // Разрешение ещё не выдано: спросим, старт произойдёт в didChangeAuthorization.
            requestAuthorization()
        case .denied:
            wantsTracking = false
            isTracking = false
        }
    }

    func stop() {
        wantsTracking = false
        manager.stopUpdatingLocation()
        isTracking = false
    }

    /// Сбрасывает накопленные наблюдения и оценку, не трогая системное разрешение.
    /// Вызывать при закрытии шита/завершении поездки.
    func reset() {
        stop()
        samples.removeAll(keepingCapacity: true)
        lastPublishedAt = nil
        lastSampleAt = nil
        estimatedDelayMinutes = nil
    }

    // MARK: Updates

    private func beginUpdates() {
        guard !isTracking else { return }
        samples.removeAll(keepingCapacity: true)
        lastPublishedAt = nil
        lastSampleAt = nil
        estimatedDelayMinutes = nil
        isTracking = true
        manager.startUpdatingLocation()
    }

    private func stopUpdates() {
        wantsTracking = false
        manager.stopUpdatingLocation()
        isTracking = false
    }

    /// Принимает уже «распакованные» значения, чтобы не тащить `CLLocation` через границу актора.
    private func ingest(_ received: [RawSample]) {
        guard isTracking else { return }

        var didAppend = false
        for item in received {
            guard item.accuracy > 0, item.accuracy < Limits.maxHorizontalAccuracy else { continue }
            guard item.speed >= 0 else { continue }
            if let last = samples.last, item.timestamp <= last.timestamp { continue }
            samples.append(SpeedSample(speed: item.speed, timestamp: item.timestamp))
            didAppend = true
        }

        guard didAppend, let newest = samples.last else { return }

        if samples.count > Limits.maxSamples {
            samples.removeFirst(samples.count - Limits.maxSamples)
        }
        lastSampleAt = newest.timestamp

        // Часы оценки — время самого сэмпла, без Date() в UI-слое.
        if let lastPublishedAt,
           newest.timestamp.timeIntervalSince(lastPublishedAt) < Limits.publishInterval {
            return
        }

        estimatedDelayMinutes = DelayEstimator.estimate(
            samples: samples,
            plannedDistanceRemaining: 0,
            now: newest.timestamp
        )
        lastPublishedAt = newest.timestamp
    }

    private func apply(_ status: CLAuthorizationStatus) {
        let mapped = Self.map(status)
        if mapped != authorization {
            authorization = mapped
        }

        switch mapped {
        case .authorized:
            if wantsTracking { beginUpdates() }
        case .denied:
            stopUpdates()
        case .notDetermined:
            break
        }
    }

    private static func map(_ status: CLAuthorizationStatus) -> Authorization {
        switch status {
        case .authorizedAlways, .authorizedWhenInUse:
            return .authorized
        case .denied, .restricted:
            return .denied
        case .notDetermined:
            return .notDetermined
        @unknown default:
            return .notDetermined
        }
    }
}

// MARK: - CLLocationManagerDelegate

extension LocationService: CLLocationManagerDelegate {

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor [weak self] in
            self?.apply(status)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard !locations.isEmpty else { return }
        var received: [RawSample] = []
        received.reserveCapacity(locations.count)
        for location in locations {
            received.append(RawSample(
                speed: location.speed,
                accuracy: location.horizontalAccuracy,
                timestamp: location.timestamp
            ))
        }
        Task { @MainActor [weak self] in
            self?.ingest(received)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor [weak self] in
            self?.stopUpdates()
        }
    }
}
