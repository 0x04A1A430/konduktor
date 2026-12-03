import Foundation
import MapKit
import UIKit

// MARK: - Tiles

/// Тёмная подложка карты без ключей: CARTO dark_matter на данных OpenStreetMap.
///
/// MapKit умеет подставлять в шаблон только `{x}`, `{y}` и `{z}`, а источнику
/// нужны ещё поддомен `{s}` и retina-суффикс `{r}` — поэтому адрес собираем сами.
/// `canReplaceMapContent` убирает стандартную подложку целиком: на карте
/// остаются только наши линии, станции и поезд.
final class OSMDarkTileOverlay: MKTileOverlay {

    /// Шаблон источника: бесплатный стиль, никаких токенов доступа.
    static let template = "https://{s}.basemaps.cartocdn.com/dark_all/{z}/{x}/{y}{r}.png"

    /// Поддомены балансировки CARTO. Выбираем детерминированно по тайлу,
    /// чтобы один и тот же тайл всегда шёл с одного хоста и не плодил кэш.
    private static let hosts = ["a", "b", "c"]

    init() {
        super.init(urlTemplate: Self.template)
        canReplaceMapContent = true
        tileSize = CGSize(width: 256, height: 256)
        minimumZ = 0
        maximumZ = 19
    }

    override func url(forTilePath path: MKTileOverlayPath) -> URL {
        let slot = abs((path.x &+ path.y) % Self.hosts.count)
        let suffix = path.contentScaleFactor > 1 ? "@2x" : ""
        let string = "https://\(Self.hosts[slot]).basemaps.cartocdn.com/dark_all/"
            + "\(path.z)/\(path.x)/\(path.y)\(suffix).png"
        return URL(string: string) ?? super.url(forTilePath: path)
    }
}
