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
                    HStack(spacing: 4) {
                        Image(systemName: "tram.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Color(hex: context.state.accentHex))
                        if !context.attributes.trainNumber.isEmpty {
                            Text(context.attributes.trainNumber)
                                .font(.system(size: 13, weight: .semibold).monospacedDigit())
                                .foregroundStyle(QuietCards.textPrimary)
                                .lineLimit(1)
                        }
                    }
                }

                DynamicIslandExpandedRegion(.trailing) {
                    countdown(for: context, at: Date.now)
                        .font(.system(size: 22, weight: .semibold).monospacedDigit())
                        .lineLimit(1)
                        .fixedSize()
                }

                DynamicIslandExpandedRegion(.bottom) {
                    let render = ActivityRenderState(
                        attributes: context.attributes,
                        state: context.state,
                        at: Date.now
                    )
                    VStack(alignment: .leading, spacing: 4) {
                        Text(render.stationName.isEmpty ? context.attributes.routeTitle : render.stationName)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(QuietCards.textPrimary)
                            .lineLimit(1)

                        QuietProgressBar(
                            value: render.progress,
                            height: 2.5,
                            cornerRadius: 1.25,
                            track: QuietCards.track,
                            accent: render.isPaused
                                ? QuietCards.textTertiary
                                : Color(hex: context.state.accentHex)
                        )
                    }
                    .padding(.horizontal, 4)
                    .padding(.top, 2)
                }
            } compactLeading: {
                Image(systemName: "tram.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(hex: context.state.accentHex))
            } compactTrailing: {
                countdown(for: context, at: Date.now)
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                    .lineLimit(1)
                    .fixedSize()
            } minimal: {
                Image(systemName: "tram.fill")
                    .foregroundStyle(Color(hex: context.state.accentHex))
            }
            .keylineTint(Color(hex: context.state.accentHex))
        }
    }

    // MARK: Regions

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
    /// Таймер региона — обычный текст, без `Text(timerInterval:)`.
    ///
    /// Системный интервальный текст в регионах Dynamic Island иногда не рисуется
    /// вовсе (остаётся пустая пилюля с одной иконкой), поэтому считаем строку
    /// сами: минуты, при часе и больше — часы и минуты. Значение обновляется
    /// вместе с состоянием активности (смена станции, задержка).
    private func countdown(
        for context: ActivityViewContext<TripActivityAttributes>,
        at date: Date
    ) -> Text {
        let render = ActivityRenderState(
            attributes: context.attributes,
            state: context.state,
            at: date
        )
        guard !render.isStale else {
            return Text("—").foregroundColor(QuietCards.textTertiary)
        }
        let remaining = render.eventDate.timeIntervalSince(date)
        guard remaining > 0 else {
            return Text("—").foregroundColor(QuietCards.textTertiary)
        }
        let minutes = Int((remaining / 60).rounded(.down))
        let text: String
        if minutes >= 60 {
            text = "\(minutes / 60):" + String(format: "%02d", minutes % 60)
        } else if minutes >= 1 {
            text = "\(minutes)м"
        } else {
            text = "<1м"
        }
        return Text(text)
            .foregroundColor(Color(hex: context.state.accentHex))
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
