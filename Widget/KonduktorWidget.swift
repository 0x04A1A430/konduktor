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
        .configurationDisplayName("Konduktor")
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
        .configurationDisplayName("Konduktor — экран блокировки")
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
            .activitySystemActionForegroundColor(QuietCards.accent)
        } dynamicIsland: { context in
            DynamicIsland {
                // Ведущая зона: только иконка, 14pt — номер поезда живёт в баннере.
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: "tram.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(QuietCards.accent)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                // Замыкающая зона: подпись статуса, без дублирования таймера.
                DynamicIslandExpandedRegion(.trailing) {
                    Text(statusText(context.state))
                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                        .foregroundStyle(statusColor(context.state))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }

                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(context.state.stationName)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(QuietCards.textPrimary)
                            .lineLimit(1)
                            .truncationMode(.tail)

                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            // Единый DigitText: ширина 118 зафиксирована под «1:02:33».
                            DigitText(
                                date: context.state.eventDate,
                                slot: .islandExpanded,
                                color: QuietCards.accent
                            )

                            Spacer(minLength: 8)

                            Text(TripFormat.clock(context.state.eventDate, in: .current))
                                .font(.system(size: 12, weight: .regular).monospacedDigit())
                                .foregroundStyle(QuietCards.textSecondary)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }

                        QuietProgressBar(value: context.state.progress, height: 3)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                }
            } compactLeading: {
                Image(systemName: "tram.fill")
                    .foregroundStyle(QuietCards.accent)
            } compactTrailing: {
                DigitText(
                    date: context.state.eventDate,
                    slot: .islandCompact,
                    color: QuietCards.accent
                )
            } minimal: {
                Image(systemName: "tram.fill")
                    .foregroundStyle(QuietCards.accent)
            }
            .keylineTint(QuietCards.accent)
        }
    }

    /// Подпись статуса: опоздание — числом, иначе фаза рейса.
    private func statusText(_ state: TripActivityAttributes.ContentState) -> LocalizedStringKey {
        if state.delayMinutes > 0 { return "Опаздывает +\(state.delayMinutes) мин" }
        if state.delayMinutes < 0 { return "Впереди −\(abs(state.delayMinutes)) мин" }
        return LocalizedStringKey(state.phaseLabel)
    }

    private func statusColor(_ state: TripActivityAttributes.ContentState) -> Color {
        if state.delayMinutes > 0 { return QuietCards.error }
        if state.delayMinutes < 0 { return QuietCards.ok }
        return QuietCards.textSecondary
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
