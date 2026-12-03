import Core
import SwiftUI

// MARK: - Metrics

private enum ChecksMetrics {
    /// Заголовок отметки: 15 — плотнее body и спокойнее headline.
    static let titleFont = Font.system(size: 15, weight: .medium)
    /// Строка раздела с дисклоузером.
    static let headerHeight: CGFloat = 44
    /// Строка отметки.
    static let rowHeight: CGFloat = Theme.Metric.rowHeight
    /// Компактный контрол в строке: счётчик и меню выбора.
    static let controlHeight: CGFloat = 32
    static let stepWidth: CGFloat = 30
    /// Однострочное поле отметки.
    static let textFieldWidth: CGFloat = 132
    static let textFieldHeight: CGFloat = 40
    /// Полоса готовности в карточке прогресса.
    static let barHeight: CGFloat = 3
    /// Раскрытие раздела.
    static let disclosure: Double = 0.2
    static let emptyMinHeight: CGFloat = 120
    static let iconSize: CGFloat = 22
    /// Значок незаполненного обязательного пункта.
    static let requiredMarkerSize: CGFloat = 12
}

// MARK: - Screen

/// Вкладка «Учёт»: приёмка, путь и сдача вагона по активному рейсу.
/// Только локальные данные — ни сети, ни камеры; запись одна на рейс.
struct ChecksScreen: View {
    @EnvironmentObject private var trips: TripStore
    @EnvironmentObject private var checks: ChecklistStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var isShowingHandoverDone = false
    @FocusState private var focusedItem: String?
    @State private var shareURL: URL?
    @State private var isShareFailed = false

    private var disclosureAnimation: Animation? {
        reduceMotion ? nil : .easeInOut(duration: ChecksMetrics.disclosure)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.l) {
                    header

                    if checks.current != nil {
                        progressCard

                        ForEach(CheckSection.allCases, id: \.self) { section in
                            sectionPanel(section)
                        }

                        actions
                    } else {
                        emptyState
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Theme.Space.screen)
                .padding(.top, Theme.Space.xl)
                .padding(.bottom, Theme.Space.xxxl)
            }
            .screenBackground()
            .scrollDismissesKeyboard(.interactively)
            .toolbar(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Готово") { focusedItem = nil }
                }
            }
            .alert("Учёт закрыт. Отметки сохранены в рейсе.", isPresented: $isShowingHandoverDone) {
                Button("ОК") { }
            }
            .task(id: checks.current?.entries) {
                await prepareShareFile()
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            HStack(alignment: .center, spacing: Theme.Space.s) {
                Text("Учёт")
                    .font(Theme.Typo.largeTitle)
                    .foregroundStyle(Theme.Color.textPrimary)
                    .accessibilityAddTraits(.isHeader)

                Spacer(minLength: 0)

                shareControl
            }

            if let trip = trips.trip {
                Text("Поезд \(trip.trainNumber) · приёмка и сдача вагона")
                    .font(Theme.Typo.footnote)
                    .foregroundStyle(Theme.Color.textTertiary)
            }

            if isShareFailed {
                Text("Не удалось подготовить файл")
                    .font(Theme.Typo.caption)
                    .foregroundStyle(Theme.Color.warning)
            }
        }
    }

    // MARK: - Share

    @ViewBuilder
    private var shareControl: some View {
        if let shareURL {
            ShareLink(item: shareURL, preview: SharePreview("Учёт вагона")) {
                shareIcon
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Поделиться чек-листом"))
        } else {
            Button {
                Task { await prepareShareFile() }
            } label: {
                shareIcon
            }
            .buttonStyle(.plain)
            .disabled(checks.current == nil)
            .accessibilityLabel(Text("Поделиться чек-листом"))
        }
    }

    private var shareIcon: some View {
        Image(systemName: "square.and.arrow.up")
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(Theme.Color.textSecondary)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
    }

    /// PDF собирается в Task: на экране нет синхронной работы с файлами.
    /// Пауза 350 мс склеивает правки текста — файл пересобирается один раз.
    @MainActor
    private func prepareShareFile() async {
        guard let trip = trips.trip, let wagon = checks.current else {
            shareURL = nil
            isShareFailed = false
            return
        }

        try? await Task.sleep(for: .milliseconds(350))
        guard !Task.isCancelled else { return }

        let url = try? ChecklistPDF.fileURL(trip: trip, wagon: wagon)
        guard !Task.isCancelled else { return }

        shareURL = url
        isShareFailed = url == nil
    }

    // MARK: - Progress

    private var progressCard: some View {
        Panel {
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                progressBar

                HStack(spacing: Theme.Space.inline) {
                    Text(checks.progress, format: .percent.precision(.fractionLength(0)))
                        .font(Theme.Typo.data)
                        .foregroundStyle(Theme.Color.textPrimary)

                    Text(verbatim: "·")
                        .font(Theme.Typo.footnote)
                        .foregroundStyle(Theme.Color.textTertiary)

                    Text("\(checks.completedRequiredCount) из \(checks.requiredCount) обязательных")
                        .font(Theme.Typo.footnote)
                        .foregroundStyle(Theme.Color.textSecondary)

                    Spacer(minLength: 0)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// Полоса 3pt: дорожка borderSubtle, заполнение accent.
    private var progressBar: some View {
        let fraction = min(max(checks.progress, 0), 1)
        return GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(Theme.Color.borderSubtle)

                Capsule(style: .continuous)
                    .fill(Theme.Color.accent)
                    .frame(width: max(ChecksMetrics.barHeight, geometry.size.width * fraction))
            }
        }
        .frame(height: ChecksMetrics.barHeight)
        .animation(disclosureAnimation, value: fraction)
        .accessibilityHidden(true)
    }

    // MARK: - Section

    private func sectionPanel(_ section: CheckSection) -> some View {
        let expanded = checks.isOpen(section)
        let counts = checks.sectionCounts(section)
        let items = checks.items(in: section)

        return Panel(padding: 0) {
            VStack(spacing: 0) {
                sectionHeader(section, expanded: expanded, counts: counts)

                if expanded {
                    Rule(color: Theme.Color.borderSubtle, height: Theme.Metric.hairline)

                    ForEach(items) { item in
                        row(item)

                        if item.id != items.last?.id {
                            Rule(color: Theme.Color.borderSubtle, height: Theme.Metric.hairline)
                        }
                    }

                    if counts.total > 0 {
                        sectionFooter(counts)
                    }
                }
            }
        }
    }

    private func sectionHeader(
        _ section: CheckSection,
        expanded: Bool,
        counts: (done: Int, total: Int)
    ) -> some View {
        Button {
            Haptics.selection()
            withAnimation(disclosureAnimation) {
                checks.toggle(section)
            }
        } label: {
            HStack(spacing: Theme.Space.s) {
                Text(LocalizedStringKey(section.title))
                    .font(Theme.Typo.sectionTitle)
                    .foregroundStyle(Theme.Color.textSecondary)

                Spacer(minLength: 0)

                Text("\(counts.done)/\(counts.total)")
                    .font(Theme.Typo.monoSmall)
                    .foregroundStyle(Theme.Color.textTertiary)

                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.Color.textTertiary)
                    .rotationEffect(.degrees(expanded ? 90 : 0))
            }
            .padding(.horizontal, Theme.Space.card)
            .frame(minHeight: ChecksMetrics.headerHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(LocalizedStringKey(section.title)))
        .accessibilityValue(Text("\(counts.done)/\(counts.total)"))
    }

    private func sectionFooter(_ counts: (done: Int, total: Int)) -> some View {
        VStack(spacing: 0) {
            Rule(color: Theme.Color.borderSubtle, height: Theme.Metric.hairline)

            HStack(spacing: Theme.Space.inline) {
                if counts.done == counts.total {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Theme.Color.ok)
                }

                Text("Готово \(counts.done) из \(counts.total)")
                    .font(Theme.Typo.caption)
                    .foregroundStyle(Theme.Color.textTertiary)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, Theme.Space.card)
            .padding(.vertical, Theme.Space.s)
        }
    }

    // MARK: - Row

    private func row(_ item: CheckItem) -> some View {
        let belowMinimum = isBelowMinimum(item)

        return HStack(alignment: .center, spacing: Theme.Space.m) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.xs) {
                    Text(LocalizedStringKey(item.title))
                        .font(ChecksMetrics.titleFont)
                        .foregroundStyle(
                            belowMinimum ? Theme.Color.textSecondary : Theme.Color.textPrimary
                        )
                        .fixedSize(horizontal: false, vertical: true)

                    if isRequiredMarkerShown(item) {
                        Image(systemName: "exclamationmark.circle.fill")
                            .font(.system(size: ChecksMetrics.requiredMarkerSize, weight: .regular))
                            .foregroundStyle(Theme.Color.warning)
                            .accessibilityLabel(Text("обязательная отметка"))
                    }
                }

                if item.hint?.isEmpty == false || item.minimum != nil {
                    hintLine(item, belowMinimum: belowMinimum)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            control(for: item)
        }
        .padding(.horizontal, Theme.Space.card)
        .padding(.vertical, Theme.Space.xs)
        .frame(minHeight: ChecksMetrics.rowHeight)
    }

    /// Подсказка пункта и норма: «1 на место + резерв · минимум 1».
    /// Пока значение ниже нормы, минимум подсвечен акцентом.
    private func hintLine(_ item: CheckItem, belowMinimum: Bool) -> some View {
        let hint = item.hint?.isEmpty == false ? item.hint : nil

        return HStack(alignment: .firstTextBaseline, spacing: 4) {
            if let hint {
                Text(LocalizedStringKey(hint))
                    .foregroundStyle(Theme.Color.textTertiary)

                if item.minimum != nil {
                    Text(verbatim: "·")
                        .foregroundStyle(Theme.Color.textTertiary)
                }
            }

            if let minimum = item.minimum {
                Text("минимум \(minimumLabel(minimum))")
                    .foregroundStyle(
                        belowMinimum ? Theme.Color.accent : Theme.Color.textTertiary
                    )
            }
        }
        .font(Theme.Typo.caption)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Числовое значение ниже нормы — пункт ещё не выполнен.
    private func isBelowMinimum(_ item: CheckItem) -> Bool {
        guard let minimum = item.minimum else { return false }
        return checks.number(for: item.id) < minimum
    }

    /// Обязательный и ещё не заполненный пункт: значок «!» после заголовка.
    /// Готовность считается по модели (`number >= minimum` тоже готово), поэтому
    /// значок исчезает сразу, как только значение дотянуло до нормы.
    private func isRequiredMarkerShown(_ item: CheckItem) -> Bool {
        item.isRequired && !checks.isComplete(item)
    }

    private func minimumLabel(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)))
    }

    @ViewBuilder
    private func control(for item: CheckItem) -> some View {
        switch item.kind {
        case .toggle:
            toggleControl(item)
        case .number:
            stepper(item)
        case .text:
            textField(item)
        case .choice:
            choiceMenu(item)
        }
    }

    private func toggleControl(_ item: CheckItem) -> some View {
        Toggle(item.title, isOn: flagBinding(item))
            .labelsHidden()
            .tint(Theme.Color.accent)
            .accessibilityLabel(Text(LocalizedStringKey(item.title)))
    }

    /// (− значение единица +) в утопленной плашке.
    private func stepper(_ item: CheckItem) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous)
        let value = checks.number(for: item.id)

        return HStack(spacing: 0) {
            stepButton(symbol: "minus", label: "Уменьшить", enabled: value > 0) {
                checks.step(-1, itemID: item.id)
            }

            HStack(spacing: 3) {
                Text(value, format: .number.precision(.fractionLength(0...1)))
                    .font(Theme.Typo.data)
                    .foregroundStyle(Theme.Color.textPrimary)
                    .frame(minWidth: 20)

                if let unit = item.unit, !unit.isEmpty {
                    Text(LocalizedStringKey(unit))
                        .font(Theme.Typo.micro)
                        .foregroundStyle(Theme.Color.textTertiary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 2)

            stepButton(symbol: "plus", label: "Увеличить", enabled: true) {
                checks.step(1, itemID: item.id)
            }
        }
        .frame(height: ChecksMetrics.controlHeight)
        .background(shape.fill(Theme.Color.inset))
        .overlay(shape.strokeBorder(Theme.Color.borderSubtle, lineWidth: 1))
    }

    private func stepButton(
        symbol: String,
        label: String,
        enabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            Haptics.selection()
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(
                    enabled ? Theme.Color.textSecondary : Theme.Color.textTertiary.opacity(0.5)
                )
                .frame(width: ChecksMetrics.stepWidth, height: ChecksMetrics.controlHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(Text(LocalizedStringKey(label)))
    }

    /// Однострочное поле 40: та же «коробка», что у полей форм.
    private func textField(_ item: CheckItem) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous)

        return TextField("—", text: textBinding(item))
            .font(Theme.Typo.subhead)
            .foregroundStyle(Theme.Color.textPrimary)
            .tint(Theme.Color.primary)
            .padding(.horizontal, Theme.Space.m)
            .frame(width: ChecksMetrics.textFieldWidth, height: ChecksMetrics.textFieldHeight)
            .background(shape.fill(Theme.Color.field))
            .overlay(shape.strokeBorder(Theme.Color.outlineVariant, lineWidth: 1))
            .focused($focusedItem, equals: item.id)
            .submitLabel(.done)
            .onSubmit { focusedItem = nil }
            .accessibilityLabel(Text(LocalizedStringKey(item.title)))
    }

    private func choiceMenu(_ item: CheckItem) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous)

        return Menu {
            Picker(item.title, selection: choiceBinding(item)) {
                ForEach(item.choices, id: \.self) { option in
                    Text(LocalizedStringKey(option)).tag(option)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            HStack(spacing: Theme.Space.xs) {
                if let chosen = checks.choice(for: item.id), !chosen.isEmpty {
                    Text(LocalizedStringKey(chosen))
                        .foregroundStyle(Theme.Color.textPrimary)
                } else {
                    Text("Выбрать")
                        .foregroundStyle(Theme.Color.textTertiary)
                }

                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Theme.Color.textTertiary)
            }
            .font(Theme.Typo.subhead)
            .lineLimit(1)
            .padding(.horizontal, Theme.Space.m)
            .frame(height: ChecksMetrics.controlHeight)
            .background(shape.fill(Theme.Color.field))
            .overlay(shape.strokeBorder(Theme.Color.outlineVariant, lineWidth: 1))
            .contentShape(shape)
        }
        .accessibilityLabel(Text(LocalizedStringKey(item.title)))
    }

    // MARK: - Actions

    @ViewBuilder
    private var actions: some View {
        if checks.isClosed {
            VStack(spacing: Theme.Space.s) {
                Panel {
                    Chip(text: "Учёт закрыт", symbol: "checkmark", tone: .ok)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                Button("Начать заново") {
                    Haptics.selection()
                    checks.reset()
                }
                .buttonStyle(GhostButton())
            }
        } else {
            VStack(spacing: Theme.Space.s) {
                if checks.isSectionComplete(.acceptance) && checks.isOpen(.acceptance) {
                    Button("Завершить приёмку") {
                        Haptics.success()
                        withAnimation(disclosureAnimation) {
                            checks.finishAcceptance()
                        }
                    }
                    .buttonStyle(PrimaryButton())
                }

                if checks.isSectionComplete(.handover) {
                    Button("Сдать вагон") {
                        Haptics.success()
                        withAnimation(disclosureAnimation) {
                            checks.finishHandover()
                        }
                        isShowingHandoverDone = true
                    }
                    .buttonStyle(PrimaryButton())
                }
            }
        }
    }

    // MARK: - Empty

    private var emptyState: some View {
        Panel {
            VStack(spacing: Theme.Space.s) {
                Image(systemName: "checklist")
                    .font(.system(size: ChecksMetrics.iconSize, weight: .regular))
                    .foregroundStyle(Theme.Color.textTertiary)
                    .accessibilityHidden(true)

                Text("Нет рейса — учёт доступен в рейсе")
                    .font(Theme.Typo.body)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: ChecksMetrics.emptyMinHeight)
        }
    }

    // MARK: - Bindings

    private func flagBinding(_ item: CheckItem) -> Binding<Bool> {
        Binding(
            get: { checks.flag(for: item.id) },
            set: { isOn in
                Haptics.selection()
                checks.set(.flag(isOn), itemID: item.id)
            }
        )
    }

    private func textBinding(_ item: CheckItem) -> Binding<String> {
        Binding(
            get: { checks.text(for: item.id) },
            set: { checks.set(.text($0), itemID: item.id) }
        )
    }

    private func choiceBinding(_ item: CheckItem) -> Binding<String> {
        Binding(
            get: { checks.choice(for: item.id) ?? "" },
            set: { checks.set(.choice($0), itemID: item.id) }
        )
    }
}

// MARK: - Preview

@available(iOS 17.0, *)
#Preview {
    let trips = TripStore(clock: FixedClock(now: DemoData.fixedNow), persistence: .none)
    trips.loadDemoTrip()
    let checks = ChecklistStore(trips: trips, persistence: false)
    return ChecksScreen()
        .environmentObject(trips)
        .environmentObject(checks)
        .preferredColorScheme(.dark)
}
