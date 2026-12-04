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
                            .foregroundColor(Color(hex: context.state.accentHex))
                        if !context.attributes.trainNumber.isEmpty {
                            Text(context.attributes.trainNumber)
                                .font(.system(size: 13, weight: .semibold).monospacedDigit())
                                .foregroundColor(QuietCards.textPrimary)
                                .lineLimit(1)
                        }
                    }
                }

                DynamicIslandExpandedRegion(.trailing) {
                    // Ширина фиксирована: остров не должен расти от «1:02:33»,
                    // а длинный текст ужимается масштабом. `fixedSize` здесь
                    // запрещён — он бы вернул обратное поведение.
                    countdown(for: context, at: Date.now)
                        .font(.system(size: 22, weight: .semibold).monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .frame(width: 92, alignment: .trailing)
                }

                DynamicIslandExpandedRegion(.bottom) {
                    let render = ActivityRenderState(
                        attributes: context.attributes,
                        state: context.state,
                        at: Date.now
                    )
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline, spacing: 0) {
                            Text(render.stationName.isEmpty ? context.attributes.routeTitle : render.stationName)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(QuietCards.textPrimary)
                                .lineLimit(1)

                            Spacer(minLength: 8)

                            Text("прибытие \(TripFormat.clock(render.eventDate, in: .current))")
                                .font(.system(size: 11, weight: .medium).monospacedDigit())
                                .foregroundColor(QuietCards.textTertiary)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }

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
                // Фиксированные рамки: остров не растягивается по тексту и
                // всегда остаётся компактной пилюлей.
                Image(systemName: "tram.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Color(hex: context.state.accentHex))
                    .frame(width: 16, height: 16)
            } compactTrailing: {
                countdown(for: context, at: Date.now)
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(width: 40, alignment: .trailing)
            } minimal: {
                Image(systemName: "tram.fill")
                    .foregroundColor(Color(hex: context.state.accentHex))
            }
            .keylineTint(Color(hex: context.state.accentHex))
        }
    }

    // MARK: Regions

    /// Станция региона: текущая на стоянке, следующая в пути. Расписания нет —
    /// последняя известная из контента.
    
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
        let remaining = render.eventDate.timeIntervalSince(date)
        if render.isStale || remaining <= 0 {
            return Text("—").foregroundColor(QuietCards.textSecondary)
        }
        return Text(timerInterval: Date.now...render.eventDate, countsDown: true)
            .foregroundColor(Color(hex: context.state.accentHex))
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
