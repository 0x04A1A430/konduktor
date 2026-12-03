import SwiftUI

// MARK: - AppMark

/// Знак приложения: графитовый тайл 20×20 (r5) с янтарным вагоном анфас.
/// Рисуется фигурами — без ассетов, теней и градиентов, поэтому одинаково
/// резок на 20 pt и на 28 pt. Все размеры заданы в базовых единицах тайла
/// (20 pt) и умножаются на `size / 20`.
struct AppMark: View {
    /// Сторона тайла: 20 — базовый размер, 22 — шапка рейса.
    var size: CGFloat = 20
    /// Цвет вагона; тайл всегда графитовый.
    var tint: Color = Ink.amber

    /// Два литерала знака: графит тайла и янтарь вагона.
    private enum Ink {
        static let graphite = Color(hex: 0x1A1C21)
        static let amber = Color(hex: 0xE3B267)
    }

    /// Всё в координатах тайла 20 pt.
    private enum Metrics {
        static let tile: CGFloat = 20
        static let tileRadius: CGFloat = 5

        /// Корпус: контур 1.2, чуть выше центра тайла.
        static let bodyWidth: CGFloat = 13.2
        static let bodyHeight: CGFloat = 11.4
        static let bodyRadius: CGFloat = 3
        static let bodyStroke: CGFloat = 1.2
        static let bodyOffset: CGFloat = -0.3

        /// Лобовое стекло: по центру кабины, под кромкой крыши.
        static let windWidth: CGFloat = 7.6
        static let windHeight: CGFloat = 2.2
        static let windRadius: CGFloat = 1
        static let windOffset: CGFloat = -3.1

        /// Полоса ливреи под стеклом: 3 pt, почти на всю ширину корпуса.
        static let stripeWidth: CGFloat = 9.4
        static let stripeHeight: CGFloat = 3
        static let stripeRadius: CGFloat = 0.6
        static let stripeOffset: CGFloat = 0.9

        /// Две фары 2.5 pt внизу, над нижней кромкой корпуса.
        static let lampWidth: CGFloat = 2.5
        static let lampHeight: CGFloat = 1.6
        static let lampRadius: CGFloat = 0.8
        static let lampGap: CGFloat = 1.9
        static let lampOffset: CGFloat = 3.5
    }

    private var unit: CGFloat { size / Metrics.tile }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: Metrics.tileRadius * unit, style: .continuous)
                .fill(Ink.graphite)

            railcar
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    /// Вагон: корпус-контур, стекло, полоса ливреи, две фары.
    private var railcar: some View {
        ZStack {
            RoundedRectangle(cornerRadius: Metrics.bodyRadius * unit, style: .continuous)
                .strokeBorder(tint, lineWidth: Metrics.bodyStroke * unit)
                .frame(
                    width: Metrics.bodyWidth * unit,
                    height: Metrics.bodyHeight * unit
                )

            windscreen
            stripe
            headlights
        }
        .offset(y: Metrics.bodyOffset * unit)
    }

    private var windscreen: some View {
        RoundedRectangle(cornerRadius: Metrics.windRadius * unit, style: .continuous)
            .fill(tint)
            .frame(width: Metrics.windWidth * unit, height: Metrics.windHeight * unit)
            .offset(y: Metrics.windOffset * unit)
    }

    private var stripe: some View {
        RoundedRectangle(cornerRadius: Metrics.stripeRadius * unit, style: .continuous)
            .fill(tint)
            .frame(width: Metrics.stripeWidth * unit, height: Metrics.stripeHeight * unit)
            .offset(y: Metrics.stripeOffset * unit)
    }

    private var headlights: some View {
        HStack(spacing: Metrics.lampGap * unit) {
            lamp
            lamp
        }
        .offset(y: Metrics.lampOffset * unit)
    }

    private var lamp: some View {
        RoundedRectangle(cornerRadius: Metrics.lampRadius * unit, style: .continuous)
            .fill(tint)
            .frame(width: Metrics.lampWidth * unit, height: Metrics.lampHeight * unit)
    }
}
