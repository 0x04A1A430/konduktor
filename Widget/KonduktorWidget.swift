import WidgetKit
import SwiftUI
import ActivityKit
import Core

// MARK: - Home / Lock screen widgets

struct KonduktorWidget: Widget {
    let kind: String = "KonduktorWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: KonduktorProvider()) { entry in
            KonduktorWidgetView(entry: entry)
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
        }
        .configurationDisplayName("Konduktor — экран блокировки")
        .description("Обратный отсчёт до станции на экране блокировки")
        .supportedFamilies([.accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

// MARK: - Live Activity (iOS 16.2+)

@available(iOS 16.2, *)
struct TripActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var stationName: String
        var nextEventDate: Date
        var progress: Double
        var delayMinutes: Int
    }

    var tripID: String
    var routeTitle: String
}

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
                            .foregroundStyle(Theme.Color.accent)
                        Text(context.attributes.routeTitle)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.Color.textSecondary)
                            .lineLimit(1)
                    }
                }

                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.state.nextEventDate, style: .timer)
                        .font(.system(size: 15, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Theme.Color.accent)
                        .frame(maxWidth: 64, alignment: .trailing)
                }

                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(context.state.stationName)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Theme.Color.textPrimary)
                                .lineLimit(1)
                            Spacer(minLength: 8)
                            Text(context.state.nextEventDate, style: .timer)
                                .font(.system(size: 28, weight: .semibold, design: .rounded).monospacedDigit())
                                .foregroundStyle(Theme.Color.accent)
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
                Text(context.state.nextEventDate, style: .timer)
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                    .frame(maxWidth: 54)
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

            Text(state.nextEventDate, style: .timer)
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
