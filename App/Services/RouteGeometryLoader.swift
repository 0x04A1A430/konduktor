import Combine
import Core
import Foundation

// MARK: - Loader

/// Геометрия маршрута для карты: один провайдер за другим, без блокировки главного потока.
///
/// Порядок попыток: удалённый сервис (если настроен `Config.shared.remoteBaseURL`),
/// затем геометрия из бандла, и всегда — прямая линия по станциям.
/// Загрузка на поездку одна: повторный `load(trip:)` для той же поездки
/// ничего не перезапускает, а смена поездки отменяет предыдущую задачу.
@MainActor
final class RouteGeometryLoader: ObservableObject {

    /// Общий экземпляр: карточка и полноэкранная карта показывают одну и ту же линию.
    static let shared = RouteGeometryLoader()

    @Published private(set) var path: RoutePath?
    @Published private(set) var isLoading = false

    private var requestedTripID: UUID?
    private var loadedTripID: UUID?
    private var task: Task<Void, Never>?

    private init() {}

    // MARK: Loading

    /// Загружает геометрию для поездки. Уже загруженная поездка не трогается.
    func load(trip: Trip) {
        if loadedTripID == trip.id, path != nil { return }
        if requestedTripID == trip.id, isLoading { return }

        task?.cancel()
        requestedTripID = trip.id
        isLoading = true

        let snapshot = trip
        task = Task { [weak self] in
            let resolved = await Self.resolve(trip: snapshot)
            guard !Task.isCancelled else { return }
            guard let self, self.requestedTripID == snapshot.id else { return }

            self.path = resolved
            self.loadedTripID = resolved == nil ? nil : snapshot.id
            self.isLoading = false
            self.task = nil
        }
    }

    /// Сбрасывает кэш — следующий `load(trip:)` пройдёт цепочку заново.
    func reset() {
        task?.cancel()
        task = nil
        requestedTripID = nil
        loadedTripID = nil
        isLoading = false
        path = nil
    }

    // MARK: Providers

    /// Цепочка провайдеров выполняется вне главного актора: сеть и файлы не держат UI.
    nonisolated private static func resolve(trip: Trip) async -> RoutePath? {
        if let baseURL = Config.shared.remoteBaseURL {
            let remote = RemoteGeometryProvider(baseURL: baseURL, cacheDirectory: cacheDirectory)
            if let path = try? await remote.geometry(for: trip), path.points.count >= 2 {
                return path
            }
        }

        if let path = try? await BundledGeometryProvider().geometry(for: trip), path.points.count >= 2 {
            return path
        }

        // Прямая по станциям не может не получиться, но и её ошибку карта переживёт.
        return try? await StraightGeometryProvider().geometry(for: trip)
    }

    /// Куда удалённый провайдер может класть кэш ответов.
    nonisolated private static var cacheDirectory: URL? {
        FileManager.default
            .urls(for: .cachesDirectory, in: .userDomainMask)
            .first?
            .appendingPathComponent("RouteGeometry", isDirectory: true)
    }
}
