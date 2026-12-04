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
            // Фон рисует сама вью: карточка 22pt с отступами 12/6. Системный
            // тинт залил бы баннер во всю ширину, и карточка пропала бы.
            .activityBackgroundTint(.clear)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: "tram.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color(hex: context.state.accentHex))
                }

                DynamicIslandExpandedRegion(.center) {
                    ticking { date in
                        Text(stationName(for: context, at: date))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(QuietCards.textPrimary)
                            .lineLimit(1)
                    }
                }

                DynamicIslandExpandedRegion(.trailing) {
                    ticking { date in
                        countdown(for: context, at: date)
                            .font(.system(size: 22, weight: .semibold).monospacedDigit())
                            .lineLimit(1)
                            .fixedSize()
                    }
                }

                DynamicIslandExpandedRegion(.bottom) {
                    ticking { date in
                        let render = ActivityRenderState(
                            attributes: context.attributes,
                            state: context.state,
                            at: date
                        )
                        QuietProgressBar(
                            value: render.progress,
                            height: 2.5,
                            cornerRadius: 1.25,
                            track: QuietCards.track,
                            accent: render.isPaused
                                ? QuietCards.textTertiary
                                : Color(hex: context.state.accentHex)
                        )
                        .padding(.horizontal, 8)
                        .padding(.top, 4)
                    }
                }
            } compactLeading: {
                Image(systemName: "tram.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(hex: context.state.accentHex))
            } compactTrailing: {
                ticking { date in
                    countdown(for: context, at: date)
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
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

    // MARK: Regions

    /// Пересчёт региона раз в 30 с по расписанию из атрибутов: в блокировке
    /// система приложение не будит, и остров сам переключается на следующую
    /// станцию, когда событие прошло.
    private func ticking<Content: View>(
        @ViewBuilder _ content: @escaping (Date) -> Content
    ) -> some View {
        TimelineView(.periodic(from: .now, by: 30)) { timeline in
            content(timeline.date)
        }
    }

    /// Станция региона: текущая на стоянке, следующая в пути. Расписания нет —
    /// последняя известная из контента.
    private func stationName(
        for context: ActivityViewContext<TripActivityAttributes>,
        at date: Date
    ) -> String {
        let render = ActivityRenderState(
            attributes: context.attributes,
            state: context.state,
            at: date
        )
        return render.stationName.isEmpty ? context.attributes.routeTitle : render.stationName
    }

    /// Цифры региона. Секунды тикают внутри `Text(timerInterval:)`, поэтому
    /// тик 30 с не нужен; расписания нет — «—».
    @ViewBuilder
    private func countdown(
        for context: ActivityViewContext<TripActivityAttributes>,
        at date: Date
    ) -> some View {
        let render = ActivityRenderState(
            attributes: context.attributes,
            state: context.state,
            at: date
        )
        if render.isStale || render.eventDate.timeIntervalSince(date) <= 0.5 {
            Text("—")
                .foregroundStyle(QuietCards.textTertiary)
        } else {
            Text(timerInterval: Date.now...render.eventDate, countsDown: true)
                .foregroundStyle(Color(hex: context.state.accentHex))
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
