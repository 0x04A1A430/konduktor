import Combine
import Foundation
import MapKit
import UIKit

// MARK: - Tile source

/// Какой источник тайлов активен сейчас. Один на приложение: карточка и
/// полный экран просят одно и то же и подписывают карту одинаково.
final class OSMDarkTileState: ObservableObject {
    static let shared = OSMDarkTileState()

    @Published private(set) var source: OSMDarkTileOverlay.Source = .esri

    private init() {}

    func activate(_ source: OSMDarkTileOverlay.Source) {
        guard source != self.source else { return }
        self.source = source
    }
}

// MARK: - Tiles

/// Тёмная подложка карты без ключей: Esri Dark Gray Canvas на данных
/// OpenStreetMap, запасной источник — CARTO dark_matter.
///
/// MapKit умеет подставлять в шаблон только `{x}`, `{y}` и `{z}`, а CARTO
/// просит ещё поддомен `{s}` и retina-суффикс `{r}` — поэтому адрес собираем сами.
final class OSMDarkTileOverlay: MKTileOverlay {

    enum Source: String {
        case esri
        case carto
    }

    /// Основной источник: бесплатный, без ключа, оси в порядке y/x.
    static let esriTemplate =
        "https://services.arcgisonline.com/ArcGIS/rest/services/Canvas/"
        + "World_Dark_Gray_Base/MapServer/tile/{z}/{y}/{x}"

    /// Запасной источник: бесплатный стиль, никаких токенов доступа.
    static let cartoTemplate = "https://{s}.basemaps.cartocdn.com/dark_all/{z}/{x}/{y}{r}.png"

    /// Поддомены балансировки CARTO. Выбираем детерминированно по тайлу,
    /// чтобы один и тот же тайл всегда шёл с одного хоста и не плодил кэш.
    private static let hosts = ["a", "b", "c"]

    /// Живые рендереры: смена источника перезагружает все, без таймеров.
    private static let live = NSHashTable<MKTileOverlayRenderer>.weakObjects()

    /// Регистрирует рендерер, чтобы он узнал о смене источника тайлов.
    static func register(_ renderer: MKTileOverlayRenderer) {
        live.add(renderer)
    }

    /// Активный источник. По нему же выбирается подпись под картой.
    static var source: Source { OSMDarkTileState.shared.source }

    /// Один шаг запасной цепочки: Esri → CARTO. Дальше некуда — снизу
    /// всегда остаётся карта Apple, поэтому пустой карты не будет.
    static func useFallback() {
        guard source != .carto else { return }
        OSMDarkTileState.shared.activate(.carto)
        for renderer in live.allObjects {
            renderer.reloadData()
        }
    }

    init() {
        super.init(urlTemplate: Self.esriTemplate)
        // false: под тайлами остаётся тёмная карта Apple — её видно, пока
        // тайлы не пришли или не загрузились (офлайн, заблокированный хост).
        canReplaceMapContent = false
        tileSize = CGSize(width: 256, height: 256)
        minimumZ = 0
        maximumZ = 19
    }

    override func url(forTilePath path: MKTileOverlayPath) -> URL {
        let string = Self.urlString(for: Self.source, path: path)
        return URL(string: string) ?? super.url(forTilePath: path)
    }

    /// Адрес тайла под конкретный источник: у Esri оси идут y/x, без `{s}`.
    static func urlString(for source: Source, path: MKTileOverlayPath) -> String {
        switch source {
        case .esri:
            // Эта подложка существует до z16: выше просим родительский тайл,
            // иначе на крупном масштабе в карте остались бы дырки.
            let zoom = min(path.z, 16)
            let shift = path.z - zoom
            let x = shift > 0 ? path.x >> shift : path.x
            let y = shift > 0 ? path.y >> shift : path.y
            return "https://services.arcgisonline.com/ArcGIS/rest/services/Canvas/"
                + "World_Dark_Gray_Base/MapServer/tile/\(zoom)/\(y)/\(x)"

        case .carto:
            let slot = abs((path.x &+ path.y) % Self.hosts.count)
            let suffix = path.contentScaleFactor > 1 ? "@2x" : ""
            return "https://\(Self.hosts[slot]).basemaps.cartocdn.com/dark_all/"
                + "\(path.z)/\(path.x)/\(path.y)\(suffix).png"
        }
    }
}
