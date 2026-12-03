import Foundation
import WidgetKit
import SwiftUI
import ActivityKit
import Core

// MARK: - Deep link

/// `widgetURL` нужен, чтобы тап по виджету открывал приложение, а не только
/// расширял виджет. Схема `konduktor` объявлена в App/Info.plist (CFBundleURLTypes).
private enum WidgetDeepLink {
    static let trip = URL(string: "konduktor://trip")
}

// MARK: - Home / Lock screen widgets

struct KonduktorWidget: Widget {
    let kind: String = "KonduktorWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: KonduktorProvider()) { entry in
            KonduktorWidgetView(entry: entry)
                .widgetURL(WidgetDeepLink.trip)
        }
        .configurationDisplayName("Journey.")
        .description("Время до следующей станции")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct KonduktorLockWidget: Widget {
    let kind: String = "KonduktorLockWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: KonduktorProvider()) { entry in
            KonduktorLockWidgetView(entry: entry)
                .widgetURL(WidgetDeepLink.trip)
        }
        .configurationDisplayName("Journey. — экран блокировки")
        .description("Обратный отсчёт до станции на экране блокировки")
        .supportedFamilies([.accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

// MARK: - Live Activity (iOS 16.2+)

@available(iOS 16.2, *)
struct TripLiveActivityWidget: Widget {
    let kind: String = "TripLiveActivity"

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TripActivityAttributes.self) { context in
            TripLiveActivityLockView(
                state: context.state,
                attributes: context.attributes
            )
            .activityBackgroundTint(Theme.Color.elevated)
        } dynamicIsland: { context in
            DynamicIsland {
                // Левая зона: транспорт и номер поезда, единый кегль 13/15.
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        Image(systemName: "tram.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Color(hex: context.state.accentHex))

                        if let trainNumber = context.state.trainNumber, !trainNumber.isEmpty {
                            Text(trainNumber)
                                .font(.system(size: 15, weight: .semibold).monospacedDigit())
                                .foregroundStyle(QuietCards.textSecondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                    }
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                }

                // Правая зона: таймер в слоте 96pt, подпись — сразу за ним.
                // Ширину не растягиваем: `.frame(maxWidth: .infinity)` внутри
                // региона и давал пустое поле справа.
                DynamicIslandExpandedRegion(.trailing) {
                    TimelineView(.periodic(from: .now, by: 15)) { timeline in
                        expandedTrailing(at: timeline.date, state: context.state)
                    }
                }

                // Полоса прогресса — отдельной нижней зоной во всю ширину
                // острова: в пути растёт, на стоянке идёт назад.
                DynamicIslandExpandedRegion(.bottom) {
                    TimelineView(.periodic(from: .now, by: 15)) { timeline in
                        QuietProgressBar(
                            value: context.state.progressBarValue(at: timeline.date),
                            height: 3,
                            track: QuietCards.track,
                            accent: context.state.progressBarPaused
                                ? QuietCards.textTertiary
                                : Color(hex: context.state.accentHex)
                        )
                        .padding(.horizontal, 8)
                        .padding(.top, 6)
                    }
                }
            } compactLeading: {
                // Компакт несёт контекст: иконка транспорта и номер поезда.
                // Без растяжения — пилюлю по содержимому считает система.
                HStack(spacing: 4) {
                    Image(systemName: "tram.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color(hex: context.state.accentHex))

                    if let trainNumber = context.state.trainNumber, !trainNumber.isEmpty {
                        Text(trainNumber)
                            .font(.system(size: 13, weight: .semibold).monospacedDigit())
                            .foregroundStyle(QuietCards.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .fixedSize()
                    }
                }
                .padding(.leading, 0)
                .padding(.trailing, 0)
            } compactTrailing: {
                // Только таймер, без фиксированного слота: пилюля сжимается по
                // тексту. Когда событие прошло больше минуты назад — «—» вместо
                // счёта в плюс.
                TimelineView(.periodic(from: .now, by: 15)) { timeline in
                    compactTimer(at: timeline.date, state: context.state)
                }
            } minimal: {
                Image(systemName: "tram.fill")
                    .foregroundStyle(Color(hex: context.state.accentHex))
            }
            .keylineTint(Color(hex: context.state.accentHex))
        }
    }

    // MARK: Expanded trailing

    /// Таймер раскрытого острова и подпись фазы за ним. Когда данные
    /// протухли, подпись убираем и гасим цифры: станция на экране уже не
    /// текущая.
    @ViewBuilder
    private func expandedTrailing(
        at date: Date,
        state: TripActivityAttributes.ContentState
    ) -> some View {
        let stale = TripActivityStaleness.isStale(eventDate: state.eventDate, at: date)
        let accent = Color(hex: state.accentHex)

        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if stale {
                Text("—")
                    .font(.system(size: 26, weight: .semibold).monospacedDigit())
                    .foregroundStyle(QuietCards.textTertiary)
                    .lineLimit(1)
                    .frame(width: 96, alignment: .trailing)
            } else {
                Text(state.eventDate, style: .timer)
                    .font(.system(size: 26, weight: .semibold).monospacedDigit())
                    .foregroundStyle(accent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(width: 96, alignment: .trailing)
                    .layoutPriority(2)
            }

            if !stale {
                Text(TripActivityStaleness.timerLabel(for: state.phase))
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(0.6)
                    .foregroundStyle(QuietCards.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .fixedSize(horizontal: false, vertical: true)
                    .minimumScaleFactor(0.6)
                    .layoutPriority(0)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    // MARK: Compact trailing

    /// Компактный остров не должен держать пустую полосу справа: таймер идёт
    /// без фиксированного слота и жмётся к своему тексту (`.fixedSize`), ширину
    /// пилюли считает система. Слота 54pt здесь больше нет — он и оставлял
    /// пустое поле; джиттера нет, цифры табличные.
    @ViewBuilder
    private func compactTimer(
        at date: Date,
        state: TripActivityAttributes.ContentState
    ) -> some View {
        if TripActivityStaleness.isStale(eventDate: state.eventDate, at: date) {
            Text("—")
                .font(.system(size: 13, weight: .semibold).monospacedDigit())
                .foregroundStyle(QuietCards.textTertiary)
                .lineLimit(1)
                .fixedSize()
        } else {
            Text(state.eventDate, style: .timer)
                .font(.system(size: 13, weight: .semibold).monospacedDigit())
                .foregroundStyle(Color(hex: state.accentHex))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .fixedSize()
                .layoutPriority(2)
        }
    }
}

// MARK: - Bundle

@main
struct KonduktorWidgetBundle: WidgetBundle {
    var body: some Widget {
        KonduktorWidget()
        KonduktorLockWidget()
        if #available(iOS 16.2, *) {
            TripLiveActivityWidget()
        }
    }
}
