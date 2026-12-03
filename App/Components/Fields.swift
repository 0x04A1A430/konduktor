import SwiftUI

// MARK: - Metrics

private enum FieldMetrics {
    static let height: CGFloat = Theme.Metric.fieldHeight
    static let radius: CGFloat = Theme.Radius.field
    static let padding: CGFloat = 12
    static let border: CGFloat = 1
    static let focusStroke: CGFloat = 1.5
    static let labelSpacing: CGFloat = 6
    static let editorMinHeight: CGFloat = 96
    static let editorHorizontalInset: CGFloat = 6
    static let editorTopInset: CGFloat = 6
    static let label = Theme.Typo.caption
}

// MARK: - Field chrome

private struct StyledFieldModifier: ViewModifier {
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: FieldMetrics.radius, style: .continuous)
        return content
            .padding(.horizontal, FieldMetrics.padding)
            .padding(.vertical, FieldMetrics.padding)
            .frame(maxWidth: .infinity, minHeight: FieldMetrics.height, alignment: .leading)
            .background(shape.fill(Theme.Color.field))
            .clipShape(shape)
            .overlay(shape.strokeBorder(Theme.Color.outlineVariant, lineWidth: FieldMetrics.border))
    }
}

extension View {
    /// Единая «коробка» поля: surfaceContainerHighest-заливка (field), r12, высота 44.
    func styledField() -> some View {
        modifier(StyledFieldModifier())
    }
}

// MARK: - LabeledField

/// Поле с подписью сверху и рамкой, которая подсвечивается по фокусу.
struct LabeledField<Content: View>: View {
    private let title: String
    private let content: Content
    private var isFocused: FocusState<Bool>.Binding

    init(
        title: String,
        isFocused: FocusState<Bool>.Binding,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.isFocused = isFocused
        self.content = content()
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: FieldMetrics.radius, style: .continuous)
        let focused = isFocused.wrappedValue
        return VStack(alignment: .leading, spacing: FieldMetrics.labelSpacing) {
            Text(LocalizedStringKey(title))
                .font(FieldMetrics.label)
                .foregroundStyle(Theme.Color.textSecondary)

            content
                .font(Theme.Typo.body)
                .foregroundStyle(Theme.Color.textPrimary)
                .tint(Theme.Color.primary)
                .focused(isFocused)
                .padding(.horizontal, FieldMetrics.padding)
                .padding(.vertical, FieldMetrics.padding)
                .frame(maxWidth: .infinity, minHeight: FieldMetrics.height, alignment: .leading)
                .background(shape.fill(Theme.Color.field))
                .clipShape(shape)
                .overlay(
                    shape.strokeBorder(
                        focused ? Theme.Color.primary : Theme.Color.outlineVariant,
                        lineWidth: focused ? FieldMetrics.focusStroke : FieldMetrics.border
                    )
                )
                .animation(.easeOut(duration: 0.15), value: focused)
        }
    }
}

// MARK: - StationNoteEditor

/// Многострочная заметка по станции с плейсхолдером.
struct StationNoteEditor: View {
    @Binding var text: String
    @FocusState private var isFocused: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: FieldMetrics.radius, style: .continuous)
        let focused = isFocused
        return ZStack(alignment: .topLeading) {
            TextEditor(text: $text)
                .focused($isFocused)
                .font(Theme.Typo.body)
                .foregroundStyle(Theme.Color.textPrimary)
                .tint(Theme.Color.primary)
                .scrollContentBackground(.hidden)
                .background(Color.clear)
                .padding(.horizontal, FieldMetrics.editorHorizontalInset)
                .padding(.vertical, FieldMetrics.editorTopInset)

            if text.isEmpty {
                Text("Например: стоп-кран у третьего вагона")
                    .font(Theme.Typo.body)
                    .foregroundStyle(Theme.Color.textTertiary)
                    .padding(.horizontal, FieldMetrics.padding)
                    .padding(.vertical, FieldMetrics.padding)
                    .allowsHitTesting(false)
            }
        }
        .frame(maxWidth: .infinity, minHeight: FieldMetrics.editorMinHeight, alignment: .topLeading)
        .background(shape.fill(Theme.Color.field))
        .clipShape(shape)
        .overlay(
            shape.strokeBorder(
                focused ? Theme.Color.primary : Theme.Color.outlineVariant,
                lineWidth: focused ? FieldMetrics.focusStroke : FieldMetrics.border
            )
        )
        .animation(.easeOut(duration: 0.15), value: focused)
    }
}
