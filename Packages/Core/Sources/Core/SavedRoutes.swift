import Foundation

// MARK: - Route

/// A station pair the conductor uses often, optionally tied to one train.
///
/// `trainNumber == nil` means "any train serving these stations". The struct is
/// stored as-is (``SavedRoutesCodec``) so the list survives app restarts.
public struct SavedRoute: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    /// Train number, or `nil` for any train on the route.
    public var trainNumber: String?
    public var from: String
    public var to: String
    public var createdAt: Date
    public var lastUsedAt: Date

    public init(
        id: UUID = UUID(),
        trainNumber: String? = nil,
        from: String,
        to: String,
        createdAt: Date,
        lastUsedAt: Date
    ) {
        self.id = id
        self.trainNumber = trainNumber
        self.from = from
        self.to = to
        self.createdAt = createdAt
        self.lastUsedAt = lastUsedAt
    }

    /// "Саратов-1 → Балаково", or "016А · Саратов-1 → Балаково" with a train.
    public var title: String {
        let number = trainNumber?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        let route: String
        if from.isEmpty {
            route = to
        } else if to.isEmpty {
            route = from
        } else {
            route = "\(from) → \(to)"
        }

        return number.isEmpty ? route : "\(number) · \(route)"
    }
}

// MARK: - Codec

/// JSON persistence for the saved routes list, wrapped in the shared
/// versioned envelope (`{"schemaVersion":1,"payload":[…]}`).
public enum SavedRoutesCodec {

    public static func encodeVersioned(_ routes: [SavedRoute]) throws -> Data {
        try SchemaEnvelope.encode(routes, with: encoder())
    }

    /// Читает конверт и старый «голый» массив маршрутов.
    public static func decodeVersioned(_ data: Data) throws -> [SavedRoute] {
        try SchemaEnvelope.decode([SavedRoute].self, from: data, with: decoder())
    }

    /// Прежние имена: пишут конверт, читают оба формата.
    public static func encode(_ routes: [SavedRoute]) throws -> Data {
        try encodeVersioned(routes)
    }

    public static func decode(_ data: Data) throws -> [SavedRoute] {
        try decodeVersioned(data)
    }

    static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        // Seconds keep sub-second precision, so a decode/encode cycle returns
        // the same dates.
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return decoder
    }
}

// MARK: - Matcher

/// Matching saved routes against the offline timetable.
public enum SavedRoutesMatcher {

    /// `true` when the template calls at `route.from` before `route.to` and
    /// serves the requested train.
    ///
    /// Station names compare folded (case and diacritics ignored), and a saved
    /// station name may be a part of the template stop, so «Саратов» matches
    /// «Саратов-1». A `nil` train number matches any train; a set one compares
    /// normalised, so «16а» matches «016А».
    public static func matches(_ template: ScheduleTemplate, route: SavedRoute) -> Bool {
        let fromKey = folded(route.from)
        let toKey = folded(route.to)
        guard !fromKey.isEmpty, !toKey.isEmpty else { return false }

        if let number = route.trainNumber?.trimmingCharacters(in: .whitespacesAndNewlines),
           !number.isEmpty,
           !sameTrainNumber(number, template.trainNumber) {
            return false
        }

        let names = template.stops.map { folded($0.name) }
        guard
            let fromIndex = names.firstIndex(where: { $0.contains(fromKey) }),
            let toIndex = names.firstIndex(where: { $0.contains(toKey) })
        else { return false }
        return fromIndex < toIndex
    }

    /// Pinned templates first, most recently used first, then the rest in the
    /// order they were given.
    ///
    /// A pinned route contributes the first template it matches; a template
    /// appears at most once, and pins that match nothing are ignored.
    public static func order(
        _ templates: [ScheduleTemplate],
        pinned: [SavedRoute]
    ) -> [ScheduleTemplate] {
        guard !templates.isEmpty else { return [] }

        var seen = Set<ScheduleTemplate>()
        var result: [ScheduleTemplate] = []
        result.reserveCapacity(templates.count)

        let recentFirst = pinned.sorted { lhs, rhs in
            if lhs.lastUsedAt != rhs.lastUsedAt { return lhs.lastUsedAt > rhs.lastUsedAt }
            return lhs.id.uuidString < rhs.id.uuidString
        }

        for route in recentFirst {
            guard let template = templates.first(where: { matches($0, route: route) }) else { continue }
            if seen.insert(template).inserted {
                result.append(template)
            }
        }

        for template in templates where seen.insert(template).inserted {
            result.append(template)
        }

        return result
    }

    /// A route pinning the template's endpoints and train.
    public static func pin(from template: ScheduleTemplate, at date: Date) -> SavedRoute {
        var from = (template.stops.first?.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var to = (template.stops.last?.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let fallback = template.routeName.trimmingCharacters(in: .whitespacesAndNewlines)
        if from.isEmpty { from = fallback }
        if to.isEmpty { to = fallback }

        return SavedRoute(
            trainNumber: template.trainNumber,
            from: from,
            to: to,
            createdAt: date,
            lastUsedAt: date
        )
    }

    // MARK: - Helpers

    /// Case- and diacritic-insensitive (so «ё» folds to «е») trimmed text.
    private static func folded(_ text: String) -> String {
        text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    private static func sameTrainNumber(_ lhs: String, _ rhs: String) -> Bool {
        if folded(lhs) == folded(rhs) { return true }
        let left = ScheduleCatalog.normalizeTrainNumber(lhs)
        let right = ScheduleCatalog.normalizeTrainNumber(rhs)
        return !left.isEmpty && left == right
    }
}
