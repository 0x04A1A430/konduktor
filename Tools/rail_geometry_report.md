# Real railway geometry — per-pair legs

generated: 2026-12-04T10:13:26Z

bbox: S39.778 W35.658 N61.017 E62.328
source: https://overpass.openstreetmap.fr/api/interpreter
extract: 113.5 MB, ways 138705 (used 33149), nodes 584305, edges 585146

## Graph gaps
- union-find bridges (nearest pair across components, <= 8 km): 447
- components: 490 -> 43
- longest component bridge: 7.75 km
- same-component holes filled (way end -> nearest node, local reach 12 km): 998
  - coincident nodes (ways touch, no shared node): 0
  - longest hole: 8.00 km

## Station anchors
- stations named in schedules.json: 888
- re-anchored on OSM `railway=station|halt`: 93
  - moved: 93 (accepted within 40 km)
  - moved >= 5 km: 0
- re-anchor rejected (> 40 km away): 52
  - Башмаково, Безенчук, Белинская, Бобров, Вернадовка, Владимировка, Возрождение, Горшечное, Графская, Губкин, Добринка, Долгоруково, Евдаково, Екатериновка, Ефремов, Жердевка, Зайцевка, Кариан-Строганово, Касторная-Курская, Касторная-Новая, Кривецкая, Кулатка, Кшень, Митрофановка, Народная, Новохопёрск, Оборона, Обшаровка, Пачелма, Подгорное, Потьма, Прохоровка, Разъезд № 2, Разъезд № 3, Ржава, Ржакса, Римско-Корсаковка, Россошь, Рукополь, Сабурово, Сампур, Соседка, Становая, Таловая, Тербуны, Терновка, Титово, Токарёвка, Узловая-1, Усмань, Чакино, Чаплыжное
- no OSM station node found: 743
- snapped to a rail node <= 3 km: 432/888

## Legs
- unique station pairs in schedules.json: 1273
- included in bundle: 537
- skipped: 736
  - no rail node within 3 km of the anchor: 460
  - station outside bbox: 245
  - routed detour > 4x: 14
  - stations closer than 1 km: 12
  - same rail node: 4
  - no path in graph: 1

## File
- Packages/Core/Sources/Core/Resources/rail_legs.json: 186 KB (190729 B), 32171 points, tolerance 60 m
- budget 3000 kB: ok

## Coverage per train
- templates with **all** legs present: 18/225
- templates with at least one leg: 222/225
- legs present across all templates: 3323/6457

Best covered templates:
- 009Г: 9/9
- 009Ж: 9/9
- 025В: 8/8
- 031В: 9/9
- 031М: 10/10
- 045В: 7/7
- 047Б: 10/10
- 047Д: 10/10
- 047Ж: 22/22
- 047Й: 23/23

## Worst detour ratios
- Алпатово → Наурская: x3.813 (24.7 vs 6.5 km)
- Переметная → Таскала: x3.356 (4.7 vs 1.4 km)
- Смеловская → Ташбулатово: x3.135 (17.3 vs 5.5 km)
- Новоотрадная → Толкай: x3.077 (23.0 vs 7.5 km)
- Лихая → Россошь: x3.034 (1280.5 vs 422.0 km)

## Anchors that moved the most (old → new)
- Три Острова: 4.9 km (51.1524,43.7663 → 51.1602,43.6977)
- Кистендей: 4.3 km (52.0748,43.6200 → 52.1028,43.6641)
- Матышево: 4.3 km (50.8935,44.1674 → 50.8572,44.1876)
- Моршанск: 3.1 km (53.4500,41.8100 → 53.4413,41.7658)
- Мичуринск-Воронежский: 2.9 km (52.8900,40.4900 → 52.9020,40.4515)
- Балаково: 2.9 km (52.0278,47.8007 → 52.0028,47.7884)
- Балашов-Пассажирский: 2.7 km (51.5470,43.1670 → 51.5454,43.1282)
- Липецк: 2.7 km (52.6100,39.6000 → 52.6241,39.5680)
- Андреевка: 2.7 km (52.0205,43.5741 → 52.0440,43.5667)
- Елец: 2.3 km (52.6200,38.5000 → 52.6059,38.5257)

## station_coords.json updates
- written (accepted, moved >= 5 km): 0
