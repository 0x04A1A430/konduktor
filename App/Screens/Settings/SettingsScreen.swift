import SwiftUI

// MARK: - Metrics

private enum SettingsMetrics {
    static let rowHeight: CGFloat = 52
    static let separatorHeight: CGFloat = 1
    static let separatorInset: CGFloat = 58
    static let stepSize: CGFloat = 24
    static let disabledOpacity: Double = 0.4
    static let reviewURL = "https://apps.apple.com"

    // Сегментированный контрол «Внешний вид» (iOS 16, кастомный).
    static let segmentHeight: CGFloat = 44
    static let segmentInset: CGFloat = 4
    static let segmentPillHeight: CGFloat = segmentHeight - segmentInset * 2
    static let segmentPillRadius: CGFloat = Theme.Radius.inner - segmentInset
    static let segmentAnimation: Double = 0.18
    static let segmentMinimumScale: CGFloat = 0.75
}

// MARK: - Screen

struct SettingsScreen: View {
    @AppStorage(StorageKey.leadArrival) private var leadArrival = 10
    @AppStorage(StorageKey.leadDeparture) private var leadDeparture = 5
    @AppStorage(StorageKey.showSeconds) private var showSeconds = true
    @AppStorage(StorageKey.showDepartureTime) private var showDepartureTime = true
    @AppStorage(StorageKey.hintWidget) private var hintWidget = false
    @AppStorage(StorageKey.appearance) private var appearanceRaw = Theme.Appearance.system.rawValue

    // Ключ не объявлен в StorageKey — берём литерал из контракта экрана.
    @AppStorage("notif.enabled") private var notificationsEnabled = true

    @State private var isShowingWidgetSheet = false

    private let arrivalLeads = [5, 10, 15, 30]
    private let departureLeads = [2, 5, 10]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.l) {
                    section("УВЕДОМЛЕНИЯ") {
                        notificationsCard
                    }

                    section("ВНЕШНИЙ ВИД") {
                        appearanceCard
                        appearanceFootnote
                    }

                    section("ВРЕМЯ") {
                        timeCard
                    }

                    section("ВИДЖЕТ") {
                        widgetCard
                    }

                    section("О ПРИЛОЖЕНИИ") {
                        aboutCard
                    }

                    footer
                }
                .padding(.horizontal, Theme.Space.screen)
                .padding(.top, Theme.Space.s)
                .padding(.bottom, Theme.Space.xxxl)
            }
            .screenBackground()
            .navigationTitle("Настройки")
            .navigationBarTitleDisplayMode(.large)
            .appNavBarBackground()
            .sheet(isPresented: $isShowingWidgetSheet) {
                WidgetHintSheet(hintEnabled: $hintWidget)
                    .presentationDetents([.medium])
            }
        }
    }

    // MARK: Sections

    private var notificationsCard: some View {
        VStack(spacing: 0) {
            settingRow(symbol: "bell", title: "Напоминать о станциях") {
                Toggle("Напоминать о станциях", isOn: $notificationsEnabled)
                    .labelsHidden()
                    .tint(Theme.Color.accent)
            }

            separator

            chipBlock(
                title: "До прибытия, мин",
                values: arrivalLeads,
                selection: leadArrival
            ) { leadArrival = $0 }

            separator

            chipBlock(
                title: "До отправления, мин",
                values: departureLeads,
                selection: leadDeparture
            ) { leadDeparture = $0 }
        }
        .cardStyle()
    }

    private var appearanceCard: some View {
        VStack(spacing: 0) {
            HStack(spacing: Theme.Space.m) {
                IconBadge(symbol: "circle.lefthalf.filled")

                Text("Тема оформления")
                    .font(Theme.Typo.body)
                    .foregroundStyle(Theme.Color.textPrimary)

                Spacer(minLength: Theme.Space.s)
            }
            .frame(maxWidth: .infinity, minHeight: SettingsMetrics.rowHeight, alignment: .leading)

            appearancePicker
                .padding(.top, Theme.Space.xs)
        }
        .cardStyle()
    }

    private var appearancePicker: some View {
        HStack(spacing: Theme.Space.xs) {
            ForEach(Theme.Appearance.allCases, id: \.rawValue) { option in
                let isSelected = option.rawValue == appearanceRaw

                Button {
                    guard !isSelected else { return }
                    Haptics.selection()
                    appearanceRaw = option.rawValue
                } label: {
                    Text(appearanceTitle(for: option))
                        .font(Theme.Typo.footnote.weight(.semibold))
                        .foregroundStyle(isSelected ? Theme.Color.onAccent : Theme.Color.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(SettingsMetrics.segmentMinimumScale)
                        .frame(maxWidth: .infinity)
                        .frame(height: SettingsMetrics.segmentPillHeight)
                        .background {
                            if isSelected {
                                RoundedRectangle(
                                    cornerRadius: SettingsMetrics.segmentPillRadius,
                                    style: .continuous
                                )
                                .fill(Theme.Color.accent)
                            }
                        }
                        .contentShape(
                            RoundedRectangle(
                                cornerRadius: SettingsMetrics.segmentPillRadius,
                                style: .continuous
                            )
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(appearanceTitle(for: option))
            }
        }
        .padding(SettingsMetrics.segmentInset)
        .frame(height: SettingsMetrics.segmentHeight)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.inner, style: .continuous)
                .fill(Theme.Color.surface3)
        )
        .animation(.easeInOut(duration: SettingsMetrics.segmentAnimation), value: appearanceRaw)
    }

    private var appearanceFootnote: some View {
        Text("Светлая тема подстраивает фон, карточки и текст")
            .font(Theme.Typo.caption)
            .foregroundStyle(Theme.Color.textTertiary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, Theme.Space.s)
            .padding(.leading, Theme.Space.xs)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func appearanceTitle(for appearance: Theme.Appearance) -> String {
        switch appearance {
        case .system: return "Системная"
        case .light: return "Светлая"
        case .dark: return "Тёмная"
        }
    }

    private var timeCard: some View {
        VStack(spacing: 0) {
            settingRow(symbol: "timer", title: "Секунды в таймере") {
                Toggle("Секунды в таймере", isOn: $showSeconds)
                    .labelsHidden()
                    .tint(Theme.Color.accent)
            }

            separator

            settingRow(symbol: "clock", title: "Показывать время отправления") {
                Toggle("Показывать время отправления", isOn: $showDepartureTime)
                    .labelsHidden()
                    .tint(Theme.Color.accent)
            }
        }
        .cardStyle()
    }

    private var widgetCard: some View {
        VStack(spacing: 0) {
            Button {
                Haptics.selection()
                isShowingWidgetSheet = true
            } label: {
                settingRow(symbol: "square.grid.2x2", title: "Как добавить виджет") {
                    Image(systemName: "chevron.right")
                        .font(Theme.Typo.footnote.weight(.semibold))
                        .foregroundStyle(Theme.Color.textTertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Как добавить виджет")
        }
        .cardStyle()
    }

    private var aboutCard: some View {
        VStack(spacing: 0) {
            settingRow(symbol: "info.circle", title: "Версия") {
                Text(AppVersion.display)
                    .font(Theme.Typo.footnote)
                    .foregroundStyle(Theme.Color.textSecondary)
            }

            separator

            Link(destination: reviewURL) {
                settingRow(symbol: "star", title: "Оставить отзыв") {
                    Image(systemName: "arrow.up.right")
                        .font(Theme.Typo.footnote.weight(.semibold))
                        .foregroundStyle(Theme.Color.textTertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .cardStyle()
    }

    private var footer: some View {
        Text("Konduktor \(AppVersion.display)")
            .font(Theme.Typo.caption)
            .foregroundStyle(Theme.Color.textTertiary)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.top, Theme.Space.s)
    }

    // MARK: Building blocks

    private func section<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .sectionHeader()
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func settingRow<Accessory: View>(
        symbol: String,
        title: String,
        @ViewBuilder accessory: () -> Accessory
    ) -> some View {
        HStack(spacing: Theme.Space.m) {
            IconBadge(symbol: symbol)

            Text(title)
                .font(Theme.Typo.body)
                .foregroundStyle(Theme.Color.textPrimary)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: Theme.Space.s)

            accessory()
        }
        .frame(maxWidth: .infinity, minHeight: SettingsMetrics.rowHeight, alignment: .leading)
    }

    private func chipBlock(
        title: String,
        values: [Int],
        selection: Int,
        onSelect: @escaping (Int) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text(title)
                .font(Theme.Typo.footnote)
                .foregroundStyle(Theme.Color.textSecondary)

            HStack(spacing: Theme.Space.s) {
                ForEach(values, id: \.self) { value in
                    Chip(
                        text: "\(value)",
                        tone: value == selection ? .accent : .neutral
                    ) {
                        onSelect(value)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, Theme.Space.m)
        .opacity(notificationsEnabled ? 1 : SettingsMetrics.disabledOpacity)
        .allowsHitTesting(notificationsEnabled)
    }

    private var separator: some View {
        Rectangle()
            .fill(Theme.Color.separator)
            .frame(height: SettingsMetrics.separatorHeight)
            .padding(.leading, SettingsMetrics.separatorInset)
    }

    private var reviewURL: URL {
        URL(string: SettingsMetrics.reviewURL) ?? URL(fileURLWithPath: "/")
    }
}

// MARK: - Widget sheet

private struct WidgetHintSheet: View {
    @Binding var hintEnabled: Bool

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            Text("Как добавить виджет")
                .font(Theme.Typo.title)
                .foregroundStyle(Theme.Color.textPrimary)

            step(number: 1, text: "Зажми пустое место на экране «Домой»")
            step(number: 2, text: "Нажми «+» и найди Konduktor")
            step(number: 3, text: "Выбери размер и добавь")

            Spacer(minLength: 0)

            Button("Включить подсказку на экране рейса") {
                // HintCard хранит факт закрытия: false — подсказка снова видна.
                hintEnabled = false
                Haptics.success()
                dismiss()
            }
            .buttonStyle(PrimaryButton())
        }
        .padding(Theme.Space.screen)
        .padding(.bottom, Theme.Space.s)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .sheetBackground()
    }

    private func step(number: Int, text: String) -> some View {
        HStack(alignment: .top, spacing: Theme.Space.m) {
            Text("\(number)")
                .font(Theme.Typo.caption)
                .foregroundStyle(Theme.Color.accent)
                .frame(width: SettingsMetrics.stepSize, height: SettingsMetrics.stepSize)
                .background(Circle().fill(Theme.Color.accentSoft))

            Text(text)
                .font(Theme.Typo.body)
                .foregroundStyle(Theme.Color.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
