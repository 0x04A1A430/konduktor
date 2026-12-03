import SwiftUI
import UIKit
import UserNotifications
import Core

// MARK: - Metrics

private enum SettingsMetrics {
    /// Строка настроек: иконка 18 слева, текст с 52, контрол справа.
    static let iconSize: CGFloat = Theme.Metric.settingsIconInset
    static let textInset: CGFloat = 52
    static let iconGap: CGFloat = textInset - Theme.Space.card - iconSize
    static let disabledOpacity: Double = 0.4

    // Сегментированный контрол «Внешний вид» (iOS 16, кастомный).
    static let segmentHeight: CGFloat = 32
    static let segmentInset: CGFloat = 2
    static let segmentPillHeight: CGFloat = segmentHeight - segmentInset * 2
    static let segmentRadius: CGFloat = Theme.Radius.md
    static let segmentPillRadius: CGFloat = Theme.Radius.sm
    static let segmentAnimation: Double = 0.2
    static let segmentMinimumScale: CGFloat = 0.75
}

// MARK: - Row

/// Строка 52pt: иконка 18 textSecondary, текст 16, аксессуар справа.
/// Общая для экрана и для тумблеров видов уведомлений.
private func settingsRow<Accessory: View>(
    symbol: String,
    title: String,
    titleColor: Color = Theme.Color.textPrimary,
    @ViewBuilder accessory: () -> Accessory
) -> some View {
    HStack(spacing: SettingsMetrics.iconGap) {
        Image(systemName: symbol)
            .font(.system(size: SettingsMetrics.iconSize, weight: .regular))
            .foregroundStyle(Theme.Color.textSecondary)
            .frame(width: SettingsMetrics.iconSize)
            .accessibilityHidden(true)

        Text(LocalizedStringKey(title))
            .font(Theme.Typo.body)
            .foregroundStyle(titleColor)
            .fixedSize(horizontal: false, vertical: true)

        Spacer(minLength: Theme.Space.s)

        accessory()
    }
    .padding(.horizontal, Theme.Space.card)
    .frame(maxWidth: .infinity, minHeight: Theme.Metric.settingsRow, alignment: .leading)
}

// MARK: - Kind toggle

/// Тумблер вида уведомления: ключ приходит извне, поэтому `@AppStorage`
/// создаётся в `init`. Ведёт себя как строки «Звук» / «Вибрация».
private struct NotificationKindRow: View {
    let symbol: String
    let title: String
    let disabled: Bool

    @AppStorage private var isOn: Bool

    init(symbol: String, title: String, storageKey: String, disabled: Bool) {
        self.symbol = symbol
        self.title = title
        self.disabled = disabled
        _isOn = AppStorage(wrappedValue: true, storageKey)
    }

    var body: some View {
        settingsRow(symbol: symbol, title: title) {
            Toggle(title, isOn: $isOn)
                .labelsHidden()
                .tint(Theme.Color.accent)
                .disabled(disabled)
        }
        .opacity(disabled ? SettingsMetrics.disabledOpacity : 1)
        .allowsHitTesting(!disabled)
    }
}

// MARK: - Authorization state

/// Разрешение на уведомления, прочитанное из системных настроек.
private enum NotificationAccess {
    case notAsked
    case allowed
    case denied

    var title: String {
        switch self {
        case .notAsked: return "Не запрошены"
        case .allowed: return "Разрешены"
        case .denied: return "Выключены в системе"
        }
    }

    var tone: Color {
        switch self {
        case .notAsked: return Theme.Color.textSecondary
        case .allowed: return Theme.Color.ok
        case .denied: return Theme.Color.error
        }
    }
}

// MARK: - Screen

struct SettingsScreen: View {
    @EnvironmentObject private var store: TripStore

    // Внешний вид
    @AppStorage(StorageKey.appearance) private var appearanceRaw = Theme.Appearance.system.rawValue
    @AppStorage(StorageKey.bigTimer) private var bigTimer = false
    @AppStorage(StorageKey.reduceAnimations) private var reduceAnimations = false

    // Уведомления
    @AppStorage(StorageKey.notificationsEnabled) private var notificationsEnabled = true
    @AppStorage(StorageKey.leadArrival) private var leadArrival = 10
    @AppStorage(StorageKey.leadDeparture) private var leadDeparture = 5
    @AppStorage(StorageKey.notifSound) private var notificationSound = true
    @AppStorage(StorageKey.notifHaptics) private var notificationHaptics = true

    // Рейс
    @AppStorage(StorageKey.showTechnical) private var showTechnical = true
    @AppStorage(StorageKey.autoScroll) private var autoScroll = true
    @AppStorage(StorageKey.confirmEnd) private var confirmEnd = true

    // Время
    @AppStorage(StorageKey.showSeconds) private var showSeconds = true
    @AppStorage(StorageKey.showDepartureTime) private var showDepartureTime = true
    @AppStorage(StorageKey.use24h) private var use24h = true

    // Подсказки
    @AppStorage(StorageKey.hintWidget) private var hintWidget = false

    @State private var notificationAccess: NotificationAccess = .notAsked
    @State private var isShowingClearHistoryAlert = false
    @State private var cacheLastRun: Date?

    private let arrivalLeads = [5, 10, 15, 30]
    private let departureLeads = [2, 5, 10]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.xl) {
                    group("Внешний вид") {
                        appearanceRows
                    } footer: {
                        groupFooter("Тема применяется ко всему приложению.")
                    }

                    group("Уведомления") {
                        notificationRows
                    } footer: {
                        groupFooter("Напоминания приходят до прибытия и отправления.")
                    }

                    group("Отслеживание поездки") {
                        tripRows
                    } footer: {
                        groupFooter("Влияет на экран текущего рейса.")
                    }

                    group("Поведение") {
                        behaviorRows
                    } footer: {
                        VStack(alignment: .leading, spacing: Theme.Space.xs) {
                            groupFooter("Формат времени действует на всех экранах.")
                            groupFooter("Кэш маршрутов обновляется автоматически раз в неделю.")
                        }
                    }

                    group("О приложении") {
                        aboutRows
                    } footer: {
                        Text("Konduktor \(appVersion) (\(appBuild))")
                            .font(Theme.Typo.footnote)
                            .foregroundStyle(Theme.Color.textTertiary)
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                }
                .padding(.horizontal, Theme.Space.screen)
                .padding(.top, Theme.Space.s)
                .padding(.bottom, Theme.Space.xxxl)
            }
            .scrollContentBackground(.hidden)
            .screenBackground()
            .navigationTitle("Настройки")
            .navigationBarTitleDisplayMode(.large)
            .appNavBarBackground()
            .task {
                cacheLastRun = CacheMaintenance.lastRunDate()
                await refreshNotificationAccess()
            }
            .onChangeCompat(of: notificationsEnabled) { isOn in
                guard isOn else { return }
                Task { await requestNotificationAccess() }
            }
            .alert("Очистить историю?", isPresented: $isShowingClearHistoryAlert) {
                Button("Очистить", role: .destructive) {
                    clearHistory()
                }
                Button("Отмена", role: .cancel) { }
            } message: {
                Text("История будет удалена без возможности восстановления.")
            }
        }
    }

    // MARK: - Groups

    /// Заголовок предложением над тихой карточкой, подпись под ней.
    private func group<Content: View, Footer: View>(
        _ title: String,
        @ViewBuilder content: () -> Content,
        @ViewBuilder footer: () -> Footer
    ) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text(LocalizedStringKey(title))
                .font(Theme.Typo.sectionTitle)
                .foregroundStyle(Theme.Color.textSecondary)
                .padding(.horizontal, Theme.Space.xs)

            Panel(padding: 0) {
                content()
            }

            footer()
                .padding(.horizontal, Theme.Space.xs)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func groupFooter(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(Theme.Typo.footnote)
            .foregroundStyle(Theme.Color.textTertiary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Внешний вид

    @ViewBuilder
    private var appearanceRows: some View {
        row(symbol: "circle.lefthalf.filled", title: "Тема оформления") {
            EmptyView()
        }

        separator

        appearancePickerRow

        separator

        toggleRow(symbol: "textformat.size.larger", title: "Крупный таймер", isOn: $bigTimer)

        separator

        toggleRow(symbol: "sparkles", title: "Меньше анимаций", isOn: $reduceAnimations)
    }

    /// Трек на всю ширину карточки от текстовой колонки, выбранная пилюля тише.
    private var appearancePickerRow: some View {
        HStack(spacing: 0) {
            appearancePicker
        }
        .padding(.leading, SettingsMetrics.textInset)
        .padding(.trailing, Theme.Space.card)
        .padding(.vertical, Theme.Space.m)
        .frame(maxWidth: .infinity, minHeight: Theme.Metric.settingsRow, alignment: .leading)
    }

    private var appearancePicker: some View {
        HStack(spacing: 0) {
            ForEach(Theme.Appearance.allCases, id: \.rawValue) { option in
                let isSelected = option.rawValue == appearanceRaw

                Button {
                    guard !isSelected else { return }
                    Haptics.selection()
                    appearanceRaw = option.rawValue
                } label: {
                    Text(LocalizedStringKey(option.title))
                        .font(Theme.Typo.subhead.weight(.semibold))
                        .foregroundStyle(
                            isSelected ? Theme.Color.accentText : Theme.Color.textSecondary
                        )
                        .lineLimit(1)
                        .minimumScaleFactor(SettingsMetrics.segmentMinimumScale)
                        .frame(maxWidth: .infinity)
                        .frame(height: SettingsMetrics.segmentPillHeight)
                        .background {
                            if isSelected {
                                segmentPill
                            }
                        }
                        .contentShape(segmentShape(for: SettingsMetrics.segmentPillRadius))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(LocalizedStringKey(option.title)))
            }
        }
        .padding(SettingsMetrics.segmentInset)
        .frame(height: SettingsMetrics.segmentHeight)
        .background(segmentShape(for: SettingsMetrics.segmentRadius).fill(Theme.Color.inset))
        .animation(.easeInOut(duration: SettingsMetrics.segmentAnimation), value: appearanceRaw)
    }

    private var segmentPill: some View {
        segmentShape(for: SettingsMetrics.segmentPillRadius)
            .fill(Theme.Color.bgSecondary)
            .overlay(
                segmentShape(for: SettingsMetrics.segmentPillRadius)
                    .strokeBorder(Theme.Color.border, lineWidth: 1)
            )
    }

    private func segmentShape(for radius: CGFloat) -> RoundedRectangle {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
    }

    // MARK: - Уведомления

    @ViewBuilder
    private var notificationRows: some View {
        toggleRow(
            symbol: "bell",
            title: "Уведомления",
            isOn: $notificationsEnabled
        )

        separator

        chipBlock(
            symbol: "arrow.down.to.line",
            title: "До прибытия, мин",
            values: arrivalLeads,
            selection: leadArrival
        ) { leadArrival = $0 }

        separator

        chipBlock(
            symbol: "arrow.up.to.line",
            title: "До отправления, мин",
            values: departureLeads,
            selection: leadDeparture
        ) { leadDeparture = $0 }

        separator

        toggleRow(
            symbol: "speaker.wave.2",
            title: "Звук",
            isOn: $notificationSound,
            disabled: !notificationsEnabled
        )

        separator

        toggleRow(
            symbol: "iphone.radiowaves.left.and.right",
            title: "Вибрация",
            isOn: $notificationHaptics,
            disabled: !notificationsEnabled
        )

        separator

        kindToggle(symbol: "arrow.down.to.line", title: "Прибытие", key: StorageKey.notifArrivalEnabled)

        separator

        kindToggle(symbol: "arrow.up.to.line", title: "Отправление", key: StorageKey.notifDepartureEnabled)

        separator

        kindToggle(
            symbol: "clock.arrow.circlepath",
            title: "Изменение задержки",
            key: StorageKey.notifDelayEnabled
        )

        separator

        kindToggle(symbol: "play.circle", title: "Начало рейса", key: StorageKey.notifStartEnabled)

        separator

        kindToggle(symbol: "stop.circle", title: "Конец рейса", key: StorageKey.notifFinishEnabled)

        separator

        notificationAccessBlock
    }

    /// Вид уведомления: ключ свой у каждой строки, глушится мастер-тумблером.
    private func kindToggle(symbol: String, title: String, key: String) -> some View {
        NotificationKindRow(
            symbol: symbol,
            title: title,
            storageKey: key,
            disabled: !notificationsEnabled
        )
    }

    @ViewBuilder
    private var notificationAccessBlock: some View {
        row(symbol: "bell.badge", title: "Доступ к уведомлениям") {
            Text(LocalizedStringKey(notificationAccess.title))
                .font(Theme.Typo.footnote)
                .foregroundStyle(notificationAccess.tone)
                .lineLimit(1)
                .minimumScaleFactor(SettingsMetrics.segmentMinimumScale)
        }

        if notificationAccess == .denied {
            separator

            Button {
                Haptics.selection()
                openSystemSettings()
            } label: {
                row(
                    symbol: "gearshape",
                    title: "Открыть настройки",
                    titleColor: Theme.Color.accentText
                ) {
                    Image(systemName: "arrow.up.right")
                        .font(Theme.Typo.footnote.weight(.semibold))
                        .foregroundStyle(Theme.Color.accentText)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Открыть настройки"))
        }
    }

    // MARK: - Отслеживание поездки

    @ViewBuilder
    private var tripRows: some View {
        toggleRow(
            symbol: "tram",
            title: "Показывать технические станции",
            isOn: $showTechnical
        )

        separator

        toggleRow(
            symbol: "arrow.down.forward.and.arrow.up.backward",
            title: "Автопрокрутка к текущей станции",
            isOn: $autoScroll
        )
    }

    // MARK: - Поведение

    @ViewBuilder
    private var behaviorRows: some View {
        toggleRow(
            symbol: "checkmark.seal",
            title: "Подтверждать завершение рейса",
            isOn: $confirmEnd
        )

        separator

        toggleRow(symbol: "timer", title: "Секунды в таймере", isOn: $showSeconds)

        separator

        toggleRow(
            symbol: "clock",
            title: "Показывать время отправления",
            isOn: $showDepartureTime
        )

        separator

        toggleRow(symbol: "24.circle", title: "24-часовой формат", isOn: $use24h)

        separator

        Button {
            Haptics.selection()
            isShowingClearHistoryAlert = true
        } label: {
            row(
                symbol: "trash",
                title: "Очистить историю",
                titleColor: Theme.Color.error
            ) {
                Text("\(store.history.count)")
                    .font(Theme.Typo.data)
                    .foregroundStyle(Theme.Color.textTertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Очистить историю"))

        separator

        Button {
            Haptics.success()
            hintWidget = false
        } label: {
            row(symbol: "lightbulb", title: "Сбросить подсказки") {
                Image(systemName: "arrow.counterclockwise")
                    .font(Theme.Typo.footnote.weight(.semibold))
                    .foregroundStyle(Theme.Color.textTertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Сбросить подсказки"))

        separator

        Button {
            clearCache()
        } label: {
            detailRow(
                symbol: "internaldrive",
                title: "Очистить кэш",
                detail: cacheDetail
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Очистить кэш"))

        separator

        detailRow(
            symbol: "map",
            title: "Кэш маршрутов",
            detail: "Автоматический сброс раз в неделю"
        )
    }

    // MARK: - О приложении

    @ViewBuilder
    private var aboutRows: some View {
        row(symbol: "info.circle", title: "Версия") {
            Text(appVersion)
                .font(Theme.Typo.data)
                .foregroundStyle(Theme.Color.textSecondary)
        }

        separator

        row(symbol: "hammer", title: "Сборка") {
            Text(appBuild)
                .font(Theme.Typo.data)
                .foregroundStyle(Theme.Color.textSecondary)
        }
    }

    // MARK: - Building blocks

    /// Строка 52pt: иконка 18 textSecondary, текст 16, аксессуар справа.
    private func row<Accessory: View>(
        symbol: String,
        title: String,
        titleColor: Color = Theme.Color.textPrimary,
        @ViewBuilder accessory: () -> Accessory
    ) -> some View {
        settingsRow(symbol: symbol, title: title, titleColor: titleColor, accessory: accessory)
    }

    /// Строка с пояснением: та же колонка 52, две строки текста.
    private func detailRow(
        symbol: String,
        title: String,
        detail: LocalizedStringKey
    ) -> some View {
        HStack(spacing: SettingsMetrics.iconGap) {
            Image(systemName: symbol)
                .font(.system(size: SettingsMetrics.iconSize, weight: .regular))
                .foregroundStyle(Theme.Color.textSecondary)
                .frame(width: SettingsMetrics.iconSize)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(LocalizedStringKey(title))
                    .font(Theme.Typo.body)
                    .foregroundStyle(Theme.Color.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)

                Text(detail)
                    .font(Theme.Typo.footnote)
                    .foregroundStyle(Theme.Color.textTertiary)
                    .lineLimit(1)
            }

            Spacer(minLength: Theme.Space.s)
        }
        .padding(.horizontal, Theme.Space.card)
        .padding(.vertical, Theme.Space.s)
        .frame(maxWidth: .infinity, minHeight: Theme.Metric.settingsRow, alignment: .leading)
    }

    private func toggleRow(
        symbol: String,
        title: String,
        isOn: Binding<Bool>,
        disabled: Bool = false
    ) -> some View {
        row(symbol: symbol, title: title) {
            Toggle(title, isOn: isOn)
                .labelsHidden()
                .tint(Theme.Color.accent)
                .disabled(disabled)
        }
        .opacity(disabled ? SettingsMetrics.disabledOpacity : 1)
        .allowsHitTesting(!disabled)
    }

    private func chipBlock(
        symbol: String,
        title: String,
        values: [Int],
        selection: Int,
        onSelect: @escaping (Int) -> Void
    ) -> some View {
        HStack(spacing: SettingsMetrics.iconGap) {
            Image(systemName: symbol)
                .font(.system(size: SettingsMetrics.iconSize, weight: .regular))
                .foregroundStyle(Theme.Color.textSecondary)
                .frame(width: SettingsMetrics.iconSize)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: Theme.Space.s) {
                Text(LocalizedStringKey(title))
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

            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.Space.card)
        .padding(.vertical, Theme.Space.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .opacity(notificationsEnabled ? 1 : SettingsMetrics.disabledOpacity)
        .allowsHitTesting(notificationsEnabled)
    }

    /// Волосяная линия, подрезанная до текстовой колонки (52 от края карточки).
    private var separator: some View {
        Rule(color: Theme.Color.borderSubtle, height: Theme.Metric.hairline)
            .padding(.leading, SettingsMetrics.textInset)
    }

    // MARK: - Actions

    private func clearHistory() {
        Haptics.success()
        guard !store.history.isEmpty else { return }
        store.deleteHistory(at: IndexSet(integersIn: 0..<store.history.count))
    }

    /// «Очистить кэш»: уборка URLCache, геометрии и старых временных файлов.
    private func clearCache() {
        CacheMaintenance.clearNow()
        cacheLastRun = CacheMaintenance.lastRunDate()
        Haptics.success()
    }

    /// «Последняя очистка: 3 дек · 14:32» или «ещё не было».
    private var cacheDetail: LocalizedStringKey {
        guard let last = cacheLastRun else {
            return "Последняя очистка: ещё не было"
        }
        let date = TripFormat.shortDate(last, in: .current)
        let time = TripFormat.clock(last, in: .current)
        return "Последняя очистка: \(date) · \(time)"
    }

    private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    private func refreshNotificationAccess() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        let next: NotificationAccess
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            next = .allowed
        case .denied:
            next = .denied
        case .notDetermined:
            next = .notAsked
        @unknown default:
            next = .notAsked
        }
        notificationAccess = next
    }

    private func requestNotificationAccess() async {
        guard notificationAccess == .notAsked else {
            await refreshNotificationAccess()
            return
        }
        _ = try? await UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound, .badge])
        await refreshNotificationAccess()
    }

    // MARK: - Bundle

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }

    private var appBuild: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
    }
}
