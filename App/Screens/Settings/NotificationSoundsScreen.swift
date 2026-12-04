import SwiftUI
import AVFoundation

// MARK: - Row

/// Строка вида уведомления: текущий звук в меню и кнопка превью 44 pt.
/// Ключ `@AppStorage` приходит извне, поэтому создаётся в `init`.
private struct NotificationSoundRow: View {
    let kind: NotificationKind
    let symbol: String
    let title: String
    let disabled: Bool
    let onPreview: (SoundOption) -> Void

    @AppStorage private var optionID: String

    init(
        kind: NotificationKind,
        symbol: String,
        title: String,
        disabled: Bool,
        onPreview: @escaping (SoundOption) -> Void
    ) {
        self.kind = kind
        self.symbol = symbol
        self.title = title
        self.disabled = disabled
        self.onPreview = onPreview
        _optionID = AppStorage(
            wrappedValue: NotificationSoundCatalog.defaultOptionID(for: kind),
            NotificationSoundCatalog.storageKey(for: kind)
        )
    }

    private var current: SoundOption {
        NotificationSoundCatalog.option(id: optionID) ?? NotificationSoundCatalog.system
    }

    var body: some View {
        HStack(spacing: SettingsMetrics.iconGap) {
            Image(systemName: symbol)
                .font(.system(size: SettingsMetrics.iconSize, weight: .regular))
                .foregroundStyle(Theme.Color.textSecondary)
                .frame(width: SettingsMetrics.iconSize)
                .accessibilityHidden(true)

            Text(LocalizedStringKey(title))
                .font(Theme.Typo.body)
                .foregroundStyle(Theme.Color.textPrimary)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: Theme.Space.s)

            if current.canPreview {
                previewButton
            }

            optionMenu
        }
        .padding(.horizontal, Theme.Space.card)
        .frame(maxWidth: .infinity, minHeight: Theme.Metric.settingsRow, alignment: .leading)
        .opacity(disabled ? SettingsMetrics.disabledOpacity : 1)
        .allowsHitTesting(!disabled)
    }

    /// Превью файла из бандла; у «Системного» и «Без звука» кнопки нет.
    private var previewButton: some View {
        Button {
            Haptics.selection()
            onPreview(current)
        } label: {
            Image(systemName: "play.circle")
                .font(.system(size: 20, weight: .regular))
                .foregroundStyle(Theme.Color.accentText)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Прослушать звук"))
    }

    private var optionMenu: some View {
        Menu {
            ForEach(NotificationSoundCatalog.options) { option in
                Button {
                    Haptics.selection()
                    optionID = option.id
                } label: {
                    if option.id == current.id {
                        Label(option.title, systemImage: "checkmark")
                    } else {
                        Text(option.title)
                    }
                }
            }
        } label: {
            HStack(spacing: Theme.Space.xs) {
                Text(LocalizedStringKey(current.title))
                    .font(Theme.Typo.subhead)
                    .foregroundStyle(Theme.Color.textPrimary)
                    .lineLimit(1)

                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Theme.Color.textTertiary)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(Text("Выбрать звук"))
    }
}

// MARK: - Screen

/// Подэкран звуков: свой вариант для каждого вида уведомления.
struct NotificationSoundsScreen: View {
    @AppStorage(StorageKey.notificationsEnabled) private var notificationsEnabled = true
    @AppStorage(StorageKey.notifSound) private var notificationSound = true

    @State private var player: AVAudioPlayer?

    private let kinds: [NotificationKind] = [
        .arrivalLead,
        .departureLead,
        .delayChanged,
        .tripStarted,
        .tripFinished,
        .stationReminder
    ]

    private var isDisabled: Bool {
        !notificationsEnabled || !notificationSound
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.xl) {
                SettingsGroup("Звуки уведомлений") {
                    ForEach(kinds.indices, id: \.self) { index in
                        if index > 0 {
                            SettingsSeparator()
                        }
                        NotificationSoundRow(
                            kind: kinds[index],
                            symbol: symbol(for: kinds[index]),
                            title: title(for: kinds[index]),
                            disabled: isDisabled,
                            onPreview: preview
                        )
                    }
                } footer: {
                    Text("Для каждого вида уведомления можно выбрать свой звук.")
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
        .navigationTitle("Звуки уведомлений")
        .navigationBarTitleDisplayMode(.inline)
        .appNavBarBackground()
        .onDisappear {
            player?.stop()
            player = nil
        }
    }

    // MARK: - Kind metadata

    private func symbol(for kind: NotificationKind) -> String {
        switch kind {
        case .arrivalLead: return "arrow.down.to.line"
        case .departureLead: return "arrow.up.to.line"
        case .delayChanged: return "clock.arrow.circlepath"
        case .tripStarted: return "play.circle"
        case .tripFinished: return "stop.circle"
        case .stationReminder: return "bell.badge"
        }
    }

    private func title(for kind: NotificationKind) -> String {
        switch kind {
        case .arrivalLead: return "Прибытие"
        case .departureLead: return "Отправление"
        case .delayChanged: return "Изменение задержки"
        case .tripStarted: return "Начало рейса"
        case .tripFinished: return "Конец рейса"
        case .stationReminder: return "Напоминание"
        }
    }

    // MARK: - Preview

    /// Локальный WAV из бандла: без сети, уважает переключатель «Без звука».
    private func preview(_ option: SoundOption) {
        guard let url = NotificationSoundCatalog.previewURL(for: option) else { return }

        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
        try? session.setActive(true)

        player?.stop()
        player = try? AVAudioPlayer(contentsOf: url)
        player?.play()
    }
}
