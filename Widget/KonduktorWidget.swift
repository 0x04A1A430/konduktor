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
        .configurationDisplayName("Рейс")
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
        .configurationDisplayName("Рейс — экран блокировки")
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
                // Левая зона: транспорт и номер поезда, без станции.
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 4) {
                        Image(systemName: "tram.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Color(hex: context.state.accentHex))

                        Text(context.attributes.trainNumber)
                            .font(.system(size: 12, weight: .medium).monospacedDigit())
                            .foregroundStyle(QuietCards.textSecondary)
                            .lineLimit(1)
                    }
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                }

                // Правая зона: подпись «ДО ПРИБЫТИЯ / ДО ОТПРАВЛЕНИЯ / ДО КОНЦА
                // РЕЙСА» и таймер в слоте 96pt. Нижней зоны нет: остров
                // читается компактной строкой, а не панелью во всю ширину.
                DynamicIslandExpandedRegion(.trailing) {
                    TimelineView(.periodic(from: .now, by: 15)) { timeline in
                        expandedTrailing(at: timeline.date, state: context.state)
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                }
            } compactLeading: {
                Image(systemName: "tram.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(hex: context.state.accentHex))
            } compactTrailing: {
                Text(context.state.eventDate, style: .timer)
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Color(hex: context.state.accentHex))
                    .frame(width: 54, alignment: .trailing)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .layoutPriority(2)
            } minimal: {
                Image(systemName: "tram.fill")
                    .foregroundStyle(Color(hex: context.state.accentHex))
            }
            .keylineTint(Color(hex: context.state.accentHex))
        }
    }

    // MARK: Expanded trailing

    /// Подпись и таймер раскрытого острова. Когда данные протухли, подпись
    /// убираем и гасим цифры: станция на экране уже не текущая.
    @ViewBuilder
    private func expandedTrailing(
        at date: Date,
        state: TripActivityAttributes.ContentState
    ) -> some View {
        let stale = TripActivityStaleness.isStale(eventDate: state.eventDate, at: date)
        let accent = Color(hex: state.accentHex)

        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if !stale {
                Text(TripActivityStaleness.timerLabel(for: state.phase))
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(0.6)
                    .foregroundStyle(QuietCards.textTertiary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }

            if stale {
                Text("—")
                    .font(.system(size: 24, weight: .semibold).monospacedDigit())
                    .foregroundStyle(QuietCards.textTertiary)
                    .frame(width: 96, alignment: .trailing)
                    .lineLimit(1)
            } else {
                Text(state.eventDate, style: .timer)
                    .font(.system(size: 24, weight: .semibold).monospacedDigit())
                    .foregroundStyle(accent)
                    .frame(width: 96, alignment: .trailing)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .layoutPriority(2)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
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
