import Combine
import Core
import CoreLocation
import Foundation

// MARK: - LocationService

/// GPS-слой: сырые скорости поезда → сэмплы для `DelayEstimator`.
///
/// Сервис ничего не решает про задержку: он только копит годные наблюдения
/// (`Core.SpeedSample`, м/с) и отдаёт их шиту. Плановый остаток пути меняется
/// вместе с прогрессом рейса, поэтому оценку считает экран — на своих данных
/// и со своим шагом обновления (раз в 2 с), а не по внутреннему таймеру.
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
        static let maxHorizontalAccuracy: Double = 120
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
    /// Последние годные наблюдения (м/с): единственный вход эстиматора.
    @Published private(set) var samples: [Core.SpeedSample] = []

    // MARK: Private

    private let manager = CLLocationManager()
    /// Пользователь включил отслеживание: после выдачи разрешения стартуем автоматически.
    private var wantsTracking = false

    // MARK: Lifecycle

    override init() {
        super.init()

        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.distanceFilter = Limits.distanceFilter
        manager.activityType = .automotiveNavigation
        // iOS 16: только «при использовании». Фоновых обновлений нет и не просим —
        // в поездке приложение открыто, вне её GPS не нужен.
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

    /// Сбрасывает накопленные наблюдения, не трогая системное разрешение.
    /// Вызывать при закрытии шита/завершении поездки.
    func reset() {
        stop()
        samples.removeAll(keepingCapacity: true)
    }

    // MARK: Estimates

    /// Скорость по последнему годному наблюдению, км/ч.
    var currentSpeedKilometresPerHour: Double? {
        guard let last = samples.last else { return nil }
        return max(0, last.speed) * 3.6
    }

    /// EMA скорости по тем же правилам, что у `DelayEstimator` (clamp 3...40 м/с,
    /// α = `smoothingFactor`). Нужна фолбэку «оценка без дистанции».
    func smoothedSpeed(now: Date = Date()) -> Double? {
        guard let last = samples.last,
              now.timeIntervalSince(last.timestamp) <= DelayEstimator.maximumSampleAge else {
            return nil
        }
        var smoothed: Double?
        for sample in samples {
            let clamped = min(max(sample.speed, DelayEstimator.minimumSpeed), DelayEstimator.maximumSpeed)
            if let previous = smoothed {
                smoothed = DelayEstimator.smoothingFactor * clamped
                    + (1 - DelayEstimator.smoothingFactor) * previous
            } else {
                smoothed = clamped
            }
        }
        return smoothed
    }

    // MARK: Updates

    private func beginUpdates() {
        guard !isTracking else { return }
        samples.removeAll(keepingCapacity: true)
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

        var updated = samples
        for item in received {
            guard item.accuracy > 0, item.accuracy < Limits.maxHorizontalAccuracy else { continue }
            guard item.speed >= 0 else { continue }
            if let last = updated.last, item.timestamp <= last.timestamp { continue }
            updated.append(Core.SpeedSample(speed: item.speed, timestamp: item.timestamp))
        }

        guard updated.count != samples.count else { return }
        if updated.count > Limits.maxSamples {
            updated.removeFirst(updated.count - Limits.maxSamples)
        }
        samples = updated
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
        // Потеря сигнала — штатная ситуация в тоннеле: ждём следующий фикс,
        // а не выключаем отслеживание. Остальные ошибки (отказ) — стоп.
        if let clError = error as? CLError, clError.code == .locationUnknown { return }
        Task { @MainActor [weak self] in
            self?.stopUpdates()
        }
    }
}
