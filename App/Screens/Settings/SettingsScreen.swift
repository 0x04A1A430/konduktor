import SwiftUI

// MARK: - Metrics

private enum SettingsMetrics {
    static let rowHeight: CGFloat = 52
    static let separatorHeight: CGFloat = 1
    static let separatorInset: CGFloat = 58
    static let stepSize: CGFloat = 24
    static let disabledOpacity: Double = 0.4
    static let reviewURL = "https://apps.apple.com"
}

// MARK: - Screen

struct SettingsScreen: View {
    @AppStorage(StorageKey.leadArrival) private var leadArrival = 10
    @AppStorage(StorageKey.leadDeparture) private var leadDeparture = 5
    @AppStorage(StorageKey.showSeconds) private var showSeconds = true
    @AppStorage(StorageKey.showDepartureTime) private var showDepartureTime = true
    @AppStorage(StorageKey.hintWidget) private var hintWidget = false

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
