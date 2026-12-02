import Core
import SwiftUI
import UIKit

// MARK: - GPS-контрол для DelaySheet

/// Аддитивный блок «По GPS» для шита задержки.
///
/// Не владеет сервисом: экран создаёт одну `LocationService` на свой жизненный цикл
/// и передаёт сюда. Применение оценки — явное, по тапу на чип.
///
/// Слот в `DelaySheet`: внутри контентного `VStack`, сразу после ручного выбора
/// задержки (степпер/пресеты) и выше кнопки применения.
struct GPSTrackingControl: View {
    @ObservedObject var location: LocationService
    let onApplyEstimate: (Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            chip

            switch location.authorization {
            case .denied:
                Text("Разреши геопозицию в Настройках")
                    .font(Theme.Typo.subhead)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                Button("Открыть Настройки") {
                    Haptics.selection()
                    openSystemSettings()
                }
                .buttonStyle(SecondaryButton())

            case .notDetermined:
                Button("Разрешить геопозицию") {
                    Haptics.selection()
                    location.requestAuthorization()
                }
                .buttonStyle(SecondaryButton())

            case .authorized:
                Toggle(isOn: trackingBinding) {
                    Text("Отслеживать скорость")
                        .font(Theme.Typo.subhead)
                        .foregroundStyle(Theme.Color.textSecondary)
                }
                .tint(Theme.Color.accent)

                if let minutes = location.estimatedDelayMinutes {
                    HStack(spacing: Theme.Space.xs) {
                        Text("Отставание:")
                            .font(Theme.Typo.subhead)
                            .foregroundStyle(Theme.Color.textSecondary)
                        Text(TripFormat.signedMinutes(minutes))
                            .font(Theme.Typo.headline)
                            .foregroundStyle(estimateColor(minutes))
                            .monospacedDigit()
                        Spacer(minLength: 0)
                    }
                }

                Text("Считается по скорости поезда, нужен сигнал GPS")
                    .font(Theme.Typo.footnote)
                    .foregroundStyle(Theme.Color.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Chip

    @ViewBuilder
    private var chip: some View {
        if location.authorization == .authorized {
            if let minutes = location.estimatedDelayMinutes {
                Chip(
                    text: "По GPS",
                    symbol: "location.fill",
                    tone: .accent,
                    onTap: { onApplyEstimate(minutes) }
                )
            } else {
                Chip(text: "По GPS", symbol: "location", tone: .neutral)
            }
        } else {
            Chip(text: "По GPS · скоро", symbol: "lock.fill", tone: .neutral)
        }
    }

    // MARK: Helpers

    private func estimateColor(_ minutes: Int) -> Color {
        if minutes > 0 { return Theme.Color.late }
        if minutes < 0 { return Theme.Color.accent }
        return Theme.Color.ok
    }

    private var trackingBinding: Binding<Bool> {
        Binding(
            get: { location.isTracking },
            set: { isOn in
                Haptics.selection()
                if isOn {
                    location.start()
                } else {
                    location.stop()
                }
            }
        )
    }

    private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}
