import SwiftUI

// MARK: - Metrics

private enum FieldMetrics {
    static let minHeight: CGFloat = Theme.Metric.rowHeight
    static let radius: CGFloat = Theme.Radius.inner
    static let padding: CGFloat = 14
    static let border: CGFloat = 1
    static let focusStroke: CGFloat = 1.5
    static let editorMinHeight: CGFloat = 120
    static let editorHorizontalInset: CGFloat = 5
    static let editorTopInset: CGFloat = 8
}

// MARK: - Field chrome

private struct StyledFieldModifier: ViewModifier {
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: FieldMetrics.radius, style: .continuous)
        return content
            .padding(.horizontal, FieldMetrics.padding)
            .padding(.vertical, FieldMetrics.padding)
            .frame(maxWidth: .infinity, minHeight: FieldMetrics.minHeight, alignment: .leading)
            .background(shape.fill(Theme.Color.surface3))
            .clipShape(shape)
            .overlay(shape.strokeBorder(Theme.Color.stroke, lineWidth: FieldMetrics.border))
    }
}

extension View {
    /// Единая «коробка» поля: inset-поверхность, радиус 16, мин. высота 52.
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
        return VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text(LocalizedStringKey(title))
                .font(Theme.Typo.caption)
                .tracking(Theme.Metric.sectionTracking)
                .foregroundStyle(Theme.Color.textSecondary)

            content
                .font(Theme.Typo.body)
                .foregroundStyle(Theme.Color.textPrimary)
                .tint(Theme.Color.accent)
                .focused(isFocused)
                .padding(.horizontal, FieldMetrics.padding)
                .padding(.vertical, FieldMetrics.padding)
                .frame(maxWidth: .infinity, minHeight: FieldMetrics.minHeight, alignment: .leading)
                .background(shape.fill(Theme.Color.surface3))
                .clipShape(shape)
                .overlay(
                    shape.strokeBorder(
                        focused ? Theme.Color.accent : Theme.Color.stroke,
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
                .tint(Theme.Color.accent)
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
        .background(shape.fill(Theme.Color.surface3))
        .clipShape(shape)
        .overlay(
            shape.strokeBorder(
                focused ? Theme.Color.accent : Theme.Color.stroke,
                lineWidth: focused ? FieldMetrics.focusStroke : FieldMetrics.border
            )
        )
        .animation(.easeOut(duration: 0.15), value: focused)
    }
}
