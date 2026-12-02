import SwiftUI

// MARK: - Metrics

private enum DelaySheetMetrics {
    static let sheetHeight: CGFloat = 380
    static let buttonSize: CGFloat = 56
    static let buttonSymbol = Font.system(size: 20, weight: .semibold)
    static let border: CGFloat = 1
    static let numberFont = Font.system(size: 56, weight: .semibold, design: .rounded).monospacedDigit()
    static let segmentHeight: CGFloat = 44
    static let segmentInset: CGFloat = 4
    static let thumbRadius: CGFloat = 10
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
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            Text("Отставание поезда")
                .font(Theme.Typo.title)
                .foregroundStyle(Theme.Color.textPrimary)

            modeSelector

            stepperRow

            quickChips

            Spacer(minLength: 0)

            Button("Применить") {
                apply()
            }
            .buttonStyle(PrimaryButton())
        }
        .padding(Theme.Space.screen)
        .padding(.bottom, Theme.Space.s)
        .presentationDetents([.height(DelaySheetMetrics.sheetHeight)])
        .sheetBackground()
        .onDisappear {
            isHolding = false
            stopRepeating()
        }
    }

    // MARK: Mode

    private var modeSelector: some View {
        HStack(spacing: DelaySheetMetrics.segmentInset) {
            Text("Вручную")
                .font(Theme.Typo.footnote.weight(.semibold))
                .foregroundStyle(Theme.Color.onAccent)
                .frame(maxWidth: .infinity)
                .frame(height: DelaySheetMetrics.segmentHeight - DelaySheetMetrics.segmentInset * 2)
                .background(
                    RoundedRectangle(cornerRadius: DelaySheetMetrics.thumbRadius, style: .continuous)
                        .fill(Theme.Color.accent)
                )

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
            RoundedRectangle(cornerRadius: Theme.Radius.inner, style: .continuous)
                .fill(Theme.Color.surface3)
        )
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
                    .font(Theme.Typo.footnote)
                    .foregroundStyle(Theme.Color.textSecondary)
            }
            .frame(maxWidth: .infinity)

            holdButton(symbol: "plus") { step(1) }
        }
        .frame(maxWidth: .infinity)
    }

    private func holdButton(symbol: String, step: @escaping () -> Void) -> some View {
        Image(systemName: symbol)
            .font(DelaySheetMetrics.buttonSymbol)
            .foregroundStyle(Theme.Color.textPrimary)
            .frame(width: DelaySheetMetrics.buttonSize, height: DelaySheetMetrics.buttonSize)
            .background(
                Circle().fill(Theme.Color.surface3)
            )
            .overlay(
                Circle().strokeBorder(Theme.Color.stroke, lineWidth: DelaySheetMetrics.border)
            )
            .contentShape(Circle())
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
