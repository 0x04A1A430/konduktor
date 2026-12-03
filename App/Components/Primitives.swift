import SwiftUI

// MARK: - Rule

/// Волосяная горизонтальная линия на всю ширину панели, без отступов.
struct Rule: View {
    var color: Color = Theme.Color.borderSubtle
    var height: CGFloat = 1

    var body: some View {
        Rectangle()
            .fill(color)
            .frame(height: height)
            .frame(maxWidth: .infinity)
    }
}

// MARK: - Panel

/// Карточка: bgSecondary + 1pt borderSubtle + r20 + поле 16. Без тени и градиента.
struct Panel<Content: View>: View {
    var padding: CGFloat = Theme.Space.card
    private let content: Content

    init(padding: CGFloat = Theme.Space.card, @ViewBuilder content: () -> Content) {
        self.padding = padding
        self.content = content()
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
        return content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(shape.fill(Theme.Color.bgSecondary))
            .clipShape(shape)
            .overlay(shape.strokeBorder(Theme.Color.borderSubtle, lineWidth: 1))
    }
}

// MARK: - SectionLabel

/// Мелкая капс-подпись блока: 11 / 500, tracking 0.6, с необязательным значением справа.
struct SectionLabel: View {
    let title: String
    var value: String?

    init(_ title: String, value: String? = nil) {
        self.title = title
        self.value = value
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
            Text(LocalizedStringKey(title))
                .font(Theme.Typo.caption)
                .textCase(.uppercase)
                .tracking(Theme.Metric.captionTracking)
                .foregroundStyle(Theme.Color.textTertiary)

            Spacer(minLength: 0)

            if let value {
                Text(LocalizedStringKey(value))
                    .font(Theme.Typo.data)
                    .foregroundStyle(Theme.Color.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - DataPair

/// Пара «подпись / значение»: мелкая капс-подпись и табличное число, по левому краю.
struct DataPair: View {
    let label: String
    let value: String

    init(label: String, value: String) {
        self.label = label
        self.value = value
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            Text(LocalizedStringKey(label))
                .font(Theme.Typo.caption)
                .textCase(.uppercase)
                .tracking(Theme.Metric.captionTracking)
                .foregroundStyle(Theme.Color.textTertiary)

            Text(LocalizedStringKey(value))
                .font(Theme.Typo.data)
                .foregroundStyle(Theme.Color.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - BarChip

/// Контейнер текущей строки: полоса 3pt accent слева + тихая accentSubtle заливка,
/// мягкое скругление inner. Без тени.
struct BarChip<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.inner, style: .continuous)
        return HStack(spacing: 0) {
            Rectangle()
                .fill(Theme.Color.bar)
                .frame(width: BarChipMetrics.barWidth)

            content
                .padding(.leading, BarChipMetrics.leadingInset)
                .padding(.vertical, BarChipMetrics.verticalInset)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.Color.wash)
        .clipShape(shape)
    }
}

// MARK: - BarChip metrics

private enum BarChipMetrics {
    static let barWidth: CGFloat = 3
    static let leadingInset: CGFloat = Theme.Space.l
    static let verticalInset: CGFloat = Theme.Space.s
}
