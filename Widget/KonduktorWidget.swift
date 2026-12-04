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
            // Остров — отдельный тумблер: система не даёт убрать саму пилюлю,
            // но содержимое можно погасить, и она остаётся пустой.
            let islandOn = (AppGroup.defaults.object(forKey: "trip.island") as? Bool) ?? true

            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    if islandOn { HStack(spacing: 4) {
                        Image(systemName: "tram.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(Color(hex: context.state.accentHex))
                        if !context.attributes.trainNumber.isEmpty {
                            Text(context.attributes.trainNumber)
                                .font(.system(size: 13, weight: .semibold).monospacedDigit())
                                .foregroundColor(QuietCards.textPrimary)
                                .lineLimit(1)
                        }
                    } }
                }

                DynamicIslandExpandedRegion(.trailing) {
                    // Ширина фиксирована: остров не должен расти от «1:02:33»,
                    // а длинный текст ужимается масштабом. `fixedSize` здесь
                    // запрещён — он бы вернул обратное поведение.
                    if islandOn {
                        countdown(for: context, at: Date.now)
                            .font(.system(size: 22, weight: .semibold).monospacedDigit())
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .frame(width: 92, alignment: .trailing)
                    }
                }

                DynamicIslandExpandedRegion(.bottom) {
                    let now = Date.now
                    let render = ActivityRenderState(
                        attributes: context.attributes,
                        state: context.state,
                        at: now
                    )
                    if islandOn { VStack(alignment: .leading, spacing: 4) {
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
                                .minimumScaleFactor(0.8)
                        }

                        ActivityProgressBar(
                            state: context.state,
                            render: render,
                            date: now,
                            accent: Color(hex: context.state.accentHex),
                            height: 2.5
                        )
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 4)
                    } }
            } compactLeading: {
                // Фиксированные рамки: остров не растягивается по тексту и
                // всегда остаётся компактной пилюлей.
                if islandOn {
                    Image(systemName: "tram.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(Color(hex: context.state.accentHex))
                        .frame(width: 16, height: 16)
                }
            } compactTrailing: {
                if islandOn {
                    countdown(for: context, at: Date.now)
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(width: 40, alignment: .trailing)
                }
            } minimal: {
                Image(systemName: "tram.fill")
                    .foregroundColor(Color(hex: context.state.accentHex))
            }
            .keylineTint(Color(hex: context.state.accentHex))
        }
    }

    // MARK: Regions

    /// Таймер региона. Считается тем же `ActivityRenderState(at:)` и тем же
    /// правилом `ActivityCountdownText`, что и карточка блокировки: иначе
    /// остров и баннер в одну и ту же минуту показывали разные значения
    /// (остров замирал на «0:00», карточка пересчитывала минуты).
    ///
    /// Обычный текст, а не `Text(timerInterval:)` напрямую: системный
    /// интервальный текст в регионах Dynamic Island иногда не рисуется вовсе
    /// (остаётся пустая пилюля с одной иконкой). Само правило внутри решает,
    /// когда тикать, а когда писать «сейчас»/«—».
    private func countdown(
        for context: ActivityViewContext<TripActivityAttributes>,
        at date: Date
    ) -> some View {
        ActivityCountdownText(
            render: ActivityRenderState(
                attributes: context.attributes,
                state: context.state,
                at: date
            ),
            date: date,
            accent: Color(hex: context.state.accentHex)
        )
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
