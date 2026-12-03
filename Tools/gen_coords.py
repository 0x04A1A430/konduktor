#!/usr/bin/env python3
"""Fill station_coords.json gaps from schedule stop times.

Curated ANCHORS (real coordinates) are applied first and always win. Remaining
unknown stops are placed along the time-fraction between the surrounding known
anchors of the train that visits them (3 passes, so points placed in one pass
become anchors for other trains). Whatever is left gets the nearest
same-timezone known station shifted by +0.05 deg.

After interpolation a topology repair pass walks the stop graph built from
schedules.json: every non-anchored station is pulled towards the
distance-weighted centroid of its graph neighbours, so a stop that the
interpolation put on the wrong side of the map snaps back onto its route.
Anchors never move and the pass iterates to a fixed point, which keeps the
output idempotent.

The run also reports:
  * diff of every curated anchor against the file value (old vs new, km);
  * the topology repair: stations moved, max movement, worst offenders with
    the neighbours that pulled them, and an implied-speed check on every leg
    of every train (> 200 km/h or < 10 km/h means the polyline is lying);
  * a route sanity check: adjacent-stop distances > 120 km and the implied
    average speed of each train's polyline (reported only, never fatal).

python3, standard library only.
"""

import hashlib
import json
import math
import os
import sys
import zlib

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RES = os.path.join(ROOT, "Packages", "Core", "Sources", "Core", "Resources")
STATIONS_PATH = os.path.join(RES, "stations.json")
COORDS_PATH = os.path.join(RES, "station_coords.json")
SCHEDULES_PATH = os.path.join(RES, "schedules.json")

PASSES = 3
STEP_DEG = 0.02          # deg per stop step when extrapolating
MAX_EXTRAP = 1.5         # deg, hard cap for extrapolated points
FALLBACK_SHIFT = 0.05    # deg, offset applied to fallback copies
DUPE_EPS = 0.002         # deg, min allowed distance between two stations
SEG_MAX = 5.0            # deg, max allowed distance from anchor segment
DECIMALS = 4

# ---- topology repair (runs after interpolation, before writing) ----------
SPEED_KMH = 55.0         # nominal average turning stop offsets into km
REPAIR_ERR_KM = 60.0     # implied-vs-current error that triggers a move
REPAIR_ALPHA = 0.6       # damping per pass: keeps the iteration contracting
REPAIR_PASSES = 12       # hard cap, the loop normally settles in 3-5 passes
REPAIR_LEG_KM = 120.0    # a stop this far from both neighbours bulges the line
REPAIR_LEG_MIN = 250.0   # ...when the timetable leg across it is shorter
CONSIST_FACTOR = 4.0     # an edge is credible if dist <= max(FLOOR, F*leg);
CONSIST_FLOOR_KM = 150.0 # beyond that it is one of the endpoints lying
MIN_SEP_DEG = 0.004      # deg, no two stations may end up closer than this
NUDGE_DEG = 0.006        # deg, separation pushed to when they do

# Real coordinates (lat, lon, 4 decimals). Applied before interpolation and
# never overwritten by it. Hubs + every station of the Saratov node.
ANCHORS = {
    "Москва-Павелецкая": (55.7299, 37.6390),
    "Москва-Казанская": (55.7735, 37.6562),
    "Москва-Ленинградская": (55.7763, 37.6556),
    "Москва-Ярославская": (55.7765, 37.6550),
    "Москва-Курская": (55.7577, 37.6597),
    "Москва-Белорусская": (55.7766, 37.5815),
    "Москва-Киевская": (55.7436, 37.5653),
    "Санкт-Петербург-Главный": (59.9311, 30.3609),
    "Саратов-1": (51.5336, 46.0343),
    "Саратов-2": (51.5410, 46.0080),
    "Саратов-3": (51.5620, 45.9720),
    "Энгельс-1": (51.5010, 46.1330),
    "Балаково": (52.0278, 47.8007),
    "Вольск-1": (52.0450, 47.3800),
    "Вольск-2": (52.0380, 47.3100),
    "Пугачёвск": (52.0130, 48.8030),
    "Ершов": (51.3510, 48.2760),
    "Красный Кут": (50.9510, 46.9700),
    "Новоузенск": (50.7600, 48.1030),
    "Маркс": (51.7110, 46.7480),
    "Хвалынск": (52.4900, 48.0980),
    "Аткарск": (51.8730, 45.0000),
    "Ртищево-1": (52.2720, 43.7870),
    "Балашов-Пассажирский": (51.5470, 43.1670),
    "Калининск-Саратовский": (51.5000, 44.4700),
    "Озинки": (51.2000, 49.7500),
    "Дергачи": (51.2300, 48.7500),
    "Сенная": (52.1500, 46.9600),
    "Степное": (51.5500, 46.3500),
    "Советское": (51.4500, 46.7200),
    "Мокроус": (51.2400, 47.6800),
    "Питерка": (50.6000, 47.4500),
    "Александров Гай": (50.1300, 48.5500),
    "Самойловка": (51.1800, 43.6300),
    "Лысые Горы": (51.5300, 44.8300),
    "Анисовка": (51.4900, 46.1800),
    "Увек": (51.4800, 45.9800),
    "Трофимовский-1": (51.5200, 45.9800),
    "Трофимовский-2": (51.5150, 46.0100),
    "Примыкание": (51.5050, 46.0600),
    "Нефтяная": (51.5000, 46.0900),
    "Зоринский": (51.5100, 46.0700),
    "Балаковская АЭС": (52.0700, 47.9500),
    "Рукополь": (51.6500, 47.5000),
    "Титоренко": (51.6000, 47.3000),
    "Балашов-1": (51.5500, 43.1500),
    "Аркадак": (51.9330, 43.5000),
    "Романовка": (51.7531, 42.7506),
    "Петровск-Саратовский": (52.2958, 45.3880),
    "Урбах": (51.2369, 46.9770),
    "Красноармейск": (51.0233, 45.6983),
    "Казань-Пассажирская": (55.7880, 49.1010),
    "Нижний Новгород-Московский": (56.3220, 43.9360),
    "Самара": (53.1959, 50.1002),
    "Волгоград-1": (48.7120, 44.5140),
    "Ростов-Главный": (47.2225, 39.7180),
    "Краснодар-1": (45.0355, 38.9753),
    "Адлер": (43.4280, 39.9230),
    "Сочи": (43.5855, 39.7231),
    "Воронеж-1": (51.6600, 39.2000),
    "Курск": (51.7300, 36.1900),
    "Орёл": (52.9700, 36.0700),
    "Тула-1-Курская": (54.1930, 37.6180),
    "Смоленск": (54.7800, 32.0450),
    "Брянск-Орловский": (53.2430, 34.3630),
    "Ярославль-Главный": (57.6260, 39.8850),
    "Вологда-1": (59.2200, 39.8900),
    "Архангельск": (64.5400, 40.5200),
    "Мурманск": (68.9700, 33.0700),
    "Петрозаводск": (61.7900, 34.3500),
    "Псков-Пассажирский": (57.8200, 28.3300),
    "Великий Новгород": (58.5200, 31.2700),
    "Иваново": (57.0000, 40.9700),
    "Владимир": (56.1300, 40.4000),
    "Рязань-1": (54.6200, 39.7400),
    "Ряжск-1": (53.7000, 40.0600),
    "Мичуринск-Воронежский": (52.8900, 40.4900),
    "Тамбов-1": (52.7200, 41.4500),
    "Пенза-1": (53.2000, 45.0000),
    "Ульяновск-Центральный": (54.3200, 48.4000),
    "Тольятти": (53.5100, 49.4200),
    "Оренбург": (51.7700, 55.1000),
    "Уфа": (54.7400, 55.9700),
    "Пермь-2": (58.0100, 56.2500),
    "Екатеринбург-Пассажирский": (56.8400, 60.6000),
    "Челябинск-Главный": (55.1600, 61.4000),
    "Курган": (55.4400, 65.3400),
    "Тюмень": (57.1500, 65.5300),
    "Омск-Пассажирский": (54.9900, 73.3700),
    "Новосибирск-Главный": (55.0300, 82.9200),
    "Барнаул": (53.3500, 83.7800),
    "Кемерово": (55.3500, 86.0800),
    "Новокузнецк": (53.7500, 87.1000),
    "Томск-1": (56.4900, 84.9700),
    "Красноярск-Пассажирский": (56.0100, 92.8700),
    "Абакан": (53.7200, 91.4300),
    "Иркутск-Пассажирский": (52.2800, 104.2800),
    "Улан-Удэ": (51.8300, 107.5800),
    "Чита-2": (52.0300, 113.5000),
    "Хабаровск-1": (48.4800, 135.0700),
    "Комсомольск-на-Амуре": (50.5500, 137.0000),
    "Владивосток": (43.1200, 131.8900),
    "Благовещенск": (50.2900, 127.5300),
    "Тында": (55.1500, 124.7300),
    "Нерюнгри-Пассажирская": (56.6600, 124.7200),
    "Сургут": (61.2500, 73.4000),
    "Нижневартовск": (60.9400, 76.5700),
    "Новый Уренгой": (66.0800, 76.6800),
    "Салехард": (66.5300, 66.6100),
    "Сыктывкар": (61.6700, 50.8400),
    "Киров": (58.6000, 49.6600),
    "Ижевск": (56.8500, 53.2000),
    "Набережные Челны": (55.7400, 52.4000),
    "Астрахань-1": (46.3500, 48.0400),
    "Махачкала": (42.9800, 47.5000),
    "Грозный": (43.3200, 45.6900),
    "Нальчик": (43.4800, 43.6000),
    "Владикавказ": (43.0300, 44.6800),
    "Ставрополь": (45.0400, 41.9700),
    "Элиста": (46.3100, 44.2700),
    "Кисловодск": (43.9050, 42.7160),
    "Минеральные Воды": (44.2100, 43.1300),
    "Новороссийск": (44.7200, 37.7700),
    "Туапсе": (44.1000, 39.0800),
    "Керчь": (45.3500, 36.4700),
    "Симферополь": (44.9500, 34.1000),
    "Севастополь": (44.6000, 33.5300),
    # Additional regional node stations (Saratov oblast and the edge branches).
    "Турки": (51.9667, 43.2833),
    "Новые Бурасы": (52.1167, 46.0833),
    "Духовницкое": (52.4500, 48.1833),
    "Ивантеевка-Саратовская": (51.7167, 49.0833),
    "Перелюб": (51.8667, 49.9500),
    "Фёдоровка": (51.2167, 47.5833),
    "Ровное": (50.9833, 46.0333),
    "Камышин": (50.0983, 45.4000),
    "Котово": (50.4667, 44.8000),
    "Большая Черниговка": (52.0833, 49.6167),
    "Беково": (52.4667, 43.9500),
    "Колышлей": (52.7000, 44.8000),
    "Сердобск": (52.4667, 44.2167),
    "Кирсанов": (52.6500, 42.7333),
    "Сызрань-1": (53.1500, 48.4667),
    "Чапаевск": (52.9833, 49.7000),
    "Новоспасское": (53.1500, 47.7500),
    "Енотаевка": (47.2400, 47.0300),
    "Харабалинская": (47.4000, 47.2500),
}


def load(path):
    with open(path, "r", encoding="utf-8") as f:
        return json.load(f)


def md5(path):
    h = hashlib.md5()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def haversine_km(a, b):
    lat1, lon1 = math.radians(a[0]), math.radians(a[1])
    lat2, lon2 = math.radians(b[0]), math.radians(b[1])
    dlat = lat2 - lat1
    dlon = lon2 - lon1
    h = (math.sin(dlat / 2.0) ** 2
         + math.cos(lat1) * math.cos(lat2) * math.sin(dlon / 2.0) ** 2)
    return 6371.0088 * 2.0 * math.asin(min(1.0, math.sqrt(h)))


def stop_offsets(stops):
    """Minutes offset per stop: d when non-nil else a; first stop is 0."""
    out = []
    prev = 0.0
    for i, s in enumerate(stops):
        if i == 0:
            out.append(0.0)
            continue
        v = s.get("d")
        if v is None:
            v = s.get("a")
        if v is None:
            v = prev
        out.append(float(v))
        prev = float(v)
    return out


def lerp(a, b, f):
    return (a[0] + (b[0] - a[0]) * f, a[1] + (b[1] - a[1]) * f)


def unit(a, b):
    dx = b[1] - a[1]
    dy = b[0] - a[0]
    n = (dx * dx + dy * dy) ** 0.5
    if n == 0:
        return None
    return (dy / n, dx / n)  # (dlat, dlon) per unit of shift


def deg_dist(a, b):
    return ((a[0] - b[0]) ** 2 + (a[1] - b[1]) ** 2) ** 0.5


def seg_dist(p, a, b):
    """Distance from p to segment a-b in plain lat/lon degrees."""
    ax, ay = a[1], a[0]
    bx, by = b[1], b[0]
    px, py = p[1], p[0]
    vx, vy = bx - ax, by - ay
    l2 = vx * vx + vy * vy
    if l2 == 0:
        return deg_dist(p, a)
    t = ((px - ax) * vx + (py - ay) * vy) / l2
    t = max(0.0, min(1.0, t))
    cx, cy = ax + vx * t, ay + vy * t
    return ((px - cx) ** 2 + (py - cy) ** 2) ** 0.5


def separate_duplicates(coords, station_names):
    """Nudge interpolated stations that landed closer than DUPE_EPS apart.

    Two distinct stops can share the same time fraction on parallel trains and
    so receive the same point. Curated ANCHORS never move; the later name of a
    colliding pair is pushed away from its twin by 2*DUPE_EPS, deterministically.
    """
    anchors = set(ANCHORS)
    names = [n for n in station_names if n in coords]
    moved = []
    for _ in range(64):
        collisions = []
        for i, first in enumerate(names):
            if first in anchors:
                continue
            pa = coords[first]
            for second in names[i + 1:]:
                if second in anchors:
                    continue
                if deg_dist(pa, coords[second]) < DUPE_EPS:
                    collisions.append((first, second))
        if not collisions:
            break
        for first, second in collisions:
            pa = coords[first]
            pb = coords[second]
            dx, dy = pb[1] - pa[1], pb[0] - pa[0]
            length = (dx * dx + dy * dy) ** 0.5
            if length < 1e-9:
                angle = (zlib.crc32(second.encode("utf-8")) % 360) * math.pi / 180.0
                dx, dy = math.cos(angle), math.sin(angle)
                length = 1.0
            scale = (DUPE_EPS * 2.0) / length
            coords[second] = (pb[0] + dy * scale, pb[1] + dx * scale)
            moved.append(second)
    return moved


def process_train(train, coords, pending, provenance):
    """Place unknown stops of one train; returns number of new placements."""
    stops = train.get("s") or []
    n = len(stops)
    if n < 2:
        return 0
    offs = stop_offsets(stops)
    known = [coords.get(s.get("n")) for s in stops]

    known_idx = [i for i, v in enumerate(known) if v is not None]
    if not known_idx:
        return 0  # no anchor at all on this train

    chain_dir = None
    if len(known_idx) >= 2:
        chain_dir = unit(known[known_idx[0]], known[known_idx[-1]])

    placed = 0
    i = 0
    while i < n:
        if known[i] is not None:
            i += 1
            continue
        j = i
        while j < n and known[j] is None:
            j += 1
        prev_i = i - 1 if i > 0 else None
        next_i = j if j < n else None

        if prev_i is not None and next_i is not None:
            a, b = known[prev_i], known[next_i]
            oa, ob = offs[prev_i], offs[next_i]
            span = ob - oa
            for k in range(i, j):
                name = stops[k].get("n")
                if name in coords or name in pending:
                    continue
                if span > 0:
                    f = (offs[k] - oa) / span
                else:
                    f = (k - prev_i) / float(next_i - prev_i)
                f = max(0.0, min(1.0, f))
                p = lerp(a, b, f)
                pending[name] = p
                provenance[name] = ("lerp", a, b, p)
                placed += 1
        elif chain_dir is not None:
            if next_i is not None:  # unknown prefix: go backwards from anchor
                anchor = known[next_i]
                ref = next_i
                sign = -1.0
            else:                   # unknown suffix: go forwards from anchor
                anchor = known[prev_i]
                ref = prev_i
                sign = 1.0
            for k in range(i, j):
                name = stops[k].get("n")
                if name in coords or name in pending:
                    continue
                steps = abs(ref - k)
                shift = min(STEP_DEG * steps, MAX_EXTRAP)
                p = (anchor[0] + sign * chain_dir[0] * shift,
                     anchor[1] + sign * chain_dir[1] * shift)
                pending[name] = p
                provenance[name] = ("extrap", anchor, anchor, p)
                placed += 1
        i = j
    return placed


def anchor_diff_report(old, anchors):
    """Print old-vs-new distance for every curated anchor; return moved list."""
    moved = []
    new_only = []
    for name, p in sorted(anchors.items()):
        o = old.get(name)
        if o is None:
            new_only.append(name)
            continue
        d = haversine_km(o, p)
        moved.append((d, name, o, p))
    moved.sort(reverse=True)
    print("curated anchors       : %d (in file before: %d, new: %d)"
          % (len(anchors), len(anchors) - len(new_only), len(new_only)))
    if new_only:
        print("new anchor keys       : %s" % ", ".join(sorted(new_only)))
    print("anchor diff (old -> new, km):")
    for d, name, o, p in moved:
        flag = "  <== >30 km" if d > 30.0 else ""
        print("  %-28s %7.1f km  (%.4f,%.4f) -> (%.4f,%.4f)%s"
              % (name, d, o[0], o[1], p[0], p[1], flag))
    big = [m for m in moved if m[0] > 30.0]
    print("anchors moved > 30 km : %d%s"
          % (len(big), (": " + ", ".join(m[1] for m in big)) if big else ""))
    return big


def route_sanity_report(trains, coords):
    """Adjacent-stop distances and implied polyline speed. Report only.

    Plausible average rail speed on these routes is roughly 40-160 km/h, so
    anything far outside that band means the polyline is lying. Adjacent-stop
    jumps above 120 km are collected by unique station pair (a repeated pair
    from 20 trains is one data problem, not twenty).
    """
    pairs = {}
    pair_hits = 0
    speeds = []
    for t in trains:
        stops = t.get("s") or []
        offs = stop_offsets(stops)
        pts = [coords.get(s.get("n")) for s in stops]
        total = 0.0
        for i in range(1, len(pts)):
            if pts[i - 1] is None or pts[i] is None:
                continue
            d = haversine_km(pts[i - 1], pts[i])
            total += d
            if d > 120.0:
                pair_hits += 1
                key = tuple(sorted((stops[i - 1].get("n"), stops[i].get("n"))))
                if key not in pairs or d > pairs[key][0]:
                    pairs[key] = (d, t.get("n"))
        dur = offs[-1] if offs else 0.0
        if dur > 0:
            speeds.append((total / (dur / 60.0), total, dur, t.get("n")))

    worst = sorted(pairs.items(), key=lambda kv: kv[1][0], reverse=True)
    print("sanity: adjacent pairs > 120 km : %d occurrences, %d unique pairs"
          % (pair_hits, len(worst)))
    for (a, b), (d, tn) in worst[:10]:
        print("  %7.1f km  %s <-> %s  (e.g. %s)" % (d, a, b, tn))
    if len(worst) > 10:
        print("  ... %d more unique pairs" % (len(worst) - 10))

    speeds.sort(key=lambda x: x[0], reverse=True)
    fast = [s for s in speeds if s[0] > 200.0]
    slow = [s for s in speeds if s[0] < 15.0]
    print("sanity: implied avg speed > 200 km/h: %d, < 15 km/h: %d"
          % (len(fast), len(slow)))
    for sp, total, dur, tn in speeds[:3]:
        print("  fastest %6.1f km/h  %5.0f km / %4.0f min  (%s)"
              % (sp, total, dur, tn))
    return worst


# ---------------------------------------------------------------------------
# Topology repair
# ---------------------------------------------------------------------------
def sched_km(minutes):
    """Scheduled leg length, from the stop offsets at the nominal speed."""
    return max(1.0, float(minutes) * SPEED_KMH / 60.0)


def build_topology(trains, anchors):
    """Adjacency from consecutive stop pairs plus the 'sandwiched' table.

    adj[station][neighbour] = scheduled minutes of the shortest leg seen.
    sandwich[station] = (leg_km, km_to_prev, km_to_next, prev, next) of the
    template leg that passes through the station with the shortest span, used
    when a stop was placed off its own route.
    """
    adj = {}
    sandwich = {}
    for train in trains:
        stops = train.get("s") or []
        if len(stops) < 2:
            continue
        offs = stop_offsets(stops)
        names = [s.get("n") for s in stops]
        for i in range(1, len(names)):
            a, b = names[i - 1], names[i]
            if not a or not b or a == b:
                continue
            minutes = max(1.0, offs[i] - offs[i - 1])
            for x, y in ((a, b), (b, a)):
                row = adj.setdefault(x, {})
                if y not in row or minutes < row[y]:
                    row[y] = minutes
        for i in range(1, len(names) - 1):
            a, b, c = names[i - 1], names[i], names[i + 1]
            if not a or not b or not c or b in anchors or a == b or b == c:
                continue
            leg = sched_km(offs[i + 1] - offs[i - 1])
            rec = (leg, sched_km(offs[i] - offs[i - 1]),
                   sched_km(offs[i + 1] - offs[i]), a, c)
            cur = sandwich.get(b)
            if cur is None or leg < cur[0]:
                sandwich[b] = rec
    return adj, sandwich


def station_edges(coords, adj, name):
    """Neighbours of one station with scheduled km and current km."""
    rows = []
    for nb, minutes in adj.get(name, {}).items():
        if nb not in coords:
            continue
        sched = sched_km(minutes)
        dist = haversine_km(coords[name], coords[nb])
        rows.append({"nb": nb, "sched": sched, "dist": dist,
                     "ok": dist <= max(CONSIST_FLOOR_KM,
                                       CONSIST_FACTOR * sched)})
    return rows


def repair_target(coords, adj, sandwich, name, good, anchors):
    """Implied coordinate for one station: (point, neighbours, kind)."""
    rows = station_edges(coords, adj, name)
    consistent = [r for r in rows if r["ok"]]
    if len(consistent) >= 2:
        use, kind = consistent, "consistent"
    elif name in sandwich and len(adj.get(name, {})) == 2:
        leg, to_prev, to_next, a, b = sandwich[name]
        if a not in coords or b not in coords:
            return None, [], None
        span = haversine_km(coords[a], coords[b])
        da = haversine_km(coords[name], coords[a])
        db = haversine_km(coords[name], coords[b])
        # Both neighbours are close to each other on the ground and far from
        # the stop: the stop itself is off the line, not the pair.
        if not (span >= 0.3 * leg and span < 0.5 * min(da, db)):
            return None, [], None
        t = to_prev / (to_prev + to_next)
        p = (coords[a][0] + (coords[b][0] - coords[a][0]) * t,
             coords[a][1] + (coords[b][1] - coords[a][1]) * t)
        return p, [{"nb": a, "sched": to_prev},
                   {"nb": b, "sched": to_next}], "sandwich"
    else:
        return None, [], None

    def status(nb):
        if nb in anchors:
            return 3.0
        return 2.0 if nb in good else 1.0

    if len(use) == 2:
        e1, e2 = use
        t = e1["sched"] / (e1["sched"] + e2["sched"])
        a, b = coords[e1["nb"]], coords[e2["nb"]]
        return (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t), use, kind
    weight = sum(status(r["nb"]) / r["sched"] for r in use)
    lat = sum(status(r["nb"]) / r["sched"] * coords[r["nb"]][0]
              for r in use) / weight
    lon = sum(status(r["nb"]) / r["sched"] * coords[r["nb"]][1]
              for r in use) / weight
    return (lat, lon), use, kind


def local_energy(coords, adj, name, point):
    """Squared leg-length misfit of one station at a candidate point."""
    rows = station_edges(coords, adj, name)
    use = [r for r in rows if r["ok"]] or rows
    return sum((haversine_km(point, coords[r["nb"]]) - r["sched"]) ** 2
               for r in use)


def topology_repair(coords, trains, anchors):
    """Pull misplaced stops onto their route. Anchors never move.

    Returns (records, adj, passes) where records is one dict per station that
    ended up somewhere else, carrying the original point, the final point and
    the neighbours that pulled it.
    """
    adj, sandwich = build_topology(trains, set(anchors))
    original = dict(coords)
    total_move = {}
    pulled_by = {}
    passes = []

    for _ in range(REPAIR_PASSES):
        good = set(anchors)
        for name in coords:
            if name in anchors:
                continue
            point, _, _ = repair_target(coords, adj, sandwich, name, good,
                                        anchors)
            if point is not None and \
                    haversine_km(coords[name], point) <= REPAIR_ERR_KM:
                good.add(name)

        step = {}
        for name in coords:
            if name in anchors:
                continue
            point, use, kind = repair_target(coords, adj, sandwich, name,
                                             good, anchors)
            if point is None:
                continue
            if haversine_km(coords[name], point) <= REPAIR_ERR_KM:
                continue
            # Only trust neighbours that are themselves anchored or verified.
            if kind == "consistent" and \
                    not any(r["nb"] in good for r in use):
                continue
            if local_energy(coords, adj, name, point) >= \
                    local_energy(coords, adj, name, coords[name]):
                continue
            step[name] = (point, use)

        if not step:
            passes.append((0, 0.0))
            break

        biggest = 0.0
        for name, (point, use) in step.items():
            old = coords[name]
            new = (old[0] + REPAIR_ALPHA * (point[0] - old[0]),
                   old[1] + REPAIR_ALPHA * (point[1] - old[1]))
            moved = haversine_km(old, new)
            biggest = max(biggest, moved)
            total_move[name] = total_move.get(name, 0.0) + moved
            pulled_by[name] = use
            coords[name] = new
        passes.append((len(step), biggest))
        if biggest < 1e-6:
            break

    records = []
    for name, moved in total_move.items():
        if moved < 0.05:
            continue
        nbs = [(r["nb"], round(r["sched"], 1)) for r in pulled_by.get(name, [])]
        records.append({"name": name, "from": original[name],
                        "to": coords[name], "km": moved, "neighbours": nbs})
    records.sort(key=lambda r: (-r["km"], r["name"]))
    return records, adj, passes


def nudge_close_stations(coords, station_names, anchors):
    """Push non-anchored stations apart until none is closer than MIN_SEP_DEG.

    The nudge is deterministic (later name moves away from the earlier one),
    so the pass is a no-op on an already repaired file.
    """
    names = sorted(n for n in station_names if n in coords)
    moved = []
    for _ in range(64):
        collision = False
        for i, first in enumerate(names):
            if first in anchors:
                continue
            pa = coords[first]
            for second in names[i + 1:]:
                if second in anchors:
                    continue
                pb = coords[second]
                if deg_dist(pa, pb) >= MIN_SEP_DEG:
                    continue
                dx, dy = pb[1] - pa[1], pb[0] - pa[0]
                length = (dx * dx + dy * dy) ** 0.5
                if length < 1e-9:
                    angle = (zlib.crc32(second.encode("utf-8")) % 360) \
                        * math.pi / 180.0
                    dx, dy, length = math.cos(angle), math.sin(angle), 1.0
                scale = NUDGE_DEG / length
                coords[second] = (pa[0] + dy * scale, pa[1] + dx * scale)
                moved.append(second)
                collision = True
        if not collision:
            break
    return moved


def leg_speed_report(trains, coords, label):
    """Flag every leg whose haversine length implies > 200 or < 10 km/h."""
    fast = []
    slow = []
    for t in trains:
        stops = t.get("s") or []
        if len(stops) < 2:
            continue
        offs = stop_offsets(stops)
        for i in range(1, len(stops)):
            a, b = stops[i - 1].get("n"), stops[i].get("n")
            pa, pb = coords.get(a), coords.get(b)
            if pa is None or pb is None:
                continue
            minutes = offs[i] - offs[i - 1]
            if minutes <= 0:
                continue
            dist = haversine_km(pa, pb)
            kph = dist / (minutes / 60.0)
            row = (kph, a, b, dist, minutes, t.get("n"))
            if kph > 200.0:
                fast.append(row)
            elif kph < 10.0:
                slow.append(row)
    fast.sort(key=lambda r: -r[0])
    slow.sort(key=lambda r: r[0])
    print("legs %-21s > 200 km/h: %4d   < 10 km/h: %4d"
          % (label, len(fast), len(slow)))
    for kph, a, b, dist, minutes, train in fast[:5]:
        print("  %7.0f km/h  %5.0f km / %4.0f min  %s -> %s  (%s)"
              % (kph, dist, minutes, a, b, train))
    for kph, a, b, dist, minutes, train in slow[:5]:
        print("  %7.1f km/h  %5.1f km / %4.0f min  %s -> %s  (%s)"
              % (kph, dist, minutes, a, b, train))
    return len(fast), len(slow), fast, slow


def repair_is_fixed(passes):
    """True when the last pass found nothing left to move."""
    return not passes or passes[-1][0] == 0 or passes[-1][1] < 1e-6


def topology_report(records, coords, station_names, trains, anchors, passes,
                    before, adj):
    """Print the repair outcome: counts, worst offenders, speed flags."""
    moved = len(records)
    biggest = max((r["km"] for r in records), default=0.0)
    print("topology repair       : moved %d stations, max %.1f km, passes %s"
          % (moved, biggest,
             ", ".join("%d/%.1f" % (n, km) for n, km in passes)))
    if records:
        print("worst offenders (old -> new, pulling neighbours):")
        for r in records[:15]:
            nbs = ", ".join("%s %.0f" % (nb, km) for nb, km in r["neighbours"][:4])
            print("  %8.1f km  %-26s (%.4f,%.4f) -> (%.4f,%.4f)  [%s]"
                  % (r["km"], r["name"], r["from"][0], r["from"][1],
                     r["to"][0], r["to"][1], nbs or "-"))
    isolated = [n for n in station_names if n not in adj]
    print("stations unreachable  : %d in the stop graph%s"
          % (len(isolated),
             (", e.g. " + ", ".join(isolated[:8])) if isolated else ""))
    leg_speed_report(trains, before, "before repair")
    leg_speed_report(trains, coords, "after repair")
    fixed = repair_is_fixed(passes)
    print("repair fixed point    : %s" % ("yes" if fixed else "NO"))
    return fixed


def main():
    stations = load(STATIONS_PATH)
    coords_raw = load(COORDS_PATH)
    schedules = load(SCHEDULES_PATH)
    trains = schedules.get("trains") or []

    station_names = [s["name"] for s in stations]
    tz_by_name = {s["name"]: s.get("timeZoneID") for s in stations}
    origin = {k: (float(v[0]), float(v[1])) for k, v in coords_raw.items()}
    coords = dict(origin)

    # ---- curated anchors: applied before interpolation, always win ---------
    moved_anchors = anchor_diff_report(origin, ANCHORS)
    for name, p in ANCHORS.items():
        coords[name] = p

    unknown0 = [n for n in station_names if n not in coords]
    provenance = {}
    pass_counts = []

    for _ in range(PASSES):
        pending = {}
        for train in trains:
            process_train(train, coords, pending, provenance)
        coords.update(pending)
        pass_counts.append(len(pending))
        if not pending:
            break

    # ---- fallback: nearest same-timezone known station + shift --------------
    # Reference point: the nearest-in-order known stop of a train that visits
    # the station; if there is none, the timezone's known-station centroid.
    ref_point = {}
    for train in trains:
        stops = train.get("s") or []
        idx = [i for i, s in enumerate(stops) if s.get("n") in coords]
        for i, s in enumerate(stops):
            name = s.get("n")
            if name in coords or name in ref_point:
                continue
            if not idx:
                continue
            best = min(idx, key=lambda k: abs(k - i))
            ref_point[name] = coords[stops[best].get("n")]

    tz_known = {}
    tz_centroid = {}
    for n in station_names:
        if n in coords:
            tz = tz_by_name.get(n)
            if tz:
                tz_known.setdefault(tz, []).append(n)

    fallback = []
    for name in station_names:
        if name in coords:
            continue
        tz = tz_by_name.get(name)
        cands = tz_known.get(tz) or []
        if not cands:
            continue
        ref = ref_point.get(name)
        if ref is None:
            if tz not in tz_centroid:
                pts = [coords[c] for c in cands]
                tz_centroid[tz] = (sum(p[0] for p in pts) / len(pts),
                                   sum(p[1] for p in pts) / len(pts))
            ref = tz_centroid[tz]
        src_name = min(cands, key=lambda c: deg_dist(coords[c], ref))
        src = coords[src_name]
        p = (src[0] + FALLBACK_SHIFT, src[1] + FALLBACK_SHIFT)
        coords[name] = p
        provenance[name] = ("fallback", src, src, p)
        fallback.append((name, src_name))

    # ---- topology repair: pull misplaced stops back onto their route --------
    before_repair = dict(coords)
    repaired, adj, repair_passes = topology_repair(coords, trains, ANCHORS)
    nudged = nudge_close_stations(coords, station_names, set(ANCHORS))

    # ---- coincident interpolated points: nudge apart ------------------------
    separated = separate_duplicates(coords, station_names)

    # ---- assemble output ---------------------------------------------------
    out = {}
    for name in station_names:
        if name not in coords:
            continue
        p = coords[name]
        out[name] = [round(p[0], DECIMALS), round(p[1], DECIMALS)]
    extra_keys = sorted(k for k in coords if k not in tz_by_name)
    for k in extra_keys:  # coords for names absent from stations.json: keep
        out[k] = [round(coords[k][0], DECIMALS), round(coords[k][1], DECIMALS)]
    out = dict(sorted(out.items()))

    with open(COORDS_PATH, "w", encoding="utf-8") as f:
        json.dump(out, f, indent=0, separators=(",", ":"),
                  ensure_ascii=False, sort_keys=True)
        f.write("\n")

    # ---- report ------------------------------------------------------------
    resolved = [n for n in station_names if n in out]
    missing = [n for n in station_names if n not in out]
    kinds = {}
    for _, rec in provenance.items():
        kinds[rec[0]] = kinds.get(rec[0], 0) + 1

    max_seg = 0.0
    max_seg_name = None
    for name, rec in provenance.items():
        if name not in out:
            continue
        _, a, b, p = rec
        d = seg_dist(p, a, b)
        if d > max_seg:
            max_seg, max_seg_name = d, name
    max_from_anchor = 0.0
    for name, rec in provenance.items():
        if rec[0] == "extrap" and name in out:
            max_from_anchor = max(max_from_anchor, deg_dist(rec[3], rec[1]))

    names_sorted = sorted(out.keys())
    pts = [(n, out[n]) for n in names_sorted]
    anchor_names = set(ANCHORS)
    dupes = []
    anchor_twins = []
    for i in range(len(pts)):
        for j in range(i + 1, len(pts)):
            d = deg_dist(pts[i][1], pts[j][1])
            if d < DUPE_EPS:
                rec = (pts[i][0], pts[j][0], round(d, 6))
                # Real hubs (Moscow terminals, Чита-1/2) sit metres apart: an
                # anchor coincidence is not an interpolation bug.
                if pts[i][0] in anchor_names or pts[j][0] in anchor_names:
                    anchor_twins.append(rec)
                else:
                    dupes.append(rec)

    bad_round = [n for n in names_sorted
                 if any(v != round(v, DECIMALS) for v in out[n])]
    in_order = names_sorted == list(out.keys())
    size = os.path.getsize(COORDS_PATH)

    print("stations total        : %d" % len(station_names))
    print("resolved              : %d/%d (unknown at start: %d)"
          % (len(resolved), len(station_names), len(unknown0)))
    print("placements per pass   : %s" % pass_counts)
    print("placed by kind        : %s" % (kinds or {}))
    print("fallback (needed)     : %d  (limit 30)" % len(fallback))
    for name, src_name in fallback:
        print("  fallback: %s <- %s" % (name, src_name))
    if max_seg_name is None:
        print("max dist from segment : n/a (no interpolated points)  (< %.1f)"
              % SEG_MAX)
    else:
        print("max dist from segment : %.4f deg [%s]  (< %.1f)"
              % (max_seg, max_seg_name, SEG_MAX))
    print("max extrap from anchor: %.4f deg  (<= %.1f)" % (max_from_anchor, MAX_EXTRAP))
    print("separated collisions  : %d %s"
          % (len(separated), separated[:5] if separated else ""))
    print("dupes < %.3f deg      : %d %s"
          % (DUPE_EPS, len(dupes), dupes[:5] if dupes else ""))
    if anchor_twins:
        print("anchor twins (ok)     : %d %s"
              % (len(anchor_twins), anchor_twins[:5]))
    anchor_shift = max((haversine_km(out[n], ANCHORS[n])
                        for n in ANCHORS if n in out), default=0.0)
    fixed = repair_is_fixed(repair_passes)
    print("nudged < %.3f deg     : %d %s"
          % (MIN_SEP_DEG, len(nudged), nudged[:5] if nudged else ""))
    print("anchors moved         : %.4f km" % anchor_shift)
    print("keys sorted           : %s" % ("yes" if in_order else "NO"))
    print("rounding 4 decimals   : %s"
          % ("yes" if not bad_round else "NO %s" % bad_round[:5]))
    print("entries in file       : %d (station keys %d + kept extras %d)"
          % (len(out), len(station_names) - len(missing), len(extra_keys)))
    print("file size             : %d bytes (%.1f KB)  (< 120 KB)"
          % (size, size / 1024.0))
    if missing:
        print("UNRESOLVED            : %d %s" % (len(missing), ", ".join(missing)))
    else:
        print("UNRESOLVED            : 0")

    print("md5                   : %s" % md5(COORDS_PATH))

    topology_report(repaired, coords, station_names, trains, ANCHORS,
                    repair_passes, before_repair, adj)

    # Informational only: never affects the exit status.
    route_sanity_report(trains, coords)

    ok = (not missing and not dupes and not bad_round and in_order
          and max_seg < SEG_MAX and max_from_anchor <= MAX_EXTRAP
          and len(fallback) < 30 and size < 120 * 1024
          and fixed and anchor_shift < 1e-6)
    print("checks                : %s" % ("PASS" if ok else "FAIL"))
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
