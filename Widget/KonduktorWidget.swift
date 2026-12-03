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
                // Замыкающая зона: только опоздание, без дублирования таймера.
                DynamicIslandExpandedRegion(.trailing) {
                    DelayText(
                        minutes: context.state.delayMinutes,
                        size: 12,
                        onAccent: Color(hex: context.state.onAccentHex)
                    )
                    .frame(maxWidth: .infinity, alignment: .trailing)
                }

                // Нижняя зона во всю ширину: одна строка «трамвай + номер … таймер
                // у правого края», ниже станция и плоский прогресс. Таймер живёт
                // в одном HStack с левым блоком, поэтому центрироваться не может.
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            HStack(spacing: 4) {
                                Image(systemName: "tram.fill")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(Color(hex: context.state.accentHex))

                                Text(context.attributes.trainNumber)
                                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                                    .foregroundStyle(QuietCards.textSecondary)
                                    .lineLimit(1)
                            }

                            Spacer(minLength: 8)

                            Text(context.state.eventDate, style: .timer)
                                .font(.system(size: 24, weight: .semibold).monospacedDigit())
                                .foregroundStyle(Color(hex: context.state.accentHex))
                                .frame(minWidth: 96, alignment: .trailing)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                                .layoutPriority(2)
                        }

                        Text(context.state.stationName)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(QuietCards.textPrimary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .minimumScaleFactor(0.85)

                        QuietProgressBar(
                            value: context.state.progress,
                            height: 2,
                            track: QuietCards.track,
                            accent: Color(hex: context.state.accentHex)
                        )
                        .padding(.top, 1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                }
            } compactLeading: {
                HStack(spacing: 4) {
                    Image(systemName: "tram.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color(hex: context.state.accentHex))

                    Spacer(minLength: 0)
                }
            } compactTrailing: {
                HStack(spacing: 0) {
                    Spacer(minLength: 0)

                    Text(context.state.eventDate, style: .timer)
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Color(hex: context.state.accentHex))
                        .frame(minWidth: 54, alignment: .trailing)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .layoutPriority(2)
                }
            } minimal: {
                Image(systemName: "tram.fill")
                    .foregroundStyle(Color(hex: context.state.accentHex))
            }
            .keylineTint(Color(hex: context.state.accentHex))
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
