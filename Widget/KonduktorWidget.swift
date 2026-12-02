import WidgetKit
import SwiftUI

struct KonduktorEntry: TimelineEntry {
    let date: Date
}

struct KonduktorProvider: TimelineProvider {
    func placeholder(in context: Context) -> KonduktorEntry {
        KonduktorEntry(date: Date())
    }

    func getSnapshot(in context: Context, completion: @escaping (KonduktorEntry) -> Void) {
        completion(KonduktorEntry(date: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<KonduktorEntry>) -> Void) {
        completion(Timeline(entries: [KonduktorEntry(date: Date())], policy: .after(Date().addingTimeInterval(900))))
    }
}

struct KonduktorWidgetView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("KONDUKTOR")
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.8)
                .foregroundStyle(Theme.Color.accent)
            Spacer(minLength: 0)
            Text("Нет рейса")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.Color.textPrimary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(14)
        .widgetBackground()
    }
}

extension View {
    @ViewBuilder
    func widgetBackground() -> some View {
        if #available(iOS 17.0, *) {
            containerBackground(for: .widget) { Theme.Color.surface }
        } else {
            background(Theme.Color.surface)
        }
    }
}

struct KonduktorWidget: Widget {
    let kind: String = "KonduktorWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: KonduktorProvider()) { _ in
            KonduktorWidgetView()
        }
        .configurationDisplayName("Konduktor")
        .description("Время до станции")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct KonduktorWidgetBundle: WidgetBundle {
    var body: some Widget {
        KonduktorWidget()
    }
}
