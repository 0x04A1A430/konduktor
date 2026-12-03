import SwiftUI

/// Закрываемая подсказка. Факт закрытия хранится в `@AppStorage` по переданному ключу.
struct HintCard: View {
    let title: String
    let message: String
    let symbol: String

    @AppStorage private var isDismissed: Bool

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
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.inner, style: .continuous)
        return HStack(alignment: .top, spacing: Theme.Space.m) {
            IconBadge(symbol: symbol)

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
                    .font(Theme.Typo.caption)
                    .foregroundStyle(Theme.Color.textTertiary)
                    .frame(width: Theme.Space.xxl, height: Theme.Space.xxl)
                    .contentShape(Rectangle().inset(by: -10))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Скрыть подсказку")
        }
        .padding(Theme.Space.l)
        .background(
            ZStack {
                shape.fill(Theme.Color.surface2)
                shape.fill(Theme.Fill.card)
            }
        )
        .clipShape(shape)
        .overlay(shape.strokeBorder(Theme.Color.stroke, lineWidth: 1))
        .transition(.opacity.combined(with: .scale(scale: 0.98)))
    }
}
