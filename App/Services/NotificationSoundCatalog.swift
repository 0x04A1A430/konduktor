import Foundation
import UserNotifications

// MARK: - Option

/// Вариант звука уведомления: файл из бандла, системный звук или тишина.
struct SoundOption: Identifiable, Equatable {
    /// Источник звука.
    enum Source: Equatable {
        /// WAV-файл из `App/Sounds`.
        case bundled(String)
        /// `UNNotificationSound.default`.
        case system
        /// Уведомление приходит молча (`sound == nil`).
        case silent
    }

    let id: String
    let title: String
    let source: Source

    /// Имя файла для вариантов из бандла; `nil` у системного и тишины.
    var fileName: String? {
        guard case .bundled(let name) = source else { return nil }
        return name
    }

    /// Есть что проигрывать в превью.
    var canPreview: Bool {
        fileName != nil
    }
}

// MARK: - Catalog

/// Пять вариантов звука и ключи `notif.sound.<kind>` для каждого вида.
/// Файлы синтезирует `Tools/make_sounds.py` и кладёт в `App/Sounds`;
/// XcodeGen тянет их из `sources: App`, поэтому в бандле они лежат в корне.
enum NotificationSoundCatalog {

    // MARK: Options

    static let train = SoundOption(id: "train", title: "Поезд", source: .bundled("arrival.wav"))
    static let departure = SoundOption(id: "departure", title: "Отправление", source: .bundled("departure.wav"))
    static let reminder = SoundOption(id: "reminder", title: "Напоминание", source: .bundled("reminder.wav"))
    static let system = SoundOption(id: "system", title: "Системный", source: .system)
    static let silent = SoundOption(id: "silent", title: "Без звука", source: .silent)

    /// Порядок в меню выбора.
    static let options: [SoundOption] = [train, departure, reminder, system, silent]

    static func option(id: String) -> SoundOption? {
        options.first { $0.id == id }
    }

    // MARK: Per-kind keys

    /// Ключ персональной настройки звука для вида уведомления.
    static func storageKey(for kind: NotificationKind) -> String {
        switch kind {
        case .arrivalLead: return "notif.sound.arrival"
        case .departureLead: return "notif.sound.departure"
        case .delayChanged: return "notif.sound.delay"
        case .tripStarted: return "notif.sound.start"
        case .tripFinished: return "notif.sound.finish"
        case .stationReminder: return "notif.sound.reminder"
        }
    }

    /// Звук на чистой установке: прибытие/отправление/напоминание — свои
    /// файлы, остальные виды — системный звук.
    static func defaultOptionID(for kind: NotificationKind) -> String {
        switch kind {
        case .arrivalLead: return train.id
        case .departureLead: return departure.id
        case .stationReminder: return reminder.id
        case .delayChanged, .tripStarted, .tripFinished: return system.id
        }
    }

    /// Текущий выбор пользователя; неизвестное значение — вид-дефолт.
    static func optionID(for kind: NotificationKind) -> String {
        let stored = UserDefaults.standard.string(forKey: storageKey(for: kind))
        if let stored, option(id: stored) != nil {
            return stored
        }
        return defaultOptionID(for: kind)
    }

    static func setOptionID(_ id: String, for kind: NotificationKind) {
        UserDefaults.standard.set(id, forKey: storageKey(for: kind))
    }

    // MARK: Sound

    /// `nil` — тишина, `.default` — системный звук.
    static func sound(for optionID: String) -> UNNotificationSound? {
        let option = option(id: optionID) ?? system
        switch option.source {
        case .bundled(let name):
            // Файла нет (старая сборка без генератора) — лучше системный звук.
            guard bundleURL(for: name) != nil else { return .default }
            return UNNotificationSound(named: UNNotificationSoundName(name))
        case .system:
            return .default
        case .silent:
            return nil
        }
    }

    /// URL WAV-файла из бандла для превью.
    static func previewURL(for option: SoundOption) -> URL? {
        guard let fileName = option.fileName else { return nil }
        return bundleURL(for: fileName)
    }

    private static func bundleURL(for fileName: String) -> URL? {
        let base = (fileName as NSString).deletingPathExtension
        let ext = (fileName as NSString).pathExtension
        return Bundle.main.url(forResource: base, withExtension: ext.isEmpty ? "wav" : ext)
    }
}
