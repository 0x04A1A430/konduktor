import Foundation
import Core

/// Настройки онлайн-расписания, прочитанные из хранилища.
/// Живут рядом с экраном настроек: тумблер и ключ пишутся `@AppStorage`,
/// а клиент собирается по требованию из тех же значений.
@MainActor
enum OnlineScheduleSettings {
    /// Тумблер «Яндекс Расписание»: по умолчанию выключен.
    static var isEnabled: Bool {
        UserDefaults.standard.bool(forKey: StorageKey.yandexEnabled)
    }

    /// Ключ API без пробелов по краям; пустая строка, если он не задан.
    static var apiKey: String {
        let raw = UserDefaults.standard.string(forKey: StorageKey.yandexAPIKey) ?? ""
        return raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Клиент Яндекс Расписания; `nil`, если тумблер выключен или ключа нет.
    static var client: YandexRaspClient? {
        guard isEnabled else { return nil }
        let key = apiKey
        guard !key.isEmpty else { return nil }
        return YandexRaspClient(config: YandexRaspConfig(apiKey: key))
    }
}
