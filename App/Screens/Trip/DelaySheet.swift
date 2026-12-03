import SwiftUI

// MARK: - Metrics

private enum DelaySheetMetrics {
    static let sheetHeight: CGFloat = 340
    static let buttonSize: CGFloat = Theme.Metric.buttonHeight
    static let buttonRadius: CGFloat = Theme.Radius.lg
    static let buttonSymbol = Font.system(size: 16, weight: .semibold)
    static let border: CGFloat = 1
    /// Центральное число: 48 / w700, табличные цифры.
    static let numberFont = Font.system(size: 48, weight: .bold).monospacedDigit()
    static let unitFont = Theme.Typo.subhead
    static let segmentHeight: CGFloat = 32
    static let segmentInset: CGFloat = 2
    static let firstHoldDelay: UInt64 = 400_000_000
    static let fastHoldDelay: UInt64 = 120_000_000
    static let fastHoldThreshold = 8
    static let minMinutes = -60
    static let maxMinutes = 180
    static let animation: Double = 0.2
}

// MARK: - DelaySheet

/// Лист отставания: −/+ с ускоренным удержанием и быстрые пресеты.
struct DelaySheet: View {
    let initialMinutes: Int
    let onApply: (Int) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var minutes: Int
    @State private var holdTask: Task<Void, Never>?
    @State private var isHolding = false

    init(initialMinutes: Int, onApply: @escaping (Int) -> Void) {
        self.initialMinutes = initialMinutes
        self.onApply = onApply
        _minutes = State(initialValue: initialMinutes)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Отставание поезда")
                .font(Theme.Typo.headline)
                .foregroundStyle(Theme.Color.textPrimary)
                .padding(.bottom, Theme.Space.m)

            Rule(height: Theme.Metric.hairline)

            modeSelector
                .padding(.top, Theme.Space.m)

            stepperRow
                .padding(.top, Theme.Space.xl)

            quickChips
                .padding(.top, Theme.Space.m)

            Spacer(minLength: 0)

            Rule(height: Theme.Metric.hairline)
                .padding(.bottom, Theme.Space.m)

            Button("Применить") {
                apply()
            }
            .buttonStyle(PrimaryButton())
        }
        .padding(Theme.Space.screen)
        .padding(.bottom, Theme.Space.s)
        .background(Theme.Color.sheet.ignoresSafeArea())
        .presentationDetents([.height(DelaySheetMetrics.sheetHeight)])
        .sheetBackground()
        .onDisappear {
            isHolding = false
            stopRepeating()
        }
    }

    // MARK: Mode

    /// Два режима одной плоской полосой: выбранный — surface с линией, GPS заблокирован.
    private var modeSelector: some View {
        HStack(spacing: DelaySheetMetrics.segmentInset) {
            Text("Вручную")
                .font(Theme.Typo.footnote.weight(.semibold))
                .foregroundStyle(Theme.Color.textPrimary)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .frame(height: DelaySheetMetrics.segmentHeight - DelaySheetMetrics.segmentInset * 2)
                .background(selectedThumb)

            HStack(spacing: Theme.Space.xs) {
                Image(systemName: "lock.fill")
                    .font(Theme.Typo.caption)
                Text("По GPS")
                    .font(Theme.Typo.footnote.weight(.semibold))
                Text("скоро")
                    .font(Theme.Typo.caption)
                    .foregroundStyle(Theme.Color.textTertiary)
            }
            .foregroundStyle(Theme.Color.textTertiary)
            .frame(maxWidth: .infinity)
            .frame(height: DelaySheetMetrics.segmentHeight - DelaySheetMetrics.segmentInset * 2)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("По GPS, скоро")
        }
        .padding(DelaySheetMetrics.segmentInset)
        .frame(height: DelaySheetMetrics.segmentHeight)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous)
                .fill(Theme.Color.inset)
        )
    }

    private var selectedThumb: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous)
        return shape
            .fill(Theme.Color.raised)
            .overlay(shape.strokeBorder(Theme.Color.line, lineWidth: 1))
    }

    // MARK: Stepper

    private var stepperRow: some View {
        HStack(spacing: Theme.Space.l) {
            holdButton(symbol: "minus") { step(-1) }

            VStack(spacing: 0) {
                Text(displayMinutes)
                    .font(DelaySheetMetrics.numberFont)
                    .foregroundStyle(tint)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    .animation(.easeOut(duration: DelaySheetMetrics.animation), value: minutes)
                Text("мин")
                    .font(DelaySheetMetrics.unitFont)
                    .foregroundStyle(Theme.Color.textSecondary)
            }
            .frame(maxWidth: .infinity)

            holdButton(symbol: "plus") { step(1) }
        }
        .frame(maxWidth: .infinity)
    }

    /// Квадрат 44 × 44, радиус 10: круги из прошлой версии — перебор скругления.
    private func holdButton(symbol: String, step: @escaping () -> Void) -> some View {
        let shape = RoundedRectangle(cornerRadius: DelaySheetMetrics.buttonRadius, style: .continuous)
        return Image(systemName: symbol)
            .font(DelaySheetMetrics.buttonSymbol)
            .foregroundStyle(Theme.Color.textPrimary)
            .frame(width: DelaySheetMetrics.buttonSize, height: DelaySheetMetrics.buttonSize)
            .background(shape.fill(Theme.Color.inset))
            .overlay(shape.strokeBorder(Theme.Color.line, lineWidth: 1))
            .contentShape(shape)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        guard !isHolding else { return }
                        isHolding = true
                        beginHold(step)
                    }
                    .onEnded { _ in
                        isHolding = false
                        stopRepeating()
                    }
            )
            .accessibilityAddTraits(.isButton)
    }

    // MARK: Chips

    private var quickChips: some View {
        HStack(spacing: Theme.Space.s) {
            ForEach(quickValues, id: \.self) { value in
                Chip(
                    text: chipTitle(value),
                    tone: minutes == value ? .accent : .neutral
                ) {
                    setMinutes(value)
                }
            }
        }
    }

    private var quickValues: [Int] {
        [-5, 0, 5, 10, 15, 30]
    }

    private func chipTitle(_ value: Int) -> String {
        if value == 0 { return "0" }
        return value > 0 ? "+\(value)" : "−\(abs(value))"
    }

    // MARK: Logic

    private var tint: Color {
        if minutes == 0 { return Theme.Color.ok }
        return minutes > 0 ? Theme.Color.late : Theme.Color.accent
    }

    private var displayMinutes: String {
        if minutes == 0 { return "0" }
        return minutes > 0 ? "+\(minutes)" : "−\(abs(minutes))"
    }

    private func setMinutes(_ value: Int) {
        minutes = clamp(value)
    }

    private func step(_ delta: Int) {
        minutes = clamp(minutes + delta)
    }

    private func clamp(_ value: Int) -> Int {
        min(DelaySheetMetrics.maxMinutes, max(DelaySheetMetrics.minMinutes, value))
    }

    private func beginHold(_ step: @escaping () -> Void) {
        stopRepeating()
        Haptics.selection()
        step()
        holdTask = Task { @MainActor in
            var interval = DelaySheetMetrics.firstHoldDelay
            var count = 1
            while !Task.isCancelled {
                do {
                    try await Task.sleep(nanoseconds: interval)
                } catch {
                    break
                }
                if Task.isCancelled { break }
                step()
                Haptics.selection()
                count += 1
                if count > DelaySheetMetrics.fastHoldThreshold {
                    interval = DelaySheetMetrics.fastHoldDelay
                }
            }
        }
    }

    private func stopRepeating() {
        holdTask?.cancel()
        holdTask = nil
    }

    private func apply() {
        stopRepeating()
        Haptics.impact()
        onApply(minutes)
        dismiss()
    }
}
