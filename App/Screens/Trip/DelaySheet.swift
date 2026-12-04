import SwiftUI

// MARK: - Metrics

private enum DelaySheetMetrics {
    static let sheetHeight: CGFloat = 340
    /// Круглые −/+: 52 pt, символ h2.
    static let buttonSize: CGFloat = 52
    static let buttonSymbol = Theme.Typo.title1
    static let border: CGFloat = 1
    /// Центральное число: 52 / w600, табличные цифры.
    static let numberFont = Font.system(size: 52, weight: .semibold).monospacedDigit()
    static let unitFont = Theme.Typo.subhead
    static let segmentHeight: CGFloat = 36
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
    @State private var mode: DelayInputMode = .manual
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
                .font(Theme.Typo.title1)
                .foregroundStyle(Theme.Color.textPrimary)
                .padding(.bottom, Theme.Space.l)

            Rule(color: Theme.Color.borderSubtle, height: Theme.Metric.hairline)

            modeSelector
                .padding(.top, Theme.Space.l)

            if mode == .manual {
                stepperRow
                    .padding(.top, Theme.Space.xl)

                quickChips
                    .padding(.top, Theme.Space.l)
            }

            Spacer(minLength: 0)

            if mode == .manual {
                Button("Применить") {
                    apply()
                }
                .buttonStyle(PrimaryButton())
            } else {
                DelayGPSPanel { estimate in
                    applyEstimate(estimate)
                }
            }
        }
        .padding(Theme.Space.xl)
        .padding(.bottom, Theme.Space.s)
        .background(Theme.Color.sheet.ignoresSafeArea())
        .presentationDetents([.height(DelaySheetMetrics.sheetHeight)])
        .sheetBackground()
        .onChangeCompat(of: mode) { _ in
            isHolding = false
            stopRepeating()
        }
        .onDisappear {
            isHolding = false
            stopRepeating()
        }
    }

    // MARK: Mode

    /// Два режима одним треком: выбранный — surface с линией.
    private var modeSelector: some View {
        HStack(spacing: DelaySheetMetrics.segmentInset) {
            segmentButton("Вручную", target: .manual)
            segmentButton("По GPS", target: .gps)
        }
        .padding(DelaySheetMetrics.segmentInset)
        .frame(height: DelaySheetMetrics.segmentHeight)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.inner, style: .continuous)
                .fill(Theme.Color.raised)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.inner, style: .continuous)
                .strokeBorder(Theme.Color.borderSubtle, lineWidth: DelaySheetMetrics.border)
        )
    }

    private func segmentButton(_ title: LocalizedStringKey, target: DelayInputMode) -> some View {
        Button {
            guard mode != target else { return }
            Haptics.selection()
            mode = target
        } label: {
            Text(title)
                .font(Theme.Typo.footnote.weight(.semibold))
                .foregroundStyle(mode == target ? Theme.Color.textPrimary : Theme.Color.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
                .frame(height: DelaySheetMetrics.segmentHeight - DelaySheetMetrics.segmentInset * 2)
                .background {
                    if mode == target { selectedThumb }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(mode == target ? [.isSelected] : [])
    }

    private var selectedThumb: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.inner, style: .continuous)
        return shape
            .fill(Theme.Color.surface)
            .overlay(shape.strokeBorder(Theme.Color.borderSubtle, lineWidth: DelaySheetMetrics.border))
    }

    // MARK: Stepper

    private var stepperRow: some View {
        HStack(spacing: Theme.Space.xl) {
            holdButton(symbol: "minus") { step(-1) }

            VStack(spacing: Theme.Space.xs) {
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

    /// Круг 52 pt: raised-заливка и hairline, палец точно попадает.
    private func holdButton(symbol: String, step: @escaping () -> Void) -> some View {
        let shape = Circle()
        return Image(systemName: symbol)
            .font(DelaySheetMetrics.buttonSymbol)
            .foregroundStyle(Theme.Color.textPrimary)
            .frame(width: DelaySheetMetrics.buttonSize, height: DelaySheetMetrics.buttonSize)
            .background(shape.fill(Theme.Color.raised))
            .overlay(shape.strokeBorder(Theme.Color.borderSubtle, lineWidth: DelaySheetMetrics.border))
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

    /// Применение оценки GPS: тот же путь, что и ручное «Применить», но число
    /// пришло из оценки — клампим его диапазоном шита.
    private func applyEstimate(_ estimate: Int) {
        stopRepeating()
        onApply(clamp(estimate))
        dismiss()
    }
}
