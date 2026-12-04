import SwiftUI
import Core

// MARK: - Metrics

/// Общие метрики строк настроек: экран и подэкраны.
enum SettingsMetrics {
    /// Строка настроек: иконка 18 слева, текст с 52, контрол справа.
    static let iconSize: CGFloat = Theme.Metric.settingsIconInset
    static let textInset: CGFloat = 52
    static let iconGap: CGFloat = textInset - Theme.Space.card - iconSize
    static let disabledOpacity: Double = 0.4
    static let minScale: CGFloat = 0.75

    /// Сегмент «Режим времени»: подпись 12 pt, сжатие до 0.8 — без «…»
    /// на узких экранах (iPhone SE) и в английской локали.
    static let segmentLabelSize: CGFloat = 12
    static let segmentMinScale: CGFloat = 0.8

    /// Палитра акцента: кружки 36 pt в строке 44 pt.
    static let swatchSize: CGFloat = 36
    static let swatchTarget: CGFloat = 44
    static let swatchRing: CGFloat = 2
    static let swatchCheck: CGFloat = 12
    static let swatchAnimation: Double = 0.15
}

// MARK: - Notifications

/// Сигналы, которые ловит RootView.
enum SettingsSignals {
    /// Открыть историю рейсов.
    static let openHistory = Notification.Name("konduktor.openHistory")
}

// MARK: - Row

/// Строка 48pt: иконка 18 textSecondary, текст 14, аксессуар справа.
/// Общая для экрана, подэкранов и тумблеров видов уведомлений.
func settingsRow<Accessory: View>(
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

/// Волосяная линия, подрезанная до текстовой колонки (52 от края карточки).
struct SettingsSeparator: View {
    var body: some View {
        Rule(color: Theme.Color.borderSubtle, height: Theme.Metric.hairline)
            .padding(.leading, SettingsMetrics.textInset)
    }
}

// MARK: - Toggle row

/// Тумблер с иконкой и подписью: общий для экрана и подэкранов.
struct SettingsToggleRow: View {
    let symbol: String
    let title: String
    @Binding var isOn: Bool
    var disabled: Bool = false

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

// MARK: - Control block

/// Блок с контролом: подпись сверху, под ней сегменты, палитра или пояснение.
struct SettingsControlBlock<Content: View>: View {
    let symbol: String
    let title: String
    private let content: Content

    init(
        symbol: String,
        title: String,
        @ViewBuilder content: () -> Content
    ) {
        self.symbol = symbol
        self.title = title
        self.content = content()
    }

    var body: some View {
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

                content
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.Space.card)
        .padding(.vertical, Theme.Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Detail row

/// Строка с пояснением: та же колонка 52, две строки текста.
struct SettingsDetailRow: View {
    let symbol: String
    let title: String
    let detail: LocalizedStringKey

    var body: some View {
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
}

// MARK: - Chip block

/// Интервалы-чипы: подпись сверху, выбранный интервал акцентный.
struct SettingsChipBlock: View {
    let symbol: String
    let title: String
    let values: [Int]
    let selection: Int
    var disabled: Bool = false
    let onSelect: (Int) -> Void

    var body: some View {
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
        .opacity(disabled ? SettingsMetrics.disabledOpacity : 1)
        .allowsHitTesting(!disabled)
    }
}

// MARK: - Group

/// Заголовок предложением над карточкой, подпись под ней.
struct SettingsGroup<Content: View, Footer: View>: View {
    let title: String
    private let content: Content
    private let footer: Footer

    init(
        _ title: String,
        @ViewBuilder content: () -> Content,
        @ViewBuilder footer: () -> Footer
    ) {
        self.title = title
        self.content = content()
        self.footer = footer()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text(LocalizedStringKey(title))
                .font(Theme.Typo.sectionTitle)
                .foregroundStyle(Theme.Color.textSecondary)
                .padding(.horizontal, Theme.Space.xs)

            Panel(padding: 0) {
                VStack(spacing: 0) {
                    content
                }
            }

            footer
                .padding(.horizontal, Theme.Space.xs)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension SettingsGroup where Footer == EmptyView {
    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.init(title, content: content, footer: { EmptyView() })
    }
}

// MARK: - tutu check outcome

/// Итог проверки подключения к tutu.ru: строка и её тон.
enum TutuCheckOutcome {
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

/// Короткий индекс разделов: тяжёлые блоки вынесены в подэкраны,
/// лёгкие (время, рейс, онлайн, данные, о приложении) остаются здесь.
struct SettingsScreen: View {
    @EnvironmentObject private var store: TripStore

    // Время
    @AppStorage(StorageKey.timeMode) private var timeModeRaw = TimeMode.station.rawValue
    @AppStorage(StorageKey.showSeconds) private var showSeconds = true
    @AppStorage(StorageKey.showDepartureTime) private var showDepartureTime = true
    @AppStorage(StorageKey.use24h) private var use24h = true

    // Рейс
    @AppStorage(StorageKey.showTechnical) private var showTechnical = true
    @AppStorage(StorageKey.autoScroll) private var autoScroll = true
    @AppStorage(StorageKey.showMap) private var showMap = true
    @AppStorage(StorageKey.liveActivityEnabled) private var liveActivityEnabled = true
    @AppStorage(StorageKey.mapLabels) private var showsMapAnnotations = false
    @AppStorage(StorageKey.confirmEnd) private var confirmEnd = true

    // Подсказки
    @AppStorage(StorageKey.hintWidget) private var hintWidget = false

    // Онлайн-расписание tutu.ru
    @AppStorage(StorageKey.tutuEnabled) private var tutuEnabled = false

    @State private var isShowingClearHistoryAlert = false
    @State private var isDemoBlocked = false
    @State private var cacheLastRun: Date?
    @State private var isCheckingOnline = false
    @State private var onlineOutcome: TutuCheckOutcome?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.xl) {
                    indexPanel

                    SettingsGroup("Время") {
                        timeRows
                    } footer: {
                        groupFooter("Единый пояс применяется на всех экранах приложения.")
                    }

                    SettingsGroup("Рейс") {
                        tripRows
                    } footer: {
                        groupFooter("Влияет на экран текущего рейса.")
                    }

                    SettingsGroup("Онлайн-расписание") {
                        onlineRows
                    } footer: {
                        groupFooter("Данные с tutu.ru. Без сети — офлайн-график.")
                    }

                    SettingsGroup("Данные") {
                        dataRows
                    } footer: {
                        groupFooter("Кэш маршрутов обновляется автоматически раз в неделю.")
                    }

                    SettingsGroup("О приложении") {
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

    // MARK: - Index

    /// Два раздела с собственными экранами.
    private var indexPanel: some View {
        Panel(padding: 0) {
            VStack(spacing: 0) {
                indexLink(
                    symbol: "circle.lefthalf.filled",
                    title: "Внешний вид",
                    subtitle: "Тема, акцент, язык"
                ) {
                    AppearanceSettingsScreen()
                }

                SettingsSeparator()

                indexLink(
                    symbol: "bell",
                    title: "Уведомления",
                    subtitle: "Напоминания и виды"
                ) {
                    NotificationSettingsScreen()
                }
            }
        }
    }

    private func indexLink<Destination: View>(
        symbol: String,
        title: String,
        subtitle: LocalizedStringKey,
        @ViewBuilder destination: () -> Destination
    ) -> some View {
        NavigationLink(destination: destination()) {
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

                    Text(subtitle)
                        .font(Theme.Typo.footnote)
                        .foregroundStyle(Theme.Color.textTertiary)
                }

                Spacer(minLength: Theme.Space.s)

                Image(systemName: "chevron.right")
                    .font(Theme.Typo.footnote.weight(.semibold))
                    .foregroundStyle(Theme.Color.textTertiary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, Theme.Space.card)
            .padding(.vertical, Theme.Space.s)
            .frame(maxWidth: .infinity, minHeight: Theme.Metric.settingsRow, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(LocalizedStringKey(title)))
        .accessibilityHint(Text(subtitle))
    }

    // MARK: - Groups

    private func groupFooter(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(Theme.Typo.caption)
            .foregroundStyle(Theme.Color.textTertiary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Время

    @ViewBuilder
    private var timeRows: some View {
        SettingsControlBlock(symbol: "clock", title: "Режим времени") {
            SegmentedBar(
                items: TimeMode.allCases,
                selection: timeModeBinding,
                floating: true,
                labelSize: SettingsMetrics.segmentLabelSize,
                minScale: SettingsMetrics.segmentMinScale,
                title: { $0.title }
            )

            Text("Местное — время каждой остановки по её поясу; МСК — везде по Москве; Телефон — по поясу устройства")
                .font(Theme.Typo.footnote)
                .foregroundStyle(Theme.Color.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }

        SettingsSeparator()

        SettingsToggleRow(symbol: "timer", title: "Секунды в таймере", isOn: $showSeconds)

        SettingsSeparator()

        SettingsToggleRow(
            symbol: "clock",
            title: "Показывать время отправления",
            isOn: $showDepartureTime
        )

        SettingsSeparator()

        SettingsToggleRow(symbol: "24.circle", title: "24-часовой формат", isOn: $use24h)
    }

    private var timeModeBinding: Binding<TimeMode> {
        Binding(
            get: { TimeMode(rawValue: timeModeRaw) ?? .station },
            set: { timeModeRaw = $0.rawValue }
        )
    }

    // MARK: - Рейс

    @ViewBuilder
    private var tripRows: some View {
        SettingsToggleRow(
            symbol: "tram",
            title: "Показывать технические станции",
            isOn: $showTechnical
        )

        SettingsSeparator()

        SettingsToggleRow(
            symbol: "arrow.down.forward.and.arrow.up.backward",
            title: "Автопрокрутка к текущей станции",
            isOn: $autoScroll
        )

        SettingsSeparator()

        SettingsToggleRow(symbol: "map", title: "Карта маршрута", isOn: $showMap)

        SettingsSeparator()

        SettingsToggleRow(
            symbol: "platter.filled.top.iphone",
            title: "Live Activity и остров",
            isOn: $liveActivityEnabled
        )

        SettingsSeparator()

        mapLabelsRow

        SettingsSeparator()

        SettingsToggleRow(
            symbol: "checkmark.seal",
            title: "Подтверждать завершение рейса",
            isOn: $confirmEnd
        )

        SettingsSeparator()

        demoRow
    }

    /// Обозначения карты Apple: тумблер и одна строка пояснения под ним.
    private var mapLabelsRow: some View {
        HStack(spacing: SettingsMetrics.iconGap) {
            Image(systemName: "mappin.and.ellipse")
                .font(.system(size: SettingsMetrics.iconSize, weight: .regular))
                .foregroundStyle(Theme.Color.textSecondary)
                .frame(width: SettingsMetrics.iconSize)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text("Обозначения карты")
                    .font(Theme.Typo.body)
                    .foregroundStyle(Theme.Color.textPrimary)

                Text("Скрывает значки POI, дома и пробки карты Apple. Названия городов и дорог карта рисует сама — их API скрыть не даёт.")
                    .font(Theme.Typo.footnote)
                    .foregroundStyle(Theme.Color.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: Theme.Space.s)

            Toggle("Обозначения карты", isOn: $showsMapAnnotations)
                .labelsHidden()
                .tint(Theme.Color.accent)
        }
        .padding(.horizontal, Theme.Space.card)
        .padding(.vertical, Theme.Space.s)
        .frame(maxWidth: .infinity, minHeight: Theme.Metric.settingsRow, alignment: .leading)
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
                settingsRow(symbol: "play.rectangle", title: "Открыть демо-рейс") {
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

    // MARK: - Онлайн-расписание

    @ViewBuilder
    private var onlineRows: some View {
        onlineToggleRow

        if tutuEnabled {
            SettingsSeparator()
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

    // MARK: - Данные

    @ViewBuilder
    private var dataRows: some View {
        Button {
            Haptics.selection()
            NotificationCenter.default.post(name: SettingsSignals.openHistory, object: nil)
        } label: {
            settingsRow(symbol: "clock.arrow.circlepath", title: "История рейсов") {
                Image(systemName: "chevron.right")
                    .font(Theme.Typo.footnote.weight(.semibold))
                    .foregroundStyle(Theme.Color.textTertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("История рейсов"))
        .accessibilityHint(Text("Открывает список завершённых рейсов."))

        SettingsSeparator()

        Button {
            Haptics.selection()
            isShowingClearHistoryAlert = true
        } label: {
            settingsRow(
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

        SettingsSeparator()

        Button {
            Haptics.success()
            hintWidget = false
        } label: {
            settingsRow(symbol: "lightbulb", title: "Сбросить подсказки") {
                Image(systemName: "arrow.counterclockwise")
                    .font(Theme.Typo.footnote.weight(.semibold))
                    .foregroundStyle(Theme.Color.textTertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Сбросить подсказки"))

        SettingsSeparator()

        Button {
            clearCache()
        } label: {
            SettingsDetailRow(
                symbol: "internaldrive",
                title: "Очистить кэш",
                detail: cacheDetail
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Очистить кэш"))

        SettingsSeparator()

        SettingsDetailRow(
            symbol: "map",
            title: "Кэш маршрутов",
            detail: "Автоматический сброс раз в неделю"
        )

        SettingsSeparator()

        scheduleRow
    }

    /// «Расписание»: вшитый график и дата его сборки. Только чтение.
    private var scheduleRow: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsDetailRow(
                symbol: "calendar",
                title: "Расписание",
                detail: "офлайн-график от \(ScheduleCatalog.dataVersionDateHuman)"
            )

            Text("График вшит в приложение и не требует интернета.")
                .font(Theme.Typo.caption)
                .foregroundStyle(Theme.Color.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, SettingsMetrics.textInset)
                .padding(.trailing, Theme.Space.card)
                .padding(.bottom, Theme.Space.s)
        }
    }

    // MARK: - О приложении

    @ViewBuilder
    private var aboutRows: some View {
        settingsRow(symbol: "info.circle", title: "Версия") {
            Text(appVersion)
                .font(Theme.Typo.data)
                .foregroundStyle(Theme.Color.textSecondary)
        }

        SettingsSeparator()

        settingsRow(symbol: "hammer", title: "Сборка") {
            Text(appBuild)
                .font(Theme.Typo.data)
                .foregroundStyle(Theme.Color.textSecondary)
        }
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
        let time = TimeDisplay.clock(last, at: .current)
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

    // MARK: - Bundle

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }

    private var appBuild: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
    }
}
