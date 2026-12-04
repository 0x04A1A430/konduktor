import Combine
import Core
import SwiftUI
import UIKit

/// Шаг живого обновления оценки в GPS-вкладке: 2 с.
private let gpsRefreshInterval: TimeInterval = 2

// MARK: - Mode

/// Режим шита задержки: ручной степпер или оценка по GPS.
enum DelayInputMode: Hashable {
    case manual
    case gps
}

// MARK: - GPS-блок

/// Блок «По GPS» для шита задержки.
///
/// Владеет одной `LocationService` на время показа шита: стартует обновления,
/// когда включён `StorageKey.gpsDelayEnabled` и выдано разрешение, и гасит их
/// при уходе (смена вкладки или закрытие шита). Ничего в системе разрешений
/// не блокирует: без GPS шит работает как раньше, ручным режимом.
///
/// Оценка считается здесь, а не в сервисе: остаток пути зависит от прогресса
/// рейса и меняется каждую минуту, а плановые минуты плеча — от расписания.
/// Шаг обновления — 2 с (таймер), данные — `Core.SpeedSample` из сервиса.
struct DelayGPSPanel: View {
    @EnvironmentObject private var store: TripStore
    @ObservedObject private var loader = RouteGeometryLoader.shared

    /// Ключ из настроек: пока выключен, обновления не стартуют.
    @AppStorage(StorageKey.gpsDelayEnabled) private var gpsEnabled = false
    @StateObject private var location = LocationService()
    @State private var now = Date()

    let onApplyEstimate: (Int) -> Void

    private let refreshTimer = Timer
        .publish(every: gpsRefreshInterval, on: .main, in: .common)
        .autoconnect()

    // MARK: Body

    var body: some View {
        let current = estimate(at: now)

        return VStack(alignment: .leading, spacing: Theme.Space.m) {
            stateContent(current)

            Button("Применить оценку") {
                guard let current else { return }
                Haptics.impact()
                onApplyEstimate(current)
            }
            .buttonStyle(PrimaryButton())
            .disabled(current == nil)

            Text("Оценка по скорости, GPS работает только в поездке")
                .font(Theme.Typo.footnote)
                .foregroundStyle(Theme.Color.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onReceive(refreshTimer) { now = $0 }
        .onAppear {
            now = Date()
            // Включили GPS-вкладку — сразу поднимаем трекинг, а не ждём,
            // пока пользователь найдёт тумблер в настройках.
            if location.authorization == .authorized { gpsEnabled = true }
            syncTracking()
        }
        .onDisappear {
            location.reset()
        }
        .onChangeCompat(of: gpsEnabled) { _ in syncTracking() }
        .onChangeCompat(of: location.authorization) { _ in syncTracking() }
        .onChangeCompat(of: location.samples.count) { _ in now = Date() }
    }

    // MARK: Permission states

    @ViewBuilder
    private func stateContent(_ minutes: Int?) -> some View {
        switch location.authorization {
        case .notDetermined:
            Button("Разрешить геопозицию") {
                Haptics.selection()
                location.requestAuthorization()
            }
            .buttonStyle(SecondaryButton())

        case .denied:
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                Text("Разреши геопозицию в Настройках")
                    .font(Theme.Typo.subhead)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                Button("Открыть настройки") {
                    Haptics.selection()
                    openSystemSettings()
                }
                .buttonStyle(SecondaryButton())
            }

        case .authorized:
            if gpsEnabled {
                liveContent(minutes)
            } else {
                VStack(alignment: .leading, spacing: Theme.Space.s) {
                    Text("GPS-оценка выключена в настройках")
                        .font(Theme.Typo.subhead)
                        .foregroundStyle(Theme.Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)

                    Button("Включить GPS-оценку") {
                        Haptics.selection()
                        gpsEnabled = true
                    }
                    .buttonStyle(SecondaryButton())
                }
            }
        }
    }

    @ViewBuilder
    private func liveContent(_ minutes: Int?) -> some View {
        if let minutes {
            let delayText = TripFormat.signedMinutes(minutes)
            let line: LocalizedStringKey = minutes == 0
                ? "Скорость \(speedText) км/ч · по графику"
                : "Скорость \(speedText) км/ч · оценка \(delayText)"
            HStack(spacing: Theme.Space.xs) {
                Image(systemName: "location.fill")
                    .font(Theme.Typo.caption)
                    .foregroundStyle(Theme.Color.accent)

                Text(line)
                    .font(Theme.Typo.headline)
                    .foregroundStyle(estimateColor(minutes))
                    .monospacedDigit()
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            }
        } else {
            Text("Ждём сигнал GPS")
                .font(Theme.Typo.subhead)
                .foregroundStyle(Theme.Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Estimate

    /// Оценка отставания в минутах.
    ///
    /// 1. Есть геометрия рейса → `DelayEstimator` по реальному остатку пути:
    ///    `remainingKm = total × (1 − progress)`, в метрах.
    /// 2. Геометрии нет (линия не загружена/прогресс неизвестен) → фолбэк по скорости:
    ///    `(nominalSpeed − emaSpeed) / nominalSpeed × plannedLegMinutes`,
    ///    где `plannedLegMinutes` — расписание от отправления текущей станции
    ///    до прибытия следующей.
    private func estimate(at now: Date) -> Int? {
        guard gpsEnabled, !location.samples.isEmpty else { return nil }

        let remainingMetres = remainingKilometres * 1000
        if remainingMetres > 0,
           let minutes = DelayEstimator.estimate(
               samples: location.samples,
               plannedDistanceRemaining: remainingMetres,
               now: now
           ) {
            return minutes
        }

        guard plannedLegMinutes > 0,
              let speed = location.smoothedSpeed(now: now) else {
            return nil
        }

        let nominal = DelayEstimator.nominalSpeed
        let raw = (nominal - speed) / nominal * plannedLegMinutes
        let rounded = Int(raw.rounded())
        let deadbanded = abs(rounded) < DelayEstimator.deadbandMinutes ? 0 : rounded
        return min(max(deadbanded, DelayEstimator.resultRange.lowerBound), DelayEstimator.resultRange.upperBound)
    }

    /// Остаток планового пути: полная длина линии × (1 − прогресс рейса).
    private var remainingKilometres: Double {
        guard let runtime = store.runtime else { return 0 }
        let remainingFraction = 1 - min(max(runtime.progress, 0), 1)
        let points: [Coordinate] = loader.path?.points ?? []
        let total = RouteGeometry.totalKilometres(points)
        return max(0, total * remainingFraction)
    }

    /// Минуты между отправлением текущей станции и прибытием следующей.
    private var plannedLegMinutes: Double {
        guard let runtime = store.runtime,
              let index = runtime.currentIndex,
              runtime.trip.stations.indices.contains(index + 1),
              let departure = runtime.trip.stations[index].departure,
              let arrival = runtime.trip.stations[index + 1].arrival else {
            return 0
        }
        let minutes = arrival.timeIntervalSince(departure) / 60
        return minutes > 0 ? minutes : 0
    }

    private var speedText: String {
        let kilometresPerHour = location.currentSpeedKilometresPerHour ?? 0
        return String(Int(kilometresPerHour.rounded()))
    }

    private func estimateColor(_ minutes: Int) -> Color {
        if minutes > 0 { return Theme.Color.late }
        if minutes < 0 { return Theme.Color.accent }
        return Theme.Color.ok
    }

    // MARK: Lifecycle

    private func syncTracking() {
        if gpsEnabled, location.authorization == .authorized {
            location.start()
        } else {
            location.stop()
        }
    }

    private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}
