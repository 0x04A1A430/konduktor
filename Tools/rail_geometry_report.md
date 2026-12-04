# Real railway geometry — per-pair legs

generated: 2026-12-04T09:31:25Z

bbox: S49.8 W42.0 N53.2 E49.5
source: https://overpass.openstreetmap.fr/api/interpreter
extract: 13.9 MB, ways 18356 (used 4290), nodes 71423, edges 71468

## Snapping
- stations named in schedules.json: 888
- snapped tier 1 (<= 8 km): 106
- snapped tier 2 (<= 30 km, detour < 2.5x): 54
- tier-2 snaps rejected after routing: 29
  - Актобе, Арал Тенизи, Арчеда, Атырау, Бекбеке, Бершугир, Вешкайма, Глотовка, Досанг, Жайсан, Жем, Жосалы, Искине, Казалы, Казахстан, Камыстыбас, Кандыагаш, Кулатка, Макат, Митрофановка, Мугалжар, Подгорное, Сабурово, Сексеул, Тендык, Торбеево, Торетам, Чингирлау, Шалкар
- unsnapped: 728

## Legs
- unique station pairs in schedules.json: 1273
- included in bundle: 86 (26 with a tier-2 endpoint)
- skipped: 1187
  - station outside bbox: 1147
  - routed detour > 4x: 17
  - no path in graph: 7
  - tier-2 snap rejected (no neighbour < 2.5x): 6
  - no rail node within 30 km: 4
  - same rail node: 3
  - tier-2 detour >= 2.5x: 3

## File
- Packages/Core/Sources/Core/Resources/rail_legs.json: 19 KB (19521 B), 3037 points, tolerance 60 m
- budget 1536 KB: ok

## Worst detour ratios
- Саратов-2 → Трофимовский-1: x3.201 (9.7 vs 3.0 km)
- Асеевская → Кузнецк: x3.199 (179.1 vs 56.0 km)
- Анисовка → Саратов-1: x3.182 (35.6 vs 11.2 km)
- Аткарск → Салтыковка: x2.960 (102.1 vs 34.5 km)
- Кирсанов → Платоновка: x2.780 (131.2 vs 47.2 km)

## 047Ж coverage
6/22 legs present — not complete end-to-end
(11 leg(s) fall outside the cached bbox; 6/11 in-bbox legs present)
  - missing Балаково→Вольск-2: no path in graph
  - missing Вольск-2→Сенная: no path in graph
  - missing Сенная→Сухой Карабулак: detour x5.74 > 4.0
  - missing Тамала→Умёт: no path in graph
  - missing Умёт→Кирсанов: no path in graph
  - missing Кирсанов→Тамбов-1: station outside bbox
  - missing Тамбов-1→Сабурово: station outside bbox
  - missing Сабурово→Никифоровка: station outside bbox
  - missing Никифоровка→Мичуринск-Уральский: station outside bbox
  - missing Мичуринск-Уральский→Богоявленск: station outside bbox
  - missing Богоявленск→Раненбург: station outside bbox
  - missing Раненбург→Троекурово: station outside bbox
  - missing Троекурово→Топиллы: station outside bbox
  - missing Топиллы→Павелец-Тульский: station outside bbox
  - missing Павелец-Тульский→Узуново: station outside bbox
  - missing Узуново→Москва-Павелецкая: station outside bbox
