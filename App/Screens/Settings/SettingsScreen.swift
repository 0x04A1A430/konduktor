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

// MARK: - Online schedule check

/// Ссылка на страницу бесплатного ключа API Яндекс Расписания.
private let yandexDeveloperURL = URL(string: "https://yandex.ru/dev/rasp")!

/// Состояние строки «Проверить подключение».
private enum OnlineCheckState {
    case idle
    case running
    case success(count: Int, trainNumber: String, departure: String)
    case failure(OnlineCheckFailure)
}

/// Почему проверка не удалась — по одному сообщению на каждый случай.
private enum OnlineCheckFailure {
    case missingKey
    case badURL
    case unauthorized
    case rateLimited
    case badStatus(Int)
    case decoding
    case empty
    case network
    case unknown

    var message: LocalizedStringKey {
        switch self {
        case .missingKey:
            return "Сначала введите ключ API."
        case .badURL:
            return "Неверный адрес сервиса."
        case .unauthorized:
            return "Неверный ключ — проверьте его на yandex.ru/dev/rasp."
        case .rateLimited:
            return "Лимит запросов — попробуйте позже."
        case let .badStatus(code):
            return "Сервер ответил \(String(code))."
        case .decoding:
            return "Не удалось прочитать ответ сервера."
        case .empty:
            return "Поездов не нашлось."
        case .network:
            return "Нет сети — проверьте подключение."
        case .unknown:
            return "Не удалось проверить подключение."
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
    @AppStorage(StorageKey.confirmEnd) private var confirmEnd = true

    // Время
    @AppStorage(StorageKey.showSeconds) private var showSeconds = true
    @AppStorage(StorageKey.showDepartureTime) private var showDepartureTime = true
    @AppStorage(StorageKey.use24h) private var use24h = true

    // Подсказки
    @AppStorage(StorageKey.hintWidget) private var hintWidget = false

    // Онлайн-расписание
    @AppStorage(StorageKey.yandexEnabled) private var yandexEnabled = false
    @AppStorage(StorageKey.yandexAPIKey) private var yandexAPIKey = ""

    @State private var isKeyRevealed = false
    @State private var connectionCheck: OnlineCheckState = .idle

    @State private var notificationAccess: NotificationAccess = .notAsked
    @State private var isShowingClearHistoryAlert = false
    @State private var isShowingLanguageAlert = false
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

                    group("История") {
                        historyRows
                    } footer: {
                        groupFooter("Хранится на устройстве.")
                    }

                    onlineScheduleSection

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

    /// Секция после «Истории»: тумблер, ключ API и проверка подключения.
    /// Пока тумблер выключен, строки видны, но приглушены и не нажимаются.
    private var onlineScheduleSection: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text("Онлайн-расписание")
                .font(Theme.Typo.sectionTitle)
                .foregroundStyle(Theme.Color.textSecondary)
                .padding(.horizontal, Theme.Space.xs)

            Panel(padding: 0) {
                VStack(spacing: 0) {
                    toggleRow(
                        symbol: "calendar",
                        title: "Яндекс Расписание",
                        isOn: $yandexEnabled
                    )

                    VStack(spacing: 0) {
                        separator
                        apiKeyRow
                        separator
                        connectionCheckRow
                    }
                    .opacity(yandexEnabled ? 1 : SettingsMetrics.disabledOpacity)
                    .allowsHitTesting(yandexEnabled)
                }
            }

            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                onlineKeyFooter
                groupFooter("Результаты кешируются на 24 часа. Без сети приложение работает по офлайн-графику.")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Ключ в строке 44 pt: утопленная плашка, моноширинный ввод 12 pt,
    /// вставка из буфера и «глаз» с точками вместо символов.
    private var apiKeyRow: some View {
        HStack(spacing: SettingsMetrics.iconGap) {
            Image(systemName: "key")
                .font(.system(size: SettingsMetrics.iconSize, weight: .regular))
                .foregroundStyle(Theme.Color.textSecondary)
                .frame(width: SettingsMetrics.iconSize)
                .accessibilityHidden(true)

            HStack(spacing: Theme.Space.inline) {
                Group {
                    if isKeyRevealed {
                        TextField("Ключ API", text: $yandexAPIKey)
                    } else {
                        SecureField("Ключ API", text: $yandexAPIKey)
                    }
                }
                .font(.system(size: 12, weight: .regular, design: .monospaced))
                .foregroundStyle(Theme.Color.textPrimary)
                .tint(Theme.Color.accent)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .accessibilityLabel(Text("Ключ API"))

                keyAccessoryButton(symbol: "doc.on.clipboard", label: "Вставить ключ") {
                    pasteAPIKey()
                }

                keyAccessoryButton(
                    symbol: isKeyRevealed ? "eye.slash" : "eye",
                    label: isKeyRevealed ? "Скрыть ключ" : "Показать ключ"
                ) {
                    isKeyRevealed.toggle()
                }
            }
            .padding(.leading, Theme.Space.s)
            .padding(.trailing, Theme.Space.xs)
            .frame(height: 32)
            .background(
                RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous)
                    .fill(Theme.Color.inset)
            )
        }
        .padding(.horizontal, Theme.Space.card)
        .frame(maxWidth: .infinity, minHeight: Theme.Metric.fieldHeight, alignment: .leading)
    }

    private func keyAccessoryButton(
        symbol: String,
        label: String,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(Theme.Color.textSecondary)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(LocalizedStringKey(label)))
    }

    /// «Проверить подключение»: спиннер во время запроса, результат строкой ниже.
    private var connectionCheckRow: some View {
        Button {
            guard !isCheckingConnection else { return }
            Haptics.selection()
            Task { await runConnectionCheck() }
        } label: {
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                HStack(spacing: SettingsMetrics.iconGap) {
                    Image(systemName: "bolt.horizontal")
                        .font(.system(size: SettingsMetrics.iconSize, weight: .regular))
                        .foregroundStyle(Theme.Color.textSecondary)
                        .frame(width: SettingsMetrics.iconSize)
                        .accessibilityHidden(true)

                    Text("Проверить подключение")
                        .font(Theme.Typo.body)
                        .foregroundStyle(Theme.Color.textPrimary)

                    Spacer(minLength: Theme.Space.s)

                    if isCheckingConnection {
                        ProgressView()
                            .controlSize(.small)
                            .tint(Theme.Color.accent)
                    }
                }

                if let result = connectionCheckResult {
                    Text(result.text)
                        .font(Theme.Typo.footnote)
                        .foregroundStyle(result.tone)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.leading, SettingsMetrics.textInset)
                }
            }
            .padding(.horizontal, Theme.Space.card)
            .padding(.vertical, Theme.Space.s)
            .frame(maxWidth: .infinity, minHeight: Theme.Metric.settingsRow, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Проверить подключение"))
    }

    private var isCheckingConnection: Bool {
        if case .running = connectionCheck { return true }
        return false
    }

    /// Строка результата: «Найдено N поездов · первый 047Ж 18:40» или причина отказа.
    private var connectionCheckResult: (text: LocalizedStringKey, tone: Color)? {
        switch connectionCheck {
        case .idle, .running:
            return nil
        case let .success(count, trainNumber, departure):
            return ("Найдено \(count) поездов · первый \(trainNumber) \(departure)", Theme.Color.ok)
        case let .failure(failure):
            return (failure.message, Theme.Color.error)
        }
    }

    /// Подпись-ссылка на страницу бесплатного ключа.
    private var onlineKeyFooter: some View {
        Link(destination: yandexDeveloperURL) {
            Text("Бесплатный ключ: yandex.ru/dev/rasp")
                .font(Theme.Typo.caption)
                .foregroundStyle(Theme.Color.accentText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, Theme.Space.xs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityLabel(Text("Открыть страницу бесплатного ключа API"))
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

    /// Вставка ключа из буфера обмена (с обрезкой переводов строк).
    private func pasteAPIKey() {
        guard let value = UIPasteboard.general.string else { return }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        yandexAPIKey = trimmed
        Haptics.selection()
    }

    /// Проверка ключа: реальный поиск Балаково → Москва-Казанская на сегодня.
    @MainActor
    private func runConnectionCheck() async {
        guard let client = OnlineScheduleSettings.client else {
            connectionCheck = .failure(.missingKey)
            Haptics.warning()
            return
        }

        connectionCheck = .running

        do {
            let segments = try await client.search(
                from: "Балаково",
                to: "Москва-Казанская",
                date: Date()
            )
            guard let first = segments.first else {
                connectionCheck = .failure(.empty)
                Haptics.warning()
                return
            }
            connectionCheck = .success(
                count: segments.count,
                trainNumber: first.trainNumber,
                departure: TripFormat.clock(first.departure, in: .current)
            )
            Haptics.success()
        } catch {
            connectionCheck = .failure(Self.failure(for: error))
            Haptics.warning()
        }
    }

    /// Ошибка клиента Яндекс Расписания → сообщение для строки проверки.
    private static func failure(for error: Error) -> OnlineCheckFailure {
        if let raspError = error as? YandexRaspError {
            switch raspError {
            case .missingKey: return .missingKey
            case .badURL: return .badURL
            case .unauthorized: return .unauthorized
            case .rateLimited: return .rateLimited
            case let .badResponse(code): return .badStatus(code)
            case .decoding: return .decoding
            case .empty: return .empty
            }
        }
        if error is URLError {
            return .network
        }
        return .unknown
    }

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
