import SwiftUI

// MARK: - SegmentedBar

/// Сегментированный контрол M3:
/// дорожка `surfaceContainerHighest` r10 h32, выбранный сегмент —
/// `surfaceContainerLow` + 1pt `outline`, r8.
/// `floating: true` — контрол парит над контентом и на iOS 26 получает стекло
/// (`Theme.Glass.controls`), ниже — плоская поверхность.
/// Размер подписи и предел сжатия задаются вызывающим экраном: у плотных
/// контролов (режим времени) подпись 12 pt вместо 13 pt.
struct SegmentedBar<Item: Hashable>: View {
    let items: [Item]
    @Binding var selection: Item
    var floating: Bool
    var labelSize: CGFloat
    var minScale: CGFloat
    private let title: (Item) -> String

    init(
        items: [Item],
        selection: Binding<Item>,
        floating: Bool = false,
        labelSize: CGFloat = SegmentedBarMetrics.labelSize,
        minScale: CGFloat = SegmentedBarMetrics.minScale,
        title: @escaping (Item) -> String
    ) {
        self.items = items
        self._selection = selection
        self.floating = floating
        self.labelSize = labelSize
        self.minScale = minScale
        self.title = title
    }

    var body: some View {
        let track = RoundedRectangle(cornerRadius: SegmentedBarMetrics.radius, style: .continuous)
        let content = HStack(spacing: 0) {
            ForEach(items, id: \.self) { item in
                segment(item)
            }
        }
        .padding(SegmentedBarMetrics.inset)
        .frame(height: SegmentedBarMetrics.height)
        .clipShape(track)
        .animation(.easeInOut(duration: SegmentedBarMetrics.animation), value: selection)

        return content
            .modifier(SegmentTrack(shape: track, floating: floating))
    }

    private func segment(_ item: Item) -> some View {
        let isSelected = item == selection
        let pill = RoundedRectangle(cornerRadius: SegmentedBarMetrics.pillRadius, style: .continuous)

        return Button {
            guard !isSelected else { return }
            Haptics.selection()
            selection = item
        } label: {
            Text(LocalizedStringKey(title(item)))
                .font(.system(size: labelSize, weight: .semibold))
                .foregroundStyle(
                    isSelected ? Theme.Color.textPrimary : Theme.Color.textSecondary
                )
                .lineLimit(1)
                .minimumScaleFactor(minScale)
                .allowsTightening(true)
                .frame(maxWidth: .infinity)
                .frame(height: SegmentedBarMetrics.height - SegmentedBarMetrics.inset * 2)
                .background {
                    if isSelected {
                        pill
                            .fill(Theme.Color.surfaceContainerLow)
                            .overlay(pill.strokeBorder(Theme.Color.outline, lineWidth: 1))
                    }
                }
                .contentShape(pill)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(LocalizedStringKey(title(item))))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Track

/// Дорожка сегментов: стекло у плавающего контрола, иначе surfaceContainerHighest.
private struct SegmentTrack<S: InsettableShape>: ViewModifier {
    let shape: S
    let floating: Bool

    func body(content: Content) -> some View {
        if floating {
            content.modifier(Theme.Glass.controls(in: shape, interactive: false))
        } else {
            content.background(shape.fill(Theme.Color.surfaceContainerHighest))
        }
    }
}

// MARK: - Metrics

/// Статические размеры вне генерик-типа: Swift не разрешает
/// статические хранимые свойства внутри генерик-структур.
private enum SegmentedBarMetrics {
    static let height: CGFloat = Theme.Metric.segmentHeight
    static let inset: CGFloat = 2
    static let radius: CGFloat = Theme.Radius.md
    static let pillRadius: CGFloat = Theme.Radius.sm
    static let animation: Double = 0.2
    /// Подпись по умолчанию: 13 pt, как `Theme.Typo.subhead` с весом semibold.
    static let labelSize: CGFloat = 13
    static let minScale: CGFloat = 0.75
}
