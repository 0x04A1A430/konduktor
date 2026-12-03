import SwiftUI

/// Закрываемая подсказка: карточка surfaceContainer, r16, 1pt outlineVariant, поле 12.
/// Факт закрытия хранится в `@AppStorage` по переданному ключу.
struct HintCard: View {
    let title: String
    let message: String
    let symbol: String

    @AppStorage private var isDismissed: Bool

    private enum Metrics {
        static let padding: CGFloat = Theme.Space.card
        static let iconSize: CGFloat = 18
        static let spacing: CGFloat = Theme.Space.l
        static let closeSize: CGFloat = 28
    }

    init(
        title: String,
        message: String,
        symbol: String = "sparkles",
        storageKey: String
    ) {
        self.title = title
        self.message = message
        self.symbol = symbol
        self._isDismissed = AppStorage(wrappedValue: false, storageKey)
    }

    var body: some View {
        if !isDismissed {
            card
        }
    }

    private var card: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
        return HStack(alignment: .top, spacing: Metrics.spacing) {
            Image(systemName: symbol)
                .font(.system(size: Metrics.iconSize, weight: .regular))
                .foregroundStyle(Theme.Color.accentText)
                .frame(width: Metrics.iconSize, height: Metrics.iconSize)

            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                Text(LocalizedStringKey(title))
                    .font(Theme.Typo.subhead.weight(.semibold))
                    .foregroundStyle(Theme.Color.textPrimary)

                Text(LocalizedStringKey(message))
                    .font(Theme.Typo.footnote)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                Haptics.selection()
                withAnimation(.easeOut(duration: 0.2)) {
                    isDismissed = true
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.Color.textTertiary)
                    .frame(width: Metrics.closeSize, height: Metrics.closeSize)
                    .contentShape(Rectangle().inset(by: -10))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Скрыть подсказку")
        }
        .padding(Metrics.padding)
        .background(shape.fill(Theme.Color.surfaceContainer))
        .clipShape(shape)
        .overlay(shape.strokeBorder(Theme.Color.outlineVariant, lineWidth: 1))
        .transition(.opacity)
    }
}
