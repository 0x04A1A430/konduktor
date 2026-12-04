import SwiftUI
import UIKit
import UserNotifications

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

// MARK: - Screen

/// Подэкран уведомлений: мастер, интервалы, виды, звук/вибрация и доступ.
struct NotificationSettingsScreen: View {
    @AppStorage(StorageKey.notificationsEnabled) private var notificationsEnabled = true
    @AppStorage(StorageKey.leadArrival) private var leadArrival = 10
    @AppStorage(StorageKey.leadDeparture) private var leadDeparture = 5
    @AppStorage(StorageKey.notifSound) private var notificationSound = true
    @AppStorage(StorageKey.notifHaptics) private var notificationHaptics = true

    @State private var notificationAccess: NotificationAccess = .notAsked

    private let arrivalLeads = [5, 10, 15, 30]
    private let departureLeads = [2, 5, 10]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.xl) {
                SettingsGroup("Уведомления") {
                    notificationRows
                } footer: {
                    Text("Напоминания приходят до прибытия и отправления.")
                        .font(Theme.Typo.caption)
                        .foregroundStyle(Theme.Color.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, Theme.Space.screen)
            .padding(.top, Theme.Space.s)
            .padding(.bottom, Theme.Space.xxxl)
        }
        .scrollContentBackground(.hidden)
        .screenBackground()
        .navigationTitle("Уведомления")
        .navigationBarTitleDisplayMode(.inline)
        .appNavBarBackground()
        .task {
            await refreshNotificationAccess()
        }
        .onChangeCompat(of: notificationsEnabled) { isOn in
            guard isOn else { return }
            Task { await requestNotificationAccess() }
        }
    }

    // MARK: - Rows

    @ViewBuilder
    private var notificationRows: some View {
        notificationLeadRows
        notificationKindRows
        notificationAccessBlock
    }

    /// Мастер, интервалы и звук: первый кусок карточки (лимит ViewBuilder — 10).
    @ViewBuilder
    private var notificationLeadRows: some View {
        SettingsToggleRow(
            symbol: "bell",
            title: "Уведомления",
            isOn: $notificationsEnabled
        )

        SettingsSeparator()

        SettingsChipBlock(
            symbol: "arrow.down.to.line",
            title: "До прибытия, мин",
            values: arrivalLeads,
            selection: leadArrival,
            disabled: !notificationsEnabled
        ) { leadArrival = $0 }

        SettingsSeparator()

        SettingsChipBlock(
            symbol: "arrow.up.to.line",
            title: "До отправления, мин",
            values: departureLeads,
            selection: leadDeparture,
            disabled: !notificationsEnabled
        ) { leadDeparture = $0 }

        SettingsSeparator()

        // Второй кусок — Group: у ViewBuilder лимит десять детей.
        Group {
            SettingsToggleRow(
                symbol: "speaker.wave.2",
                title: "Звук",
                isOn: $notificationSound,
                disabled: !notificationsEnabled
            )

            SettingsSeparator()

            SettingsToggleRow(
                symbol: "iphone.radiowaves.left.and.right",
                title: "Вибрация",
                isOn: $notificationHaptics,
                disabled: !notificationsEnabled
            )

            SettingsSeparator()

            soundLinkRow

            SettingsSeparator()
        }
    }

    /// Переход к выбору звука для каждого вида.
    private var soundLinkRow: some View {
        NavigationLink {
            NotificationSoundsScreen()
        } label: {
            settingsRow(symbol: "music.note.list", title: "Звуки уведомлений") {
                Image(systemName: "chevron.right")
                    .font(Theme.Typo.footnote.weight(.semibold))
                    .foregroundStyle(Theme.Color.textTertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Звуки уведомлений"))
    }

    /// Пять видов уведомлений: второй кусок карточки.
    @ViewBuilder
    private var notificationKindRows: some View {
        kindToggle(symbol: "arrow.down.to.line", title: "Прибытие", key: StorageKey.notifArrivalEnabled)

        SettingsSeparator()

        kindToggle(
            symbol: "arrow.up.to.line",
            title: "Отправление",
            key: StorageKey.notifDepartureEnabled
        )

        SettingsSeparator()

        kindToggle(
            symbol: "clock.arrow.circlepath",
            title: "Изменение задержки",
            key: StorageKey.notifDelayEnabled
        )

        SettingsSeparator()

        kindToggle(
            symbol: "play.circle",
            title: "Начало рейса",
            key: StorageKey.notifStartEnabled,
            defaultOn: false
        )

        SettingsSeparator()

        kindToggle(
            symbol: "stop.circle",
            title: "Конец рейса",
            key: StorageKey.notifFinishEnabled,
            defaultOn: false
        )

        SettingsSeparator()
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
        settingsRow(symbol: "bell.badge", title: "Доступ к уведомлениям") {
            Text(LocalizedStringKey(notificationAccess.title))
                .font(Theme.Typo.footnote)
                .foregroundStyle(notificationAccess.tone)
                .lineLimit(1)
                .minimumScaleFactor(SettingsMetrics.minScale)
        }

        if notificationAccess == .denied {
            SettingsSeparator()

            Button {
                Haptics.selection()
                openSystemSettings()
            } label: {
                settingsRow(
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

    // MARK: - Actions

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
}
