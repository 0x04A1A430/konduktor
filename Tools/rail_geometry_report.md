# Real railway geometry — per-pair legs

generated: 2026-12-04T09:51:09Z

bbox: S49.679 W36.352 N56.699 E49.725
source: https://overpass.openstreetmap.fr/api/interpreter
extract: 32.6 MB, ways 41902 (used 10878), nodes 154966, edges 155910

## Graph gaps
- union-find bridges (nearest pair across components, <= 8 km): 113
- components: 119 -> 6
- longest component bridge: 6.94 km
- same-component holes filled (way end -> nearest node, local reach 12 km): 391
  - coincident nodes (ways touch, no shared node): 0
  - longest hole: 7.99 km

## Station anchors
- stations named in schedules.json: 888
- re-anchored on OSM `railway=station|halt`: 93
  - moved: 93 (accepted within 40 km)
  - moved >= 5 km: 0
- re-anchor rejected (> 40 km away): 52
  - Башмаково, Безенчук, Белинская, Бобров, Вернадовка, Владимировка, Возрождение, Горшечное, Графская, Губкин, Добринка, Долгоруково, Евдаково, Екатериновка, Ефремов, Жердевка, Зайцевка, Кариан-Строганово, Касторная-Курская, Касторная-Новая, Кривецкая, Кулатка, Кшень, Митрофановка, Народная, Новохопёрск, Оборона, Обшаровка, Пачелма, Подгорное, Потьма, Прохоровка, Разъезд № 2, Разъезд № 3, Ржава, Ржакса, Римско-Корсаковка, Россошь, Рукополь, Сабурово, Сампур, Соседка, Становая, Таловая, Тербуны, Терновка, Титово, Токарёвка, Узловая-1, Усмань, Чакино, Чаплыжное
- no OSM station node found: 743
- snapped to a rail node <= 3 km: 180/888

## Legs
- unique station pairs in schedules.json: 1273
- included in bundle: 249
- skipped: 1024
  - station outside bbox: 818
  - no rail node within 3 km of the anchor: 200
  - routed detour > 4x: 3
  - stations closer than 1 km: 2
  - no path in graph: 1

## File
- Packages/Core/Sources/Core/Resources/rail_legs.json: 62 KB (63615 B), 9954 points, tolerance 60 m
- budget 3000 kB: ok

## Coverage per train
- templates with **all** legs present: 9/225
- templates with at least one leg: 199/225
- legs present across all templates: 1439/6457

Best covered templates:
- 025В: 8/8
- 031В: 9/9
- 047Б: 10/10
- 047Д: 10/10
- 047Ж: 22/22
- 047Й: 23/23
- 065М: 7/7
- 389Ж: 7/7
- 390Ж: 7/7
- 379Й: 32/34

## Worst detour ratios
- Гротовский → Милославское: x2.575 (56.9 vs 22.1 km)
- Балаково → Балаковская АЭС: x2.363 (31.5 vs 13.3 km)
- Долгоруково → Плоты: x2.020 (22.2 vs 11.0 km)
- Кистендей → Ртищево-1: x1.852 (36.1 vs 19.5 km)
- Нефтяная → Примыкание: x1.790 (16.7 vs 9.3 km)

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
