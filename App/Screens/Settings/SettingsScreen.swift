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
    static let minScale: CGFloat = 0.75

    /// Палитра акцента: пять кружков 36 pt в строке 44 pt.
    static let swatchSize: CGFloat = 36
    static let swatchTarget: CGFloat = 44
    static let swatchRing: CGFloat = 2
    static let swatchCheck: CGFloat = 12
    static let swatchAnimation: Double = 0.15
}

// MARK: - Notifications

/// Сигналы, которые ловит RootView.
private enum SettingsSignals {
    /// Открыть историю рейсов.
    static let openHistory = Notification.Name("konduktor.openHistory")
}

// MARK: - Row

/// Строка 48pt: иконка 18 textSecondary, текст 14, аксессуар справа.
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

    init(
        symbol: String,
        title: String,
        storageKey: String,
        defaultOn: Bool,
        disabled: Bool
    ) {
        self.symbol = symbol
        self.title = title
        self.disabled = disabled
        _isOn = AppStorage(wrappedValue: defaultOn, storageKey)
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

// MARK: - tutu check outcome

/// Итог проверки подключения к tutu.ru: строка и её тон.
private enum TutuCheckOutcome {
    case ok(String)
    case failure(String)

    var text: String {
        switch self {
        case .ok(let text), .failure(let text): return text
        }
    }

    var tone: Color {
        switch self {
        case .ok: return Theme.Color.ok
        case .failure: return Theme.Color.error
        }
    }
}

// MARK: - Screen

struct SettingsScreen: View {
    @EnvironmentObject private var store: TripStore
    @Environment(\.colorScheme) private var colorScheme

    // Внешний вид
    @AppStorage(StorageKey.appearance) private var appearanceRaw = Theme.Appearance.system.rawValue
    @AppStorage(StorageKey.accentColor) private var accentRaw = Theme.AccentChoice.amber.rawValue
    @AppStorage(StorageKey.glassEnabled) private var glassEnabled = true
    @AppStorage(StorageKey.language) private var languageRaw = AppLanguage.system.rawValue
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
    @AppStorage(StorageKey.showMap) private var showMap = true
    @AppStorage(StorageKey.confirmEnd) private var confirmEnd = true

    // Время
    @AppStorage(StorageKey.showSeconds) private var showSeconds = true
    @AppStorage(StorageKey.showDepartureTime) private var showDepartureTime = true
    @AppStorage(StorageKey.use24h) private var use24h = true

    // Подсказки
    @AppStorage(StorageKey.hintWidget) private var hintWidget = false

    // Онлайн-расписание tutu.ru
    @AppStorage(StorageKey.tutuEnabled) private var tutuEnabled = false

    @State private var notificationAccess: NotificationAccess = .notAsked
    @State private var isShowingClearHistoryAlert = false
    @State private var isShowingLanguageAlert = false
    @State private var isDemoBlocked = false
    @State private var cacheLastRun: Date?
    @State private var isCheckingOnline = false
    @State private var onlineOutcome: TutuCheckOutcome?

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

                    group("История") {
                        historyRows
                    } footer: {
                        groupFooter("Хранится на устройстве.")
                    }

                    group("Онлайн-расписание") {
                        onlineRows
                    } footer: {
                        groupFooter("Данные с tutu.ru. Без сети — офлайн-график.")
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
                        groupFooter("Формат времени действует на всех экранах.")
                    }

                    group("Данные") {
                        dataRows
                    } footer: {
                        groupFooter("Кэш маршрутов обновляется автоматически раз в неделю.")
                    }

                    group("О приложении") {
                        aboutRows
                    } footer: {
                        Text("Konduktor \(appVersion) (\(appBuild))")
                            .font(Theme.Typo.caption)
                            .foregroundStyle(Theme.Color.textTertiary)
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                }
                .padding(.horizontal, Theme.Space.screen)
                .padding(.top, Theme.Space.s)
                .padding(.bottom, Theme.Space.xxxl)
                .alert("Язык применится после перезапуска", isPresented: $isShowingLanguageAlert) {
                    Button("Понятно", role: .cancel) { }
                }
            }
            .scrollContentBackground(.hidden)
            .screenBackground()
            .navigationTitle("Настройки")
            .navigationBarTitleDisplayMode(.large)
            .appNavBarBackground()
            .task {
                TutuScheduleService.migrateLegacyDefaults()
                let migrated = TutuScheduleService.isEnabled
                if tutuEnabled != migrated { tutuEnabled = migrated }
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

    /// Заголовок предложением над карточкой, подпись под ней.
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
                VStack(spacing: 0) {
                    content()
                }
            }

            footer()
                .padding(.horizontal, Theme.Space.xs)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func groupFooter(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(Theme.Typo.caption)
            .foregroundStyle(Theme.Color.textTertiary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Внешний вид

    @ViewBuilder
    private var appearanceRows: some View {
        controlBlock(symbol: "circle.lefthalf.filled", title: "Тема оформления") {
            SegmentedBar(
                items: Theme.Appearance.allCases,
                selection: appearanceBinding,
                floating: true,
                title: { $0.title }
            )
        }

        separator

        controlBlock(symbol: "paintpalette", title: "Акцент") {
            accentPalette
        }

        separator

        glassRow

        separator

        controlBlock(symbol: "globe", title: "Язык") {
            SegmentedBar(
                items: AppLanguage.allCases,
                selection: languageBinding,
                floating: true,
                title: { $0.title }
            )
        }

        separator

        toggleRow(symbol: "textformat.size.larger", title: "Крупный таймер", isOn: $bigTimer)

        separator

        toggleRow(symbol: "sparkles", title: "Меньше анимаций", isOn: $reduceAnimations)
    }

    private var appearanceBinding: Binding<Theme.Appearance> {
        Binding(
            get: { Theme.Appearance(rawValue: appearanceRaw) ?? .system },
            set: { appearanceRaw = $0.rawValue }
        )
    }

    /// Язык пишется в `AppleLanguages` и применяется при следующем запуске.
    private var languageBinding: Binding<AppLanguage> {
        Binding(
            get: { AppLanguage(rawValue: languageRaw) ?? .system },
            set: { next in
                guard next.rawValue != languageRaw else { return }
                next.apply()
                languageRaw = next.rawValue
                if AppLanguage.needsRestartHint {
                    isShowingLanguageAlert = true
                }
            }
        )
    }

    /// Пять акцентных кружков: выбранный обведён 2 pt и помечен галочкой.
    private var accentPalette: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) {
                ForEach(Theme.AccentChoice.allCases, id: \.self) { choice in
                    swatch(choice)
                }
            }
        }
        .animation(.easeInOut(duration: SettingsMetrics.swatchAnimation), value: accentRaw)
    }

    private func swatch(_ choice: Theme.AccentChoice) -> some View {
        let isSelected = choice.rawValue == accentRaw
        let fill = choice.color(for: colorScheme)
        let ink = choice.ink(for: colorScheme)

        return Button {
            guard !isSelected else { return }
            Haptics.selection()
            accentRaw = choice.rawValue
            AppIconChanger.apply(choice)
        } label: {
            ZStack {
                Circle()
                    .fill(fill)

                if isSelected {
                    Circle()
                        .strokeBorder(Theme.Color.textPrimary, lineWidth: SettingsMetrics.swatchRing)

                    Image(systemName: "checkmark")
                        .font(.system(size: SettingsMetrics.swatchCheck, weight: .bold))
                        .foregroundStyle(ink)
                }
            }
            .frame(width: SettingsMetrics.swatchSize, height: SettingsMetrics.swatchSize)
            .frame(width: SettingsMetrics.swatchTarget, height: SettingsMetrics.swatchTarget)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(LocalizedStringKey(choice.title)))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// «Стекло»: работает только на iOS 26, ниже строка тихая и выключена.
    private var glassRow: some View {
        HStack(spacing: SettingsMetrics.iconGap) {
            Image(systemName: "drop.halffull")
                .font(.system(size: SettingsMetrics.iconSize, weight: .regular))
                .foregroundStyle(Theme.Color.textSecondary)
                .frame(width: SettingsMetrics.iconSize)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text("Стекло")
                    .font(Theme.Typo.body)
                    .foregroundStyle(Theme.Color.textPrimary)

                Text(glassCaption)
                    .font(Theme.Typo.footnote)
                    .foregroundStyle(Theme.Color.textTertiary)
                    .lineLimit(2)
            }

            Spacer(minLength: Theme.Space.s)

            Toggle("Стекло", isOn: $glassEnabled)
                .labelsHidden()
                .tint(Theme.Color.accent)
                .disabled(!isGlassSupported)
        }
        .padding(.horizontal, Theme.Space.card)
        .padding(.vertical, Theme.Space.s)
        .frame(maxWidth: .infinity, minHeight: Theme.Metric.settingsRow, alignment: .leading)
        .opacity(isGlassSupported ? 1 : SettingsMetrics.disabledOpacity)
        .allowsHitTesting(isGlassSupported)
    }

    private var isGlassSupported: Bool {
        if #available(iOS 26.0, *) { return true }
        return false
    }

    private var glassCaption: LocalizedStringKey {
        if #available(iOS 26.0, *) { return "Liquid Glass на iOS 26" }
        return "Доступно на iOS 26"
    }

    // MARK: - История

    @ViewBuilder
    private var historyRows: some View {
        Button {
            Haptics.selection()
            NotificationCenter.default.post(name: SettingsSignals.openHistory, object: nil)
        } label: {
            row(symbol: "clock.arrow.circlepath", title: "История рейсов") {
                Image(systemName: "chevron.right")
                    .font(Theme.Typo.footnote.weight(.semibold))
                    .foregroundStyle(Theme.Color.textTertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("История рейсов"))
        .accessibilityHint(Text("Открывает список завершённых рейсов."))
    }

    // MARK: - Онлайн-расписание

    @ViewBuilder
    private var onlineRows: some View {
        onlineToggleRow

        if tutuEnabled {
            separator
            onlineCheckRow
        }
    }

    /// Тумблер онлайн-графика: подпись строкой ниже, как у «Стекла».
    private var onlineToggleRow: some View {
        HStack(spacing: SettingsMetrics.iconGap) {
            Image(systemName: "calendar.badge.clock")
                .font(.system(size: SettingsMetrics.iconSize, weight: .regular))
                .foregroundStyle(Theme.Color.textSecondary)
                .frame(width: SettingsMetrics.iconSize)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text("Онлайн-график (tutu.ru)")
                    .font(Theme.Typo.body)
                    .foregroundStyle(Theme.Color.textPrimary)

                Text("Показывается в экране нового рейса, когда есть сеть.")
                    .font(Theme.Typo.footnote)
                    .foregroundStyle(Theme.Color.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: Theme.Space.s)

            Toggle("Онлайн-график (tutu.ru)", isOn: $tutuEnabled)
                .labelsHidden()
                .tint(Theme.Color.accent)
        }
        .padding(.horizontal, Theme.Space.card)
        .padding(.vertical, Theme.Space.s)
        .frame(maxWidth: .infinity, minHeight: Theme.Metric.settingsRow, alignment: .leading)
    }

    /// «Проверить подключение»: запрос за реальным расписанием, под строкой — итог.
    private var onlineCheckRow: some View {
        Button {
            runTutuCheck()
        } label: {
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                HStack(spacing: SettingsMetrics.iconGap) {
                    Image(systemName: "antenna.radiowaves.left.and.right")
                        .font(.system(size: SettingsMetrics.iconSize, weight: .regular))
                        .foregroundStyle(Theme.Color.textSecondary)
                        .frame(width: SettingsMetrics.iconSize)
                        .accessibilityHidden(true)

                    Text("Проверить подключение")
                        .font(Theme.Typo.body)
                        .foregroundStyle(Theme.Color.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)

                    Spacer(minLength: Theme.Space.s)

                    ProgressView()
                        .controlSize(.small)
                        .opacity(isCheckingOnline ? 1 : 0)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: Theme.Metric.settingsRow)

                if let onlineOutcome {
                    Text(onlineOutcome.text)
                        .font(Theme.Typo.footnote)
                        .foregroundStyle(onlineOutcome.tone)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.leading, SettingsMetrics.iconSize + SettingsMetrics.iconGap)
                }
            }
            .padding(.horizontal, Theme.Space.card)
            .padding(.vertical, Theme.Space.s)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isCheckingOnline)
        .accessibilityLabel(Text("Проверить подключение"))
        .accessibilityHint(Text("Отправляет тестовый запрос расписания на tutu.ru."))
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

        kindToggle(
            symbol: "play.circle",
            title: "Начало рейса",
            key: StorageKey.notifStartEnabled,
            defaultOn: false
        )

        separator

        kindToggle(
            symbol: "stop.circle",
            title: "Конец рейса",
            key: StorageKey.notifFinishEnabled,
            defaultOn: false
        )

        separator

        notificationAccessBlock
    }

    /// Вид уведомления: ключ свой у каждой строки, глушится мастер-тумблером.
    private func kindToggle(
        symbol: String,
        title: String,
        key: String,
        defaultOn: Bool = true
    ) -> some View {
        NotificationKindRow(
            symbol: symbol,
            title: title,
            storageKey: key,
            defaultOn: defaultOn,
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
                .minimumScaleFactor(SettingsMetrics.minScale)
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

        separator

        toggleRow(
            symbol: "map",
            title: "Карта маршрута",
            isOn: $showMap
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

        demoRow
    }

    /// «Открыть демо-рейс»: только когда активного рейса нет, иначе подпись под строкой.
    private var demoRow: some View {
        Button {
            guard store.trip == nil else {
                Haptics.warning()
                isDemoBlocked = true
                return
            }
            isDemoBlocked = false
            Haptics.success()
            store.loadDemoTrip()
            // Демо-рейс сразу виден на вкладке «Рейс».
            NotificationCenter.default.post(name: .konduktorOpenTrip, object: nil)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                row(symbol: "play.rectangle", title: "Открыть демо-рейс") {
                    Image(systemName: "chevron.right")
                        .font(Theme.Typo.footnote.weight(.semibold))
                        .foregroundStyle(Theme.Color.textTertiary)
                }

                if isDemoBlocked {
                    Text("Сначала завершите рейс")
                        .font(Theme.Typo.footnote)
                        .foregroundStyle(Theme.Color.error)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.leading, SettingsMetrics.textInset)
                        .padding(.bottom, Theme.Space.xs)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Открыть демо-рейс"))
    }

    // MARK: - Данные

    @ViewBuilder
    private var dataRows: some View {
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

    /// Строка 48pt: иконка 18 textSecondary, текст 14, аксессуар справа.
    private func row<Accessory: View>(
        symbol: String,
        title: String,
        titleColor: Color = Theme.Color.textPrimary,
        @ViewBuilder accessory: () -> Accessory
    ) -> some View {
        settingsRow(symbol: symbol, title: title, titleColor: titleColor, accessory: accessory)
    }

    /// Блок с контролом: подпись сверху, под ней сегменты или палитра.
    private func controlBlock<Content: View>(
        symbol: String,
        title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(alignment: .top, spacing: SettingsMetrics.iconGap) {
            Image(systemName: symbol)
                .font(.system(size: SettingsMetrics.iconSize, weight: .regular))
                .foregroundStyle(Theme.Color.textSecondary)
                .frame(width: SettingsMetrics.iconSize)
                .padding(.top, 1)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: Theme.Space.s) {
                Text(LocalizedStringKey(title))
                    .font(Theme.Typo.body)
                    .foregroundStyle(Theme.Color.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)

                content()
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.Space.card)
        .padding(.vertical, Theme.Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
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

    /// Проверка связи с tutu.ru: тестовый запрос «Саратов-1 → Балаково»
    /// с защитой от повторного запуска.
    private func runTutuCheck() {
        guard !isCheckingOnline else { return }
        isCheckingOnline = true
        onlineOutcome = nil

        Task { @MainActor in
            defer { isCheckingOnline = false }
            do {
                let schedule = try await TutuScheduleService.search(
                    from: "Саратов-1",
                    to: "Балаково",
                    day: Date()
                )
                onlineOutcome = .ok(tutuSummary(schedule))
                Haptics.success()
            } catch {
                onlineOutcome = .failure(TutuScheduleService.describe(error))
                Haptics.warning()
            }
        }
    }

    /// «Найдено 12 поездов · первый 047Ж 14:16».
    private func tutuSummary(_ schedule: TutuSchedule) -> String {
        guard let first = schedule.trains.first else {
            return String(localized: "Поездов не найдено")
        }
        let clock = first.departure ?? first.arrival ?? "—"
        return String(localized: "Найдено \(schedule.trains.count) поездов · первый \(first.number) \(clock)")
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
