import Foundation

/// Real railway geometry for a run of consecutive stations.
///
/// The bundled `rail_legs.json` (built by `Tools/fetch_rail_geometry.py`) holds
/// one encoded polyline per **station pair**, not per train, so the same track
/// is not shipped twice:
///
/// ```json
/// {"v":1,"precision":5,"legs":{"Балаково|Вольск-2":"_p~iF…"}}
/// ```
///
/// A key is the two station names joined by `|`; the generator stores each pair
/// once, so a leg may be looked up in either direction and is reversed when the
/// train runs it backwards. Legs are decoded on demand and kept in a dictionary
/// behind a lock, because a map render asks for the same handful of legs over
/// and over.
///
/// ``path(for:)`` is all-or-nothing: if any hop of the run is missing (station
/// outside the cached OSM extract, no rail node near it, no path in the graph)
/// it returns `nil` and the caller keeps the schematic straight line — a half
/// real, half straight line would zigzag.
public enum RailLegStore {

    /// Decoded real-railway path through `stations`, or `nil` when any hop of
    /// the run has no stored leg.
    ///
    /// Consecutive legs are concatenated and their shared station vertex is
    /// emitted once. Fewer than two stations have no path at all.
    public static func path(for stations: [Station]) -> [Coordinate]? {
        guard let table = payload else { return nil }
        return path(for: stations, table: table)
    }

    /// Testable core: same contract as ``path(for:)`` against an explicit table.
    static func path(for stations: [Station], table: Payload) -> [Coordinate]? {
        guard stations.count >= 2, (table.v ?? 1) == 1 else { return nil }

        var result: [Coordinate] = []
        for index in 1..<stations.count {
            let from = stations[index - 1].name
            let to = stations[index].name
            // A technical stop that repeats the previous name is a zero-length
            // hop: no leg is stored for it.
            if from == to { continue }
            guard let rawLeg = leg(from: from, to: to, table: table) else {
                return nil
            }
            // Перегон, который в графе уехал крюком (перепутанный узел,
            // объезд через соседний регион), рисуется прямой: лучше честная
            // прямая между станциями, чем линия в сторону на сотню км.
            let leg = plausible(rawLeg)
            guard leg.count >= 2 else { return nil }
            if let last = result.last, last == leg.first {
                result.append(contentsOf: leg.dropFirst())
            } else {
                result.append(contentsOf: leg)
            }
        }
        // Петли не режем: на реальных путях «возврат к прежней точке» — это
        // двухпутка или обходной путь, а не ошибка. Склеиваем только
        // практически совпадающие точки.
        var cleaned = RouteGeometry.removeLoops(result, toleranceMeters: 0.5)
        // Станция на карте ставится по своей координате, а путь — по рельсам.
        // Если конец пути уехал от станции (снап на обходную линию), линия
        // выглядит так, будто поезд в город не заезжает: подклеиваем саму
        // станцию к концам пути.
        if let first = stations.first?.coordinate,
           let head = cleaned.first,
           RouteGeometry.distanceMetres(head, first) > 60 {
            cleaned.insert(first, at: 0)
        }
        if let last = stations.last?.coordinate,
           let tail = cleaned.last,
           RouteGeometry.distanceMetres(tail, last) > 60 {
            cleaned.append(last)
        }
        return cleaned.count >= 2 ? cleaned : nil
    }

    /// Отбраковка «крюков»: путь не должен быть длиннее прямого расстояния
    /// между концами больше чем в `maxDetourRatio` раз. Такой перегон в графе
    /// склеен не туда, и на карте он уводит линию в чужую сторону.
    static func plausible(_ leg: [Coordinate]) -> [Coordinate] {
        guard leg.count >= 2, let head = leg.first, let tail = leg.last else { return leg }
        let direct = RouteGeometry.distanceKilometres(head, tail)
        guard direct > 0.5 else { return leg }
        let length = RouteGeometry.totalKilometres(leg)
        guard length / direct > maxDetourRatio else { return leg }
        return [head, tail]
    }

    /// Порог крюка: реальные объезды (обход узла, петля реки, кольцо вокруг
    /// города вроде Саратов-1 → Саратов-2) укладываются в 2,6; всё, что
    /// длиннее, — ошибка склейки графа.
    static let maxDetourRatio: Double = 2.6

    // MARK: Leg lookup

    private static func leg(from: String, to: String, table: Payload) -> [Coordinate]? {
        let precision = table.precision ?? 5
        if let encoded = table.legs["\(from)|\(to)"] {
            return decoded(encoded, precision: precision)
        }
        if let encoded = table.legs["\(to)|\(from)"] {
            return Array(decoded(encoded, precision: precision).reversed())
        }
        return nil
    }

    // MARK: Decoding cache

    private static let lock = NSLock()
    /// Encoded polyline → decoded path. Keyed by the payload string itself, so
    /// a leg shared by two directions is decoded once.
    private static var cache: [String: [Coordinate]] = [:]

    private static func decoded(_ encoded: String, precision: Int) -> [Coordinate] {
        lock.lock()
        if let hit = cache[encoded] {
            lock.unlock()
            return hit
        }
        lock.unlock()

        let points = PolylineCodec.decode(encoded, precision: precision)

        lock.lock()
        cache[encoded] = points
        lock.unlock()
        return points
    }

    // MARK: Bundle

    /// Decoded `rail_legs.json`, or `nil` when the resource is absent.
    struct Payload: Decodable {
        let v: Int?
        let precision: Int?
        let legs: [String: String]
    }

    private static let payload: Payload? = load()

    private static func load() -> Payload? {
        guard
            let url = Bundle.module.url(forResource: "rail_legs", withExtension: "json"),
            let data = try? Data(contentsOf: url)
        else {
            return nil
        }
        return try? JSONDecoder().decode(Payload.self, from: data)
    }
}
