import Foundation

// MARK: - Sections

/// Разделы чек-листа проводника: приёмка, работа в пути, сдача.
public enum CheckSection: String, Codable, CaseIterable, Sendable {
    case acceptance
    case onRoute
    case handover

    /// Русское название раздела.
    public var title: String {
        switch self {
        case .acceptance: return "Приёмка"
        case .onRoute: return "В пути"
        case .handover: return "Сдача"
        }
    }
}

// MARK: - Items

/// Тип значения пункта чек-листа.
public enum CheckItemKind: String, Codable, Sendable {
    case toggle
    case number
    case text
    case choice
}

/// Один пункт чек-листа. `id` — стабильный slug, не меняется между версиями.
public struct CheckItem: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let section: CheckSection
    public let title: String
    public let kind: CheckItemKind
    /// Единица измерения: «шт.», «компл.», «°C», «В».
    public let unit: String?
    /// Короткая заметка о норме.
    public let hint: String?
    public let isRequired: Bool
    /// Варианты для `.choice`.
    public let choices: [String]
    /// Минимум для числовых пунктов, где норма — нижняя граница
    /// («≥2 огнетушителя»). `nil` — норма не задана, любое конечное число годится.
    public let minimum: Double?

    public init(
        id: String,
        section: CheckSection,
        title: String,
        kind: CheckItemKind,
        unit: String? = nil,
        hint: String? = nil,
        isRequired: Bool = false,
        choices: [String] = [],
        minimum: Double? = nil
    ) {
        self.id = id
        self.section = section
        self.title = title
        self.kind = kind
        self.unit = unit
        self.hint = hint
        self.isRequired = isRequired
        self.choices = choices
        self.minimum = minimum
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case section
        case title
        case kind
        case unit
        case hint
        case isRequired
        case choices
        case minimum
    }

    // `minimum` читаем через `decodeIfPresent`: старые сохранённые шаблоны
    // без этого поля остаются валидными (норма не задана).
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        section = try container.decode(CheckSection.self, forKey: .section)
        title = try container.decode(String.self, forKey: .title)
        kind = try container.decode(CheckItemKind.self, forKey: .kind)
        unit = try container.decodeIfPresent(String.self, forKey: .unit)
        hint = try container.decodeIfPresent(String.self, forKey: .hint)
        isRequired = try container.decodeIfPresent(Bool.self, forKey: .isRequired) ?? false
        choices = try container.decodeIfPresent([String].self, forKey: .choices) ?? []
        minimum = try container.decodeIfPresent(Double.self, forKey: .minimum)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(section, forKey: .section)
        try container.encode(title, forKey: .title)
        try container.encode(kind, forKey: .kind)
        try container.encodeIfPresent(unit, forKey: .unit)
        try container.encodeIfPresent(hint, forKey: .hint)
        try container.encode(isRequired, forKey: .isRequired)
        try container.encode(choices, forKey: .choices)
        try container.encodeIfPresent(minimum, forKey: .minimum)
    }
}

// MARK: - Values

/// Значение пункта чек-листа.
public enum CheckValue: Codable, Hashable, Sendable {
    case flag(Bool)
    case number(Double)
    case text(String)
    case choice(String)
}

// MARK: - Entry

/// Заполненные значения чек-листа за поездку.
public struct CheckEntry: Codable, Hashable, Sendable {
    /// id пункта → значение.
    public var values: [String: CheckValue]
    /// id пункта → заметка.
    public var notes: [String: String]
    public var updatedAt: Date

    public init(
        values: [String: CheckValue] = [:],
        notes: [String: String] = [:],
        updatedAt: Date
    ) {
        self.values = values
        self.notes = notes
        self.updatedAt = updatedAt
    }
}

// MARK: - Template

/// Стандартный чек-лист проводника.
public enum ChecklistTemplate {

    public static let items: [CheckItem] = acceptance + onRoute + handover

    // MARK: Приёмка

    private static let acceptance: [CheckItem] = [
        CheckItem(
            id: "acceptance.documents",
            section: .acceptance,
            title: "Удостоверение и медкнижка",
            kind: .toggle,
            isRequired: true
        ),
        CheckItem(
            id: "acceptance.routeSheet",
            section: .acceptance,
            title: "Маршрутный лист ФТУ-33",
            kind: .text,
            hint: "№ маршрутного листа",
            isRequired: true
        ),
        CheckItem(
            id: "acceptance.vu8",
            section: .acceptance,
            title: "Журнал ВУ-8 прошнурован и с печатью",
            kind: .toggle,
            isRequired: true
        ),
        CheckItem(
            id: "acceptance.stopValveSeals",
            section: .acceptance,
            title: "Пломбы на стоп-кранах",
            kind: .number,
            unit: "шт.",
            isRequired: true,
            minimum: 1
        ),
        CheckItem(
            id: "acceptance.emergencySeals",
            section: .acceptance,
            title: "Пломбы на аварийных выходах",
            kind: .number,
            unit: "шт.",
            isRequired: true,
            minimum: 1
        ),
        CheckItem(
            id: "acceptance.extinguishers",
            section: .acceptance,
            title: "Огнетушители с пломбами и сроком",
            kind: .number,
            unit: "шт.",
            hint: "ОУ-5/ОП-5, ≥2 на вагон",
            isRequired: true,
            minimum: 2
        ),
        CheckItem(
            id: "acceptance.firstAid",
            section: .acceptance,
            title: "Аптечка и самоспасатель",
            kind: .toggle,
            isRequired: true
        ),
        CheckItem(
            id: "acceptance.bedding",
            section: .acceptance,
            title: "Комплекты белья",
            kind: .number,
            unit: "компл.",
            hint: "1 на спальное место + резерв",
            isRequired: true,
            minimum: 1
        ),
        CheckItem(
            id: "acceptance.pillowsBlankets",
            section: .acceptance,
            title: "Подушки, одеяла, матрацы",
            kind: .number,
            unit: "шт.",
            hint: "2/1/1 на место",
            minimum: 1
        ),
        CheckItem(
            id: "acceptance.dishes",
            section: .acceptance,
            title: "Посуда и приборы",
            kind: .number,
            unit: "компл.",
            minimum: 1
        ),
        CheckItem(
            id: "acceptance.cleaningGear",
            section: .acceptance,
            title: "Уборочный инвентарь",
            kind: .toggle
        ),
        CheckItem(
            id: "acceptance.panelVoltage",
            section: .acceptance,
            title: "Электрощит: напряжение",
            kind: .number,
            unit: "В"
        ),
        CheckItem(
            id: "acceptance.panelCurrent",
            section: .acceptance,
            title: "Электрощит: ток заряда",
            kind: .number,
            unit: "А"
        ),
        CheckItem(
            id: "acceptance.fuel",
            section: .acceptance,
            title: "Отопление и топливо",
            kind: .number,
            unit: "кг/л"
        ),
        CheckItem(
            id: "acceptance.water",
            section: .acceptance,
            title: "Вода и кипятильник",
            kind: .toggle
        ),
        CheckItem(
            id: "acceptance.toilets",
            section: .acceptance,
            title: "Туалеты и противозасорные вставки",
            kind: .number,
            unit: "шт.",
            minimum: 1
        ),
        CheckItem(
            id: "acceptance.cabinTemperature",
            section: .acceptance,
            title: "Температура в салоне",
            kind: .number,
            unit: "°C",
            hint: "22±2 зимой / 24±2 летом"
        ),
        CheckItem(
            id: "acceptance.cabinCleanliness",
            section: .acceptance,
            title: "Чистота салона",
            kind: .toggle
        ),
        CheckItem(
            id: "acceptance.shortage",
            section: .acceptance,
            title: "Недостача или порча",
            kind: .text,
            hint: "акт + доклад ЛНП"
        ),
    ]

    // MARK: В пути

    private static let onRoute: [CheckItem] = [
        CheckItem(
            id: "onRoute.boarding",
            section: .onRoute,
            title: "Посадка и высадка по станциям",
            kind: .text
        ),
        CheckItem(
            id: "onRoute.cabinCleaning",
            section: .onRoute,
            title: "Уборка салона",
            kind: .number,
            unit: "раз/сутки",
            hint: "≥2",
            minimum: 2
        ),
        CheckItem(
            id: "onRoute.toiletCleaning",
            section: .onRoute,
            title: "Уборка туалетов",
            kind: .number,
            unit: "раз/сутки",
            hint: "≥4",
            minimum: 4
        ),
        CheckItem(
            id: "onRoute.bedding",
            section: .onRoute,
            title: "Бельё выдано и остаток",
            kind: .number,
            unit: "компл."
        ),
        CheckItem(
            id: "onRoute.sales",
            section: .onRoute,
            title: "Продажа чая и товаров",
            kind: .number,
            unit: "₽"
        ),
        CheckItem(
            id: "onRoute.temperature",
            section: .onRoute,
            title: "Температура",
            kind: .number,
            unit: "°C"
        ),
        CheckItem(
            id: "onRoute.voltage",
            section: .onRoute,
            title: "Электрика: напряжение",
            kind: .number,
            unit: "В"
        ),
        CheckItem(
            id: "onRoute.longStop",
            section: .onRoute,
            title: "Стоянка >15 мин — осмотр ходовых частей",
            kind: .toggle
        ),
        CheckItem(
            id: "onRoute.incidents",
            section: .onRoute,
            title: "ЧП и опоздания",
            kind: .text
        ),
        CheckItem(
            id: "onRoute.shiftChange",
            section: .onRoute,
            title: "Приём-сдача смены",
            kind: .text
        ),
    ]

    // MARK: Сдача

    private static let handover: [CheckItem] = [
        CheckItem(
            id: "handover.inventory",
            section: .handover,
            title: "Инвентаризация по ФИУ-11",
            kind: .toggle,
            isRequired: true
        ),
        CheckItem(
            id: "handover.bedding",
            section: .handover,
            title: "Бельё сдано",
            kind: .number,
            unit: "компл.",
            isRequired: true
        ),
        CheckItem(
            id: "handover.shortage",
            section: .handover,
            title: "Недостача — акт и расценка",
            kind: .text
        ),
        CheckItem(
            id: "handover.dishes",
            section: .handover,
            title: "Посуда",
            kind: .number,
            unit: "компл."
        ),
        CheckItem(
            id: "handover.goods",
            section: .handover,
            title: "Нереализованные товары и выручка",
            kind: .number,
            unit: "₽"
        ),
        CheckItem(
            id: "handover.keys",
            section: .handover,
            title: "Ключи",
            kind: .toggle,
            isRequired: true
        ),
        CheckItem(
            id: "handover.transfer",
            section: .handover,
            title: "Вагон передан",
            kind: .choice,
            choices: ["сменной бригаде", "дежурному парка"]
        ),
        CheckItem(
            id: "handover.remarks",
            section: .handover,
            title: "Замечания и заявка на ремонт",
            kind: .text,
            isRequired: true
        ),
        CheckItem(
            id: "handover.routeSheet",
            section: .handover,
            title: "Маршрутный лист сдан",
            kind: .toggle,
            isRequired: true
        ),
    ]
}

// MARK: - Checked wagon

/// Чек-лист конкретной поездки.
public struct CheckedWagon: Codable, Hashable, Sendable {
    public var tripID: UUID
    public var trainNumber: String
    public var entries: CheckEntry
    public var openSections: Set<CheckSection>
    public var completedAt: Date?

    public init(
        tripID: UUID,
        trainNumber: String,
        entries: CheckEntry,
        openSections: Set<CheckSection> = [],
        completedAt: Date? = nil
    ) {
        self.tripID = tripID
        self.trainNumber = trainNumber
        self.entries = entries
        self.openSections = openSections
        self.completedAt = completedAt
    }

    private enum CodingKeys: String, CodingKey {
        case tripID
        case trainNumber
        case entries
        case openSections
        case completedAt
    }

    // Ручная реализация: `Set` кодируется отсортированным массивом,
    // чтобы JSON был детерминированным.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(tripID, forKey: .tripID)
        try container.encode(trainNumber, forKey: .trainNumber)
        try container.encode(entries, forKey: .entries)
        try container.encode(openSections.map(\.rawValue).sorted(), forKey: .openSections)
        try container.encodeIfPresent(completedAt, forKey: .completedAt)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        tripID = try container.decode(UUID.self, forKey: .tripID)
        trainNumber = try container.decode(String.self, forKey: .trainNumber)
        entries = try container.decode(CheckEntry.self, forKey: .entries)
        let rawSections = try container.decode([String].self, forKey: .openSections)
        openSections = Set(rawSections.compactMap(CheckSection.init(rawValue:)))
        completedAt = try container.decodeIfPresent(Date.self, forKey: .completedAt)
    }
}

// MARK: - Codec

/// JSON-представление чек-листа (отсортированные ключи, ISO-8601 даты)
/// в общем конверте версий (`{"schemaVersion":1,"payload":{…}}`).
public enum ChecklistCodec {

    public static func encodeVersioned(_ wagon: CheckedWagon) throws -> Data {
        try SchemaEnvelope.encode(wagon, with: encoder())
    }

    /// Читает конверт и старый «голый» чек-лист.
    public static func decodeVersioned(_ data: Data) throws -> CheckedWagon {
        try SchemaEnvelope.decode(CheckedWagon.self, from: data, with: decoder())
    }

    /// Прежние имена: пишут конверт, читают оба формата.
    public static func encode(_ wagon: CheckedWagon) throws -> Data {
        try encodeVersioned(wagon)
    }

    public static func decode(_ data: Data) throws -> CheckedWagon {
        try decodeVersioned(data)
    }

    static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

// MARK: - Progress

/// Прогресс заполнения чек-листа. В процент выполнения идут только
/// обязательные пункты; необязательные считаются в `done`, но не в норме.
public struct ChecklistProgress: Hashable, Sendable {

    public struct SectionProgress: Hashable, Sendable {
        public let section: CheckSection
        /// Заполнено любых пунктов раздела.
        public let done: Int
        /// Заполнено обязательных пунктов.
        public let requiredDone: Int
        /// Всего обязательных пунктов.
        public let required: Int

        public var percentage: Double {
            guard required > 0 else { return 100 }
            return Double(requiredDone) / Double(required) * 100
        }

        public var isComplete: Bool { requiredDone >= required }
    }

    public let sections: [CheckSection: SectionProgress]
    public let done: Int
    public let requiredDone: Int
    public let required: Int

    public var percentage: Double {
        guard required > 0 else { return 100 }
        return Double(requiredDone) / Double(required) * 100
    }

    public var isComplete: Bool { requiredDone >= required }

    public init(entries: CheckEntry, items: [CheckItem] = ChecklistTemplate.items) {
        var sections: [CheckSection: SectionProgress] = [:]
        var totalDone = 0
        var totalRequiredDone = 0
        var totalRequired = 0

        for section in CheckSection.allCases {
            let sectionItems = items.filter { $0.section == section }
            let done = sectionItems.filter {
                Self.isComplete(entries.values[$0.id], minimum: $0.minimum)
            }.count
            let requiredItems = sectionItems.filter(\.isRequired)
            let requiredDone = requiredItems.filter {
                Self.isComplete(entries.values[$0.id], minimum: $0.minimum)
            }.count

            sections[section] = SectionProgress(
                section: section,
                done: done,
                requiredDone: requiredDone,
                required: requiredItems.count
            )
            totalDone += done
            totalRequiredDone += requiredDone
            totalRequired += requiredItems.count
        }

        self.sections = sections
        self.done = totalDone
        self.requiredDone = totalRequiredDone
        self.required = totalRequired
    }

    /// Пункт заполнен: переключатель включён, число конечно и не ниже
    /// минимума нормы (если норма задана), текст/выбор непустые.
    public static func isComplete(_ value: CheckValue?) -> Bool {
        isComplete(value, minimum: nil)
    }

    /// То же с учётом минимума пункта: `number >= (minimum ?? 0)`.
    /// Без нормы любое конечное значение (в том числе 0) считается заполненным.
    public static func isComplete(_ value: CheckValue?, minimum: Double?) -> Bool {
        guard let value else { return false }
        switch value {
        case .flag(let on):
            return on
        case .number(let number):
            guard number.isFinite else { return false }
            return number >= (minimum ?? 0)
        case .text(let text):
            return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .choice(let choice):
            return !choice.isEmpty
        }
    }

    /// Пункт заполнен с учётом его собственной нормы — удобно вызывать из UI.
    public static func isComplete(_ value: CheckValue?, item: CheckItem) -> Bool {
        isComplete(value, minimum: item.minimum)
    }
}
