import Combine
import Core
import Foundation

// MARK: - Pinned routes

/// Закреплённые расписания (шаблоны из каталога), которые пользователь
/// держит под рукой в списке новых рейсов.
///
/// Порядок массива — это порядок «сверху вниз»: самый свежий закреплённый
/// шаблон первый, `touch` поднимает его наверх. Хранится не больше 20 штук,
/// при переполнении выпадает последний (наименее свежий).
@MainActor
final class PinnedRoutesStore: ObservableObject {

    static let shared = PinnedRoutesStore()

    /// Предел списка: дальше вытесняется наименее недавно использованный.
    static let capacity = 20

    @Published private(set) var routes: [SavedRoute] = []

    private let defaults: UserDefaults

    // MARK: Init

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.routes = Self.load(from: defaults)
    }

    // MARK: Mutations

    /// Закрепляет шаблон; уже закреплённый просто поднимается наверх.
    func pin(template: ScheduleTemplate, now: Date) {
        if let existing = routes.first(where: { matches($0, template) }) {
            touch(existing, now: now)
            return
        }

        let route = SavedRoutesMatcher.pin(from: template, at: now)
        routes.insert(route, at: 0)

        if routes.count > Self.capacity {
            routes.removeLast(routes.count - Self.capacity)
        }

        persist()
    }

    func unpin(_ route: SavedRoute) {
        guard let index = routes.firstIndex(where: { $0.id == route.id }) else { return }
        routes.remove(at: index)
        persist()
    }

    /// Отмечает использование: маршрут переезжает в начало списка.
    func touch(_ route: SavedRoute, now: Date) {
        guard let index = routes.firstIndex(where: { $0.id == route.id }) else { return }
        guard index != 0 else { return }

        let moved = routes.remove(at: index)
        routes.insert(moved, at: 0)
        persist()
    }

    // MARK: Queries

    func isPinned(template: ScheduleTemplate) -> Bool {
        routes.contains { matches($0, template) }
    }

    // MARK: Matching

    /// Один и тот же поезд на том же маршруте — один закреплённый шаблон,
    /// даже если у него поменялись платформы или время стоянок.
    private func matches(_ route: SavedRoute, _ template: ScheduleTemplate) -> Bool {
        SavedRoutesMatcher.matches(template, route: route)
    }

    // MARK: Persistence

    private static func load(from defaults: UserDefaults) -> [SavedRoute] {
        guard let data = defaults.data(forKey: StorageKey.pinnedRoutes) else { return [] }

        do {
            let decoded = try SavedRoutesCodec.decodeVersioned(data)
            return Array(decoded.prefix(capacity))
        } catch {
            // Нечитаемое значение сохраняем рядом и начинаем с пустого списка.
            defaults.set(data, forKey: StorageKey.pinnedRoutes + ".bak")
            defaults.removeObject(forKey: StorageKey.pinnedRoutes)
            return []
        }
    }

    private func persist() {
        guard let data = try? SavedRoutesCodec.encodeVersioned(routes) else { return }
        defaults.set(data, forKey: StorageKey.pinnedRoutes)
    }
}
