import Combine
import Core
import Foundation

// MARK: - ChecklistStore

/// Учёт вагона по активному рейсу: значения отметок, заметки и открытые
/// разделы формы. Запись одна — текущего рейса — и лежит в Application Support
/// (`checklists.json`) через `ChecklistCodec`; сеть не участвует.
///
/// Сданный вагон остаётся на диске (`completedAt`), но история проверок
/// не ведётся: следующий рейс начинает форму заново.
@MainActor
final class ChecklistStore: ObservableObject {

    // MARK: State

    /// Запись активного рейса; `nil` — рейса нет, экран показывает пустое состояние.
    @Published private(set) var current: CheckedWagon?

    // MARK: Dependencies

    private let trips: TripStore
    private let fileURL: URL?
    /// Запись с диска: нужна, чтобы вернуть рейс после перезапуска.
    private var stored: CheckedWagon?
    private var tripCancellable: AnyCancellable?

    // MARK: Init

    /// - Parameters:
    ///   - trips: источник активного рейса и текущего времени (`trips.now`).
    ///   - persistence: `false` для превью и демо-режима — файл не читается и не пишется.
    init(trips: TripStore, persistence: Bool = true) {
        self.trips = trips
        self.fileURL = persistence ? Self.makeFileURL() : nil
        self.stored = Self.readWagon(from: self.fileURL)

        load(trip: trips.trip)

        // Рейс стартует/завершается в TripStore — подхватываем без опроса.
        tripCancellable = trips.$trip
            .sink { [weak self] trip in
                Task { @MainActor in
                    self?.load(trip: trip)
                }
            }
    }

    /// Текущее время из `TripStore`: новых `Date()` в учёте нет.
    var now: Date { trips.now }

    // MARK: Trip binding

    /// Привязка к рейсу: сохранённая запись того же рейса или пустая форма.
    /// `nil` — активного рейса нет; запись остаётся в файле.
    func load(trip: Trip?) {
        guard let trip else {
            current = nil
            return
        }

        // Тот же рейс — только освежаем номер поезда, не сбрасывая раскрытия.
        if var wagon = current, wagon.tripID == trip.id {
            if wagon.trainNumber != trip.trainNumber {
                wagon.trainNumber = trip.trainNumber
                current = wagon
            }
            return
        }

        if var wagon = stored, wagon.tripID == trip.id {
            wagon.trainNumber = trip.trainNumber
            current = wagon
            return
        }

        current = CheckedWagon(
            tripID: trip.id,
            trainNumber: trip.trainNumber,
            entries: CheckEntry(values: [:], notes: [:], updatedAt: now),
            openSections: Set(CheckSection.allCases),
            completedAt: nil
        )
        // Пустую форму на диск не пишем: файл появляется с первой отметкой.
    }

    // MARK: Progress

    /// Прогресс считает модель: в процент идут только обязательные пункты.
    private var progressModel: ChecklistProgress {
        ChecklistProgress(
            entries: current?.entries
                ?? CheckEntry(values: [:], notes: [:], updatedAt: now)
        )
    }

    /// Общая готовность 0…1 по обязательным отметкам.
    var progress: Double {
        progressModel.percentage / 100
    }

    /// Готовность по разделам, 0…1.
    var sectionProgress: [CheckSection: Double] {
        var result: [CheckSection: Double] = [:]
        for (section, model) in progressModel.sections {
            result[section] = model.percentage / 100
        }
        return result
    }

    /// Числитель подписи «12 из 18 обязательных».
    var completedRequiredCount: Int { progressModel.requiredDone }

    /// Знаменатель подписи «12 из 18 обязательных».
    var requiredCount: Int { progressModel.required }

    var isClosed: Bool { current?.completedAt != nil }

    // MARK: Values

    /// Отметка заполнена: включённый тумблер, введённое число, непустой текст
    /// или выбранный вариант — правила те же, что у модели.
    func isComplete(_ item: CheckItem) -> Bool {
        ChecklistProgress.isComplete(value(for: item.id))
    }

    func value(for itemID: String) -> CheckValue? {
        current?.entries.values[itemID]
    }

    func flag(for itemID: String) -> Bool {
        if case let .flag(isOn)? = value(for: itemID) { return isOn }
        return false
    }

    func number(for itemID: String) -> Double {
        if case let .number(number)? = value(for: itemID) { return number }
        return 0
    }

    func text(for itemID: String) -> String {
        if case let .text(text)? = value(for: itemID) { return text }
        return ""
    }

    func choice(for itemID: String) -> String? {
        if case let .choice(choice)? = value(for: itemID) { return choice }
        return nil
    }

    /// Заметка к отметке; в строках экрана пока нет поля, API держим для модели.
    func note(for itemID: String) -> String {
        current?.entries.notes[itemID] ?? ""
    }

    // MARK: Mutations

    func set(_ value: CheckValue, itemID: String) {
        mutateCurrent { wagon in
            wagon.entries.values[itemID] = value
        }
    }

    func setNote(_ text: String, itemID: String) {
        mutateCurrent { wagon in
            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                wagon.entries.notes[itemID] = nil
            } else {
                wagon.entries.notes[itemID] = text
            }
        }
    }

    /// Шаг компактного счётчика: число, не меньше нуля.
    func step(_ delta: Double, itemID: String) {
        set(.number(max(0, number(for: itemID) + delta)), itemID: itemID)
    }

    /// «Завершить приёмку»: раздел складывается, отметки остаются.
    func finishAcceptance() {
        mutateCurrent { wagon in
            wagon.openSections.remove(.acceptance)
        }
    }

    /// «Сдать вагон»: ставит `completedAt` и сворачивает разделы.
    /// Запись остаётся и в памяти, и в файле.
    func finishHandover() {
        mutateCurrent { wagon in
            wagon.completedAt = now
            wagon.openSections.removeAll()
        }
    }

    /// Начать учёт заново: чистая форма того же рейса.
    func reset() {
        let timestamp = now
        mutateCurrent { wagon in
            wagon.entries = CheckEntry(values: [:], notes: [:], updatedAt: timestamp)
            wagon.openSections = Set(CheckSection.allCases)
            wagon.completedAt = nil
        }
    }

    // MARK: Sections

    func items(in section: CheckSection) -> [CheckItem] {
        ChecklistTemplate.items.filter { $0.section == section }
    }

    func isOpen(_ section: CheckSection) -> Bool {
        current?.openSections.contains(section) ?? true
    }

    func toggle(_ section: CheckSection) {
        mutateCurrent { wagon in
            if wagon.openSections.contains(section) {
                wagon.openSections.remove(section)
            } else {
                wagon.openSections.insert(section)
            }
        }
    }

    /// Готово/всего по разделу — для подписи «Готово 5 из 7».
    /// Считаем обязательные пункты; если их в разделе нет — все.
    func sectionCounts(_ section: CheckSection) -> (done: Int, total: Int) {
        guard let model = progressModel.sections[section] else { return (0, 0) }
        if model.required > 0 {
            return (model.requiredDone, model.required)
        }
        return (model.done, items(in: section).count)
    }

    /// Раздел готов, когда выполнены все его обязательные отметки.
    func isSectionComplete(_ section: CheckSection) -> Bool {
        progressModel.sections[section]?.isComplete ?? false
    }

    // MARK: Storage

    private func mutateCurrent(_ body: (inout CheckedWagon) -> Void) {
        guard var wagon = current else { return }

        body(&wagon)
        wagon.entries.updatedAt = now
        current = wagon
        persist(wagon)
    }

    private func persist(_ wagon: CheckedWagon) {
        stored = wagon
        guard let fileURL, let data = try? ChecklistCodec.encodeVersioned(wagon) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    private static func makeFileURL() -> URL? {
        let manager = FileManager.default
        guard let base = manager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        if !manager.fileExists(atPath: base.path) {
            try? manager.createDirectory(at: base, withIntermediateDirectories: true)
        }
        return base.appendingPathComponent("checklists.json")
    }

    private static func readWagon(from url: URL?) -> CheckedWagon? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        do {
            return try ChecklistCodec.decodeVersioned(data)
        } catch {
            quarantine(url)
            return nil
        }
    }

    /// Уводит нечитаемый файл в `checklists.json.bak`: байты остаются на диске,
    /// форма текущего рейса начинается пустой.
    private static func quarantine(_ url: URL) {
        let manager = FileManager.default
        let backup = url.appendingPathExtension("bak")
        try? manager.removeItem(at: backup)
        try? manager.moveItem(at: url, to: backup)
    }
}
