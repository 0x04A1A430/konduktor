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
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: "tram.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color(hex: context.state.accentHex))
                }

                DynamicIslandExpandedRegion(.center) {
                    Text(context.state.stationName)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(QuietCards.textPrimary)
                        .lineLimit(1)
                }

                DynamicIslandExpandedRegion(.trailing) {
                    TimelineView(.periodic(from: .now, by: 1)) { timeline in
                        Text(TripCountdown.text(until: context.state.eventDate, now: timeline.date))
                            .font(.system(size: 22, weight: .semibold).monospacedDigit())
                            .foregroundStyle(Color(hex: context.state.accentHex))
                            .lineLimit(1)
                    }
                }

                DynamicIslandExpandedRegion(.bottom) {
                    QuietProgressBar(
                        value: context.state.progressBarValue(at: Date.now),
                        height: 2.5,
                        cornerRadius: 1.25,
                        track: QuietCards.track,
                        accent: context.state.progressBarPaused
                            ? QuietCards.textTertiary
                            : Color(hex: context.state.accentHex)
                    )
                    .padding(.horizontal, 8)
                    .padding(.top, 4)
                }
            } compactLeading: {
                Image(systemName: "tram.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(hex: context.state.accentHex))
            } compactTrailing: {
                TimelineView(.periodic(from: .now, by: 1)) { timeline in
                    Text(TripCountdown.text(until: context.state.eventDate, now: timeline.date))
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Color(hex: context.state.accentHex))
                        .lineLimit(1)
                        .fixedSize()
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
                Text(TripCountdown.text(until: state.eventDate, now: date))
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
            Text(TripCountdown.text(until: state.eventDate, now: date))
                .font(.system(size: 13, weight: .semibold).monospacedDigit())
                .foregroundStyle(Color(hex: state.accentHex))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .fixedSize()
                .layoutPriority(2)
        }
    }
}

// MARK: - Countdown text

/// Обратный отсчёт строкой: у системного `Text(timerInterval:)` в регионах
/// Dynamic Island бывали пустые кадры, поэтому считаем сами.
enum TripCountdown {
    static func text(until date: Date, now: Date) -> String {
        let seconds = Int(date.timeIntervalSince(now).rounded(.down))
        guard seconds > 0 else { return "—" }
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        let rest = seconds % 60
        if hours > 0 { return String(format: "%d:%02d:%02d", hours, minutes, rest) }
        return String(format: "%02d:%02d", minutes, rest)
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
