#!/usr/bin/env python3
"""Build real-railway geometry for Konduktor, **one leg per station pair**.

The output is `Packages/Core/Sources/Core/Resources/rail_legs.json`:

    {"v":1,"precision":5,"legs":{"Балаково|Вольск-2":"<polyline>", ...}}

A leg is stored once under its two station names joined by `|` and ordered
alphabetically; `Core.RailLegStore` reverses it when the train runs the other
way, so the bundle carries each pair exactly once.

Pipeline (offline: reads the cached Overpass extract):

1. `way[railway=rail]` extract for the Saratov/Volgograd/Tambov/Penza/Samara
   bbox, cached at `Tools/rail_geometry/saratov-rail.json`. Sidings
   (`service=*`), industrial track and abandoned/disused/razed ways are
   dropped before the graph is built.
2. Every station of every trip in `schedules.json` resolves through
   `station_coords.json` with the same folded + suffix-tolerant lookup as
   `Core.RouteGeometry` (the table is town-level and up to ~18 km off for a few
   stops, hence the two-tier snap below).
3. Two-tier snapping, straight to the nearest rail node:
   - tier 1: nearest node ≤ 8 km is accepted as-is;
   - tier 2: otherwise nearest node ≤ 30 km, accepted only when the routed
     detour to at least one neighbouring station stays below 2.5× the
     straight distance. A tier-2 station that fails every neighbour is
     dropped again, and the pass repeats until nothing changes.
4. Every unique adjacent pair is routed once with Dijkstra over the node
   graph (one search per distinct origin node, all its partners as targets).
5. Each leg is simplified (Douglas–Peucker, 60 m) and encoded as a
   precision-5 Google polyline, byte-identical to `Core.PolylineCodec`.
   If the bundle exceeds the 1.5 MiB budget the legs are re-simplified at
   90 m.

Stdlib only. Pairs with a station outside the cached bbox are not stored.

    python3 Tools/fetch_rail_geometry.py              # build + report
    python3 Tools/fetch_rail_geometry.py --refetch    # re-download extract

Data © OpenStreetMap contributors (ODbL).
"""

from __future__ import annotations

import argparse
import heapq
import json
import math
import os
import re
import sys
import time
import urllib.parse
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
RESOURCES = os.path.normpath(os.path.join(HERE, "..", "Packages", "Core", "Sources", "Core", "Resources"))
CACHE = os.path.join(HERE, "rail_geometry")
RAW = os.path.join(CACHE, "saratov-rail.json")
META = os.path.join(CACHE, "saratov-rail.meta.json")
SCHEDULES = os.path.join(RESOURCES, "schedules.json")
COORDS = os.path.join(RESOURCES, "station_coords.json")
OUT = os.path.join(RESOURCES, "rail_legs.json")
REPORT = os.path.join(HERE, "rail_geometry_report.md")

BBOX_DEFAULT = (49.5, 36.5, 53.6, 49.5)  # south, west, north, east
OVERPASS_ENDPOINT = "https://overpass.openstreetmap.fr/api/interpreter"
USER_AGENT = "konduktor-rail-geometry/2.0 (per-pair legs; OSM Overpass)"
EARTH_R = 6371008.8

SNAP_TIER1_M = 8000.0     # straight acceptance radius
SNAP_TIER2_M = 30000.0    # widened radius, validated by detour ratio
TIER2_MAX_RATIO = 2.5     # acceptance of a tier-2 snap
MAX_RATIO = 4.0           # sanity guard for every stored leg
ANCHOR_SPUR_M = 2000.0    # station marker is joined when the snap is this close
MIN_STRAIGHT_M = 1000.0   # degenerate pairs are left to the schematic line
TOLERANCE_M = 60.0
TOLERANCE_FALLBACK_M = 90.0
BUDGET_BYTES = 1536 * 1024

DROP_RAILWAY = {"abandoned", "disused", "razed", "construction", "proposed", "platform"}


# ---------------------------------------------------------------- geometry ---

def haversine_m(a, b):
    lat1, lon1 = math.radians(a[0]), math.radians(a[1])
    lat2, lon2 = math.radians(b[0]), math.radians(b[1])
    h = (math.sin((lat2 - lat1) / 2) ** 2
         + math.cos(lat1) * math.cos(lat2) * math.sin((lon2 - lon1) / 2) ** 2)
    return 2 * EARTH_R * math.asin(math.sqrt(min(1.0, max(0.0, h))))


def path_km(points):
    return sum(haversine_m(points[i], points[i + 1]) for i in range(len(points) - 1)) / 1000.0


def _segment_distance_m(p, a, b):
    """Metres from p to the chord a→b, on an equirectangular plane at p."""
    ky = 111320.0
    kx = 111320.0 * max(1e-6, math.cos(math.radians(p[0])))
    px, py = p[1] * kx, p[0] * ky
    ax, ay = a[1] * kx, a[0] * ky
    bx, by = b[1] * kx, b[0] * ky
    dx, dy = bx - ax, by - ay
    den = dx * dx + dy * dy
    t = 0.0 if den < 1e-9 else max(0.0, min(1.0, ((px - ax) * dx + (py - ay) * dy) / den))
    return math.hypot(px - (ax + t * dx), py - (ay + t * dy))


def douglas_peucker(points, tolerance_m):
    """Same contract as `Core.RouteGeometry.simplify` (keeps both endpoints)."""
    if len(points) < 3:
        return list(points)
    keep = [False] * len(points)
    keep[0] = keep[-1] = True
    stack = [(0, len(points) - 1)]
    while stack:
        start, end = stack.pop()
        if end - start < 2:
            continue
        worst, index = 0.0, -1
        for k in range(start + 1, end):
            distance = _segment_distance_m(points[k], points[start], points[end])
            if distance > worst:
                worst, index = distance, k
        if worst > tolerance_m:
            keep[index] = True
            stack.append((start, index))
            stack.append((index, end))
    return [point for point, kept in zip(points, keep) if kept]


# ------------------------------------------------------- polyline (prec 5) ---

def encode_polyline(points, precision=5):
    factor = 10 ** precision
    out, last_lat, last_lon = [], 0, 0
    for lat, lon in points:
        ilat, ilon = int(round(lat * factor)), int(round(lon * factor))
        for delta in (ilat - last_lat, ilon - last_lon):
            value = ~(delta << 1) if delta < 0 else (delta << 1)
            while value >= 0x20:
                out.append(chr((0x20 | (value & 0x1F)) + 63))
                value >>= 5
            out.append(chr(value + 63))
        last_lat, last_lon = ilat, ilon
    return "".join(out)


def decode_polyline(text, precision=5):
    factor = 10 ** precision
    points, index, lat, lon = [], 0, 0, 0
    size = len(text)
    while index < size:
        for which in (0, 1):
            shift, result = 0, 0
            while True:
                if index >= size:
                    return points
                byte = ord(text[index]) - 63
                index += 1
                if byte < 0:
                    return points
                result |= (byte & 0x1F) << shift
                shift += 5
                if byte < 0x20:
                    break
            delta = ~(result >> 1) if result & 1 else (result >> 1)
            if which == 0:
                lat += delta
            else:
                lon += delta
        points.append((lat / factor, lon / factor))
    return points


# ------------------------------------------------------- station catalogue ---

def fold(text):
    return " ".join(str(text).strip().lower().replace("ё", "е").split())


def loose_candidates(key):
    parts = [part for part in key.split("-") if part]
    out, trimmed = [], list(parts)
    while len(trimmed) > 1:
        trimmed = trimmed[:-1]
        candidate = "-".join(trimmed)
        if candidate and candidate != key and candidate not in out:
            out.append(candidate)
    if parts and parts[0] != key and parts[0] not in out:
        out.append(parts[0])
    return out


class StationCatalog:
    """`station_coords.json` with the same lookup as `Core.RouteGeometry`."""

    def __init__(self, path):
        with open(path, encoding="utf-8") as handle:
            raw = json.load(handle)
        self.index, self.loose = {}, {}
        for name, pair in raw.items():
            if not isinstance(pair, list) or len(pair) != 2:
                continue
            try:
                point = (float(pair[0]), float(pair[1]))
            except (TypeError, ValueError):
                continue
            key = fold(name)
            if key:
                self.index[key] = point
        for key in sorted(self.index):
            for candidate in loose_candidates(key):
                self.loose.setdefault(candidate, self.index[key])
        self.raw = raw

    def point(self, name):
        key = fold(name)
        if not key:
            return None
        if key in self.index:
            return self.index[key]
        if key in self.loose:
            return self.loose[key]
        for candidate in loose_candidates(key):
            if candidate in self.loose:
                return self.loose[candidate]
        return None


# ----------------------------------------------------------------- extract ---

def bbox_from_meta():
    try:
        with open(META, encoding="utf-8") as handle:
            meta = json.load(handle)
    except (OSError, ValueError):
        return BBOX_DEFAULT, ""
    match = re.search(r"\(([-\d.]+),([-\d.]+),([-\d.]+),([-\d.]+)\)", meta.get("query", ""))
    if not match:
        return BBOX_DEFAULT, meta.get("endpoint", "")
    return tuple(float(value) for value in match.groups()), meta.get("endpoint", "")


def fetch_extract(bbox, verbose=True):
    south, west, north, east = bbox
    query = (f"[out:json][timeout:180];way[railway=rail]"
             f"({south},{west},{north},{east});out geom;")
    body = urllib.parse.urlencode({"data": query}).encode("utf-8")
    request = urllib.request.Request(
        OVERPASS_ENDPOINT, data=body,
        headers={"User-Agent": USER_AGENT, "Accept": "application/json",
                 "Content-Type": "application/x-www-form-urlencoded"})
    started = time.time()
    with urllib.request.urlopen(request, timeout=300) as response:
        payload = response.read()
    if not payload.lstrip().startswith(b"{"):
        raise SystemExit(f"Overpass answered non-JSON ({payload[:80]!r})")
    os.makedirs(CACHE, exist_ok=True)
    with open(RAW + ".tmp", "wb") as handle:
        handle.write(payload)
    os.replace(RAW + ".tmp", RAW)
    with open(META, "w", encoding="utf-8") as handle:
        json.dump({"endpoint": OVERPASS_ENDPOINT, "query": query, "bytes": len(payload),
                   "seconds": round(time.time() - started, 2),
                   "fetched": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())},
                  handle, ensure_ascii=False, indent=2)
    if verbose:
        print(f"fetched {len(payload)} B in {time.time() - started:.1f}s")
    return RAW


# ------------------------------------------------------------------- graph ---

class Graph:
    def __init__(self, ways_total, ways_used, nodes, adjacency):
        self.ways_total = ways_total
        self.ways_used = ways_used
        self.nodes = nodes            # node id -> (lat, lon)
        self.adjacency = adjacency    # node id -> [(node id, metres)]
        self._index = {}
        self._cell = 0.05
        for node_id, (lat, lon) in nodes.items():
            self._index.setdefault((int(math.floor(lat / self._cell)),
                                    int(math.floor(lon / self._cell))), []).append(node_id)

    def nearest(self, point, radius_m):
        """Nearest node to `point` within `radius_m`, or (None, inf)."""
        lat, lon = point
        cell = self._cell
        lat_cells = int(math.ceil(radius_m / (cell * 111320.0))) + 1
        lon_cells = int(math.ceil(radius_m / (cell * 111320.0 * max(0.1, math.cos(math.radians(lat)))))) + 1
        centre_lat = int(math.floor(lat / cell))
        centre_lon = int(math.floor(lon / cell))
        best_id, best = None, radius_m
        for dy in range(-lat_cells, lat_cells + 1):
            row = centre_lat + dy
            for dx in range(-lon_cells, lon_cells + 1):
                for node_id in self._index.get((row, centre_lon + dx), ()):
                    distance = haversine_m(point, self.nodes[node_id])
                    if distance < best:
                        best_id, best = node_id, distance
        return best_id, best


def load_graph(path):
    with open(path, encoding="utf-8") as handle:
        payload = json.load(handle)
    elements = payload.get("elements", [])
    ways = [element for element in elements if element.get("type") == "way"]
    nodes, adjacency, used = {}, {}, 0
    for way in ways:
        tags = way.get("tags") or {}
        if tags.get("service") or tags.get("usage") == "industrial":
            continue
        if tags.get("railway") in DROP_RAILWAY:
            continue
        geometry, refs = way.get("geometry") or [], way.get("nodes") or []
        if len(geometry) != len(refs) or len(refs) < 2:
            continue
        used += 1
        for node_id, point in zip(refs, geometry):
            nodes.setdefault(node_id, (point["lat"], point["lon"]))
        for a, b in zip(refs, refs[1:]):
            if a == b:
                continue
            weight = haversine_m(nodes[a], nodes[b])
            if weight <= 0.5:
                continue
            adjacency.setdefault(a, []).append((b, weight))
            adjacency.setdefault(b, []).append((a, weight))
    return Graph(len(ways), used, nodes, adjacency)


def dijkstra(adjacency, start, targets):
    """Shortest distances and predecessors from `start`, stopping early."""
    distances = {start: 0.0}
    previous = {}
    queue = [(0.0, start)]
    left = set(targets)
    left.discard(start)
    while queue and left:
        distance, node = heapq.heappop(queue)
        if distance > distances.get(node, math.inf):
            continue
        left.discard(node)
        for neighbour, weight in adjacency.get(node, ()):
            candidate = distance + weight
            if candidate < distances.get(neighbour, math.inf):
                distances[neighbour] = candidate
                previous[neighbour] = node
                heapq.heappush(queue, (candidate, neighbour))
    return distances, previous


def reconstruct(previous, start, goal):
    if goal == start:
        return [start]
    if goal not in previous:
        return None
    path = [goal]
    while path[-1] != start:
        path.append(previous[path[-1]])
    path.reverse()
    return path


# ------------------------------------------------------------------ routing ---

def load_pairs(path):
    with open(path, encoding="utf-8") as handle:
        payload = json.load(handle)
    seen, pairs = set(), []
    for train in payload["trains"]:
        names = [stop["n"] for stop in train["s"]]
        for a, b in zip(names, names[1:]):
            key = (a, b) if a <= b else (b, a)
            if key in seen:
                continue
            seen.add(key)
            pairs.append(key)
    return pairs


def inside(bbox, point):
    south, west, north, east = bbox
    return south <= point[0] <= north and west <= point[1] <= east


def snap_stations(graph, catalog, names, verbose=True):
    """Two-tier snap; tier-2 nodes are tentative until validated by routing."""
    points, snaps, tier2 = {}, {}, []
    for name in names:
        value = catalog.point(name)
        if value is None:
            continue
        points[name] = value
        node, distance = graph.nearest(value, SNAP_TIER1_M)
        if node is not None:
            snaps[name] = {"node": node, "distance_m": distance, "tier": 1}
            continue
        node, distance = graph.nearest(value, SNAP_TIER2_M)
        if node is not None:
            snaps[name] = {"node": node, "distance_m": distance, "tier": 2}
            tier2.append(name)
    if verbose:
        tier1 = sum(1 for snap in snaps.values() if snap["tier"] == 1)
        print(f"snap: {len(snaps)}/{len(names)} stations "
              f"(tier1 {tier1}, tier2 tentative {len(tier2)})")
    return points, snaps, tier2


def anchors_for(points, snaps, nodes):
    """Station marker joined to the track when it is close, node otherwise."""
    anchors = {}
    for name, snap in snaps.items():
        if snap["distance_m"] <= ANCHOR_SPUR_M:
            anchors[name] = points[name]
        else:
            anchors[name] = nodes[snap["node"]]
    return anchors


def route_pairs(graph, pairs, snaps, points, anchors):
    """Route every pair with both ends snapped; one Dijkstra per origin node.

    The detour ratio is measured against the straight distance between the two
    station markers (`station_coords.json`), not between the snapped nodes.
    """
    by_origin = {}
    for a, b in pairs:
        if a in snaps and b in snaps:
            by_origin.setdefault(snaps[a]["node"], []).append((a, b))

    results = {}
    for origin, group in by_origin.items():
        targets = {snaps[b]["node"] for _, b in group}
        _, previous = dijkstra(graph.adjacency, origin, targets)
        for a, b in group:
            goal = snaps[b]["node"]
            node_path = reconstruct(previous, origin, goal)
            if not node_path:
                results[(a, b)] = {"status": "no path in graph"}
                continue
            if origin == goal:
                results[(a, b)] = {"status": "same rail node"}
                continue
            inner = [graph.nodes[node] for node in node_path]
            path = [anchors[a]] + inner + [anchors[b]]
            deduped = [path[0]]
            for point in path[1:]:
                if point != deduped[-1]:
                    deduped.append(point)
            straight = haversine_m(points[a], points[b])
            kilometres = path_km(deduped)
            ratio = kilometres * 1000.0 / straight if straight > 0 else math.inf
            results[(a, b)] = {
                "status": "ok",
                "path": deduped,
                "routed_km": kilometres,
                "straight_km": straight / 1000.0,
                "ratio": ratio,
            }
    return results


def settle_tier2(pairs, snaps, tier2, route, verbose=True):
    """Drop tier-2 snaps that no neighbouring pair can justify (ratio < 2.5).

    Iterates until the set of tentative snaps is stable (only drops, so it
    terminates), then routes once more so the returned results match the
    final snapping.
    """
    rejected = []
    for attempt in range(1, 11):
        results = route()
        dropped = []
        for name in tier2:
            if name not in snaps:
                continue
            justified = False
            for pair in pairs:
                if name not in pair:
                    continue
                result = results.get(pair)
                if result and result["status"] == "ok" and result["ratio"] < TIER2_MAX_RATIO:
                    justified = True
                    break
            if not justified:
                dropped.append(name)
        if not dropped:
            break
        for name in dropped:
            snaps.pop(name, None)
        rejected.extend(dropped)
        tier2 = [name for name in tier2 if name in snaps]
        if verbose:
            print(f"tier2 pass {attempt}: dropped {len(dropped)} snap(s)")
    return route(), sorted(rejected)


# ------------------------------------------------------------------ assemble ---

def build_legs(pairs, results, snaps, points, bbox, rejected=()):
    """Canonical (alphabetical) pair → path, plus the skip reasons."""
    legs, skipped = {}, {}
    tier2_used = 0
    rejected = set(rejected)
    for a, b in pairs:  # already alphabetical
        key = f"{a}|{b}"
        if a not in points or b not in points:
            skipped[key] = "no coordinates"
            continue
        if not inside(bbox, points[a]) or not inside(bbox, points[b]):
            skipped[key] = "station outside bbox"
            continue
        straight = haversine_m(points[a], points[b])
        if straight < MIN_STRAIGHT_M:
            skipped[key] = "stations closer than 1 km"
            continue
        if a not in snaps or b not in snaps:
            missing = a if a not in snaps else b
            skipped[key] = (f"tier-2 snap rejected: {missing}" if missing in rejected
                            else "no rail node within 30 km")
            continue
        result = results.get((a, b))
        if not result:
            skipped[key] = "no rail node within 30 km"
            continue
        if result["status"] != "ok":
            skipped[key] = result["status"]
            continue
        if any(snaps[name]["tier"] == 2 and result["ratio"] >= TIER2_MAX_RATIO
               for name in (a, b)):
            skipped[key] = f"tier-2 detour x{result['ratio']:.2f} >= {TIER2_MAX_RATIO}"
            continue
        if result["ratio"] > MAX_RATIO:
            skipped[key] = f"detour x{result['ratio']:.2f} > {MAX_RATIO}"
            continue
        legs[key] = result["path"]
        if snaps[a]["tier"] == 2 or snaps[b]["tier"] == 2:
            tier2_used += 1
    return legs, skipped, tier2_used


def encode_legs(legs, tolerance_m):
    encoded = {}
    vertices = 0
    for key, points in legs.items():
        simplified = douglas_peucker(points, tolerance_m)
        vertices += len(simplified)
        encoded[key] = encode_polyline(simplified)
    return encoded, vertices


def write_bundle(encoded):
    payload = {"v": 1, "precision": 5, "legs": encoded}
    data = json.dumps(payload, ensure_ascii=False, separators=(",", ":"))
    with open(OUT, "w", encoding="utf-8") as handle:
        handle.write(data)
    return len(data.encode("utf-8"))


# -------------------------------------------------------------------- report ---

def train_legs(payload, number):
    for train in payload["trains"]:
        if train["n"] == number:
            names = [stop["n"] for stop in train["s"]]
            return names, list(zip(names, names[1:]))
    return None, []


def reason_category(reason):
    """Fold the per-value reasons into one report row per cause."""
    if reason.startswith("detour x"):
        return f"routed detour > {MAX_RATIO:g}x"
    if reason.startswith("tier-2 detour"):
        return f"tier-2 detour >= {TIER2_MAX_RATIO:g}x"
    if reason.startswith("tier-2 snap rejected"):
        return f"tier-2 snap rejected (no neighbour < {TIER2_MAX_RATIO:g}x)"
    return reason


def render_report(context):
    lines = ["# Real railway geometry — per-pair legs", ""]
    lines.append(f"generated: {time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime())}")
    lines.append("")
    lines.append(f"bbox: S{context['bbox'][0]} W{context['bbox'][1]} "
                 f"N{context['bbox'][2]} E{context['bbox'][3]}")
    lines.append(f"source: {context['source'] or OVERPASS_ENDPOINT}")
    lines.append(f"extract: {context['extract_mb']:.1f} MB, "
                 f"ways {context['ways_total']} (used {context['ways_used']}), "
                 f"nodes {context['nodes']}, edges {context['edges']}")
    lines.append("")
    lines.append("## Snapping")
    lines.append(f"- stations named in schedules.json: {context['stations']}")
    lines.append(f"- snapped tier 1 (<= 8 km): {context['tier1']}")
    lines.append(f"- snapped tier 2 (<= 30 km, detour < 2.5x): {context['tier2']}")
    lines.append(f"- tier-2 snaps rejected after routing: {context['tier2_rejected']}")
    if context["rejected"]:
        lines.append(f"  - {', '.join(context['rejected'])}")
    lines.append(f"- unsnapped: {context['unsnapped']}")
    lines.append("")
    lines.append("## Legs")
    lines.append(f"- unique station pairs in schedules.json: {context['pairs_total']}")
    lines.append(f"- included in bundle: {context['legs']} "
                 f"({context['tier2_legs']} with a tier-2 endpoint)")
    lines.append(f"- skipped: {context['skipped_total']}")
    for reason, count in context["skipped_reasons"]:
        lines.append(f"  - {reason}: {count}")
    lines.append("")
    lines.append(f"## File")
    lines.append(f"- {os.path.relpath(OUT, os.path.dirname(HERE))}: "
                 f"{context['bytes'] / 1024:.0f} KB "
                 f"({context['bytes']} B), {context['vertices']} points, "
                 f"tolerance {context['tolerance']:.0f} m")
    lines.append(f"- budget {context['budget'] / 1024:.0f} KB: "
                 f"{'ok' if context['bytes'] <= context['budget'] else 'OVER'}")
    if context["fallback"]:
        lines.append(f"- re-simplified at {context['tolerance']:.0f} m "
                     f"(first pass at {TOLERANCE_M:.0f} m exceeded the budget)")
    lines.append("")
    lines.append("## Worst detour ratios")
    for key, ratio, routed, straight in context["worst"]:
        lines.append(f"- {key.replace('|', ' → ')}: x{ratio:.3f} "
                     f"({routed:.1f} vs {straight:.1f} km)")
    lines.append("")
    lines.append(f"## {context['train']} coverage")
    lines.append(f"{context['train_present']}/{context['train_total']} legs present"
                 f"{'' if context['train_present'] == context['train_total'] else ' — not complete end-to-end'}")
    if context["train_outside"]:
        inside = context["train_total"] - context["train_outside"]
        lines.append(f"({context['train_outside']} leg(s) fall outside the cached bbox; "
                     f"{context['train_present']}/{inside} in-bbox legs present)")
    for a, b, reason in context["train_missing"]:
        lines.append(f"  - missing {a}→{b}: {reason}")
    lines.append("")
    return "\n".join(lines)


# ---------------------------------------------------------------------- main ---

def main(argv=None):
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--tolerance-m", type=float, default=TOLERANCE_M)
    parser.add_argument("--fallback-tolerance-m", type=float, default=TOLERANCE_FALLBACK_M)
    parser.add_argument("--budget-bytes", type=int, default=BUDGET_BYTES)
    parser.add_argument("--train", default="047Ж")
    parser.add_argument("--out", default=OUT)
    parser.add_argument("--report", default=REPORT)
    parser.add_argument("--refetch", action="store_true")
    parser.add_argument("--quiet", action="store_true")
    args = parser.parse_args(argv)

    started = time.time()
    verbose = not args.quiet
    bbox, source = bbox_from_meta()

    if args.refetch or not os.path.exists(RAW):
        fetch_extract(bbox, verbose=verbose)
    if not os.path.exists(RAW):
        raise SystemExit(f"no cached extract at {RAW} and the download failed")

    graph = load_graph(RAW)
    edges = sum(len(neighbours) for neighbours in graph.adjacency.values()) // 2
    if verbose:
        print(f"graph: {graph.ways_used}/{graph.ways_total} ways, "
              f"{len(graph.nodes)} nodes, {edges} edges")

    catalog = StationCatalog(COORDS)
    pairs = load_pairs(SCHEDULES)
    with open(SCHEDULES, encoding="utf-8") as handle:
        schedules = json.load(handle)

    names = sorted({name for pair in pairs for name in pair})
    points, snaps, tier2 = snap_stations(graph, catalog, names, verbose=verbose)
    anchors = anchors_for(points, snaps, graph.nodes)

    route = lambda: route_pairs(graph, pairs, snaps, points, anchors)
    results, rejected = settle_tier2(pairs, snaps, tier2, route, verbose=verbose)

    legs, skipped, tier2_legs = build_legs(pairs, results, snaps, points, bbox, rejected)
    if verbose:
        print(f"legs: {len(legs)}/{len(pairs)} pairs routed, {len(skipped)} skipped")

    tolerance = args.tolerance_m
    encoded, vertices = encode_legs(legs, tolerance)
    size = write_bundle(encoded)
    fallback = False
    if size > args.budget_bytes:
        fallback = True
        tolerance = args.fallback_tolerance_m
        encoded, vertices = encode_legs(legs, tolerance)
        size = write_bundle(encoded)
    if verbose:
        print(f"bundle: {size} B, {len(encoded)} legs, {vertices} points, "
              f"tolerance {tolerance:.0f} m")

    # 047Ж coverage (legs of that train present in the bundle).
    train_names, train_pairs = train_legs(schedules, args.train)
    train_missing, train_present, train_outside = [], 0, 0
    for a, b in train_pairs:
        key = f"{min(a, b)}|{max(a, b)}"
        if key in legs:
            train_present += 1
        else:
            reason = skipped.get(key, "no rail path")
            if reason == "station outside bbox":
                train_outside += 1
            train_missing.append((a, b, reason))

    ratios = []
    for (a, b), result in results.items():
        if result["status"] != "ok":
            continue
        key = f"{min(a, b)}|{max(a, b)}"
        if key not in legs:
            continue
        ratios.append((f"{key}", result["ratio"], result["routed_km"], result["straight_km"]))
    ratios.sort(key=lambda item: item[1], reverse=True)

    reasons = {}
    for reason in skipped.values():
        category = reason_category(reason)
        reasons[category] = reasons.get(category, 0) + 1
    reason_rows = sorted(reasons.items(), key=lambda item: (-item[1], item[0]))

    context = {
        "bbox": bbox,
        "source": source,
        "extract_mb": os.path.getsize(RAW) / (1024 * 1024),
        "ways_total": graph.ways_total,
        "ways_used": graph.ways_used,
        "nodes": len(graph.nodes),
        "edges": edges,
        "stations": len(names),
        "tier1": sum(1 for snap in snaps.values() if snap["tier"] == 1),
        "tier2": sum(1 for snap in snaps.values() if snap["tier"] == 2),
        "tier2_rejected": len(rejected),
        "rejected": rejected,
        "unsnapped": len(names) - len(snaps),
        "pairs_total": len(pairs),
        "legs": len(legs),
        "tier2_legs": tier2_legs,
        "skipped_total": len(skipped),
        "skipped_reasons": reason_rows,
        "bytes": size,
        "budget": args.budget_bytes,
        "vertices": vertices,
        "tolerance": tolerance,
        "fallback": fallback,
        "worst": ratios[:5],
        "train": args.train,
        "train_present": train_present,
        "train_total": len(train_pairs),
        "train_outside": train_outside,
        "train_missing": train_missing,
    }
    report = render_report(context)
    with open(args.report, "w", encoding="utf-8") as handle:
        handle.write(report)

    if verbose:
        print(report)
        print(f"done in {time.time() - started:.1f}s")
    return 0


if __name__ == "__main__":
    sys.exit(main())
