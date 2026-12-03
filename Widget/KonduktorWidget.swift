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
            .padding(14)
            .activityBackgroundTint(Theme.Color.bgBottom)
            .activitySystemActionForegroundColor(Theme.Color.accent)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        Image(systemName: "tram.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.Color.accent)
                        Text(context.attributes.trainNumber)
                            .font(.system(size: 13, weight: .semibold).monospacedDigit())
                            .foregroundStyle(Theme.Color.textSecondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                DynamicIslandExpandedRegion(.trailing) {
                    Text(delayLabel(context.state.delayMinutes))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(delayColor(context.state.delayMinutes))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }

                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(context.state.stationName)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.Color.textPrimary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(context.state.eventDate, style: .timer)
                                .font(.system(size: 26, weight: .semibold, design: .rounded).monospacedDigit())
                                .foregroundStyle(Theme.Color.accent)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                                .frame(width: 132, alignment: .leading)
                            Spacer(minLength: 0)
                            Text(context.state.phaseLabel)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Theme.Color.textTertiary)
                                .lineLimit(1)
                        }
                        ProgressView(value: clamped(context.state.progress))
                            .progressViewStyle(.linear)
                            .tint(Theme.Color.accent)
                    }
                }
            } compactLeading: {
                Image(systemName: "tram.fill")
                    .foregroundStyle(Theme.Color.accent)
            } compactTrailing: {
                Text(context.state.eventDate, style: .timer)
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(width: 52, alignment: .trailing)
            } minimal: {
                Image(systemName: "tram.fill")
                    .foregroundStyle(Theme.Color.accent)
            }
            .keylineTint(Theme.Color.accent)
        }
    }

    private func clamped(_ value: Double) -> Double {
        min(max(value, 0), 1)
    }

    private func delayLabel(_ minutes: Int) -> LocalizedStringKey {
        if minutes > 0 { return "Опаздывает +\(minutes) мин" }
        if minutes < 0 { return "Впереди −\(abs(minutes)) мин" }
        return "По графику"
    }

    private func delayColor(_ minutes: Int) -> Color {
        if minutes > 0 { return Theme.Color.late }
        if minutes < 0 { return Theme.Color.accent }
        return Theme.Color.ok
    }
}

@available(iOS 16.2, *)
struct TripLiveActivityLockView: View {
    let state: TripActivityAttributes.ContentState
    let attributes: TripActivityAttributes

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "tram.fill")
                .font(.system(size: 22, weight: .regular))
                .foregroundStyle(Theme.Color.accent)

            VStack(alignment: .leading, spacing: 2) {
                Text(attributes.routeTitle)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.Color.textTertiary)
                    .lineLimit(1)
                Text(state.stationName)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.Color.textPrimary)
                    .lineLimit(1)
                ProgressView(value: min(max(state.progress, 0), 1))
                    .progressViewStyle(.linear)
                    .tint(Theme.Color.accent)
            }

            Spacer(minLength: 8)

            Text(state.eventDate, style: .timer)
                .font(.system(size: 28, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(Theme.Color.accent)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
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
