#!/usr/bin/env python3
"""Overpass prototype: real railway geometry for a chain of stations.

Pipeline (one chain = an ordered stop list):

1. re-anchor the stops on OSM `railway=station|halt` nodes of the same name
   (one node-only query over the chain bbox). `station_coords.json` is
   town-level for small stops and up to 32 km wrong for a few, which would put
   the corridor in the wrong place;
2. fetch `way["railway"="rail"]` once per chain as a union of small bbox tiles
   (~50 km of the chord each, 8 km buffer) — small per-tile indexes, one HTTP
   request;
3. build a node graph, snap each stop to the nearest rail node, route every
   consecutive pair with Dijkstra, escalate failed legs once with a 16 km
   corridor;
4. simplify each leg (Douglas–Peucker 20 m) and encode a precision-5 Google
   polyline — byte-identical to `Core.PolylineCodec` (verified against the
   existing `bundled_geometry.json` value).

Stdlib only. Overpass data © OpenStreetMap contributors (ODbL).

    python3 Tools/fetch_rail_geometry_overpass_spike.py --train 047Ж \\
        --from Балаково --to Саратов-1 --out /tmp/c1.json
"""

from __future__ import annotations

import argparse
import hashlib
import heapq
import json
import math
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
RESOURCES = os.path.join(HERE, "..", "Packages", "Core", "Sources", "Core", "Resources")
USER_AGENT = "konduktor-rail-geometry-spike/0.1"

# overpass-api.de answers 502/429 "at capacity" under load; the French mirror
# carries the same planet extract and answered in ~2 s during this spike.
ENDPOINTS = ["https://overpass-api.de/api/interpreter",
             "https://overpass.openstreetmap.fr/api/interpreter"]
R_EARTH = 6371008.8


# --- geometry ---------------------------------------------------------------

def haversine_m(a, b):
    lat1, lon1 = math.radians(a[0]), math.radians(a[1])
    lat2, lon2 = math.radians(b[0]), math.radians(b[1])
    h = (math.sin((lat2 - lat1) / 2) ** 2
         + math.cos(lat1) * math.cos(lat2) * math.sin((lon2 - lon1) / 2) ** 2)
    return 2 * R_EARTH * math.asin(math.sqrt(min(1.0, max(0.0, h))))


def local_xy(point, origin):
    return ((point[1] - origin[1]) * 111320.0 * max(1e-6, math.cos(math.radians(origin[0]))),
            (point[0] - origin[0]) * 111320.0)


def ndist_m(point, a, b):
    ax, ay = local_xy(a, point)
    bx, by = local_xy(b, point)
    dx, dy = bx - ax, by - ay
    denom = dx * dx + dy * dy
    if denom < 1e-9:
        return math.hypot(ax, ay)
    t = min(1.0, max(0.0, -(ax * dx + ay * dy) / denom))
    return math.hypot(ax + dx * t, ay + dy * t)


def lerp(a, b, f):
    return (a[0] + (b[0] - a[0]) * f, a[1] + (b[1] - a[1]) * f)


def path_length_m(points):
    return sum(haversine_m(points[i], points[i + 1]) for i in range(len(points) - 1))


# --- polyline codec (Core.PolylineCodec) ------------------------------------

def _enc_value(value):
    v = ~(value << 1) if value < 0 else (value << 1)
    out = []
    while v >= 0x20:
        out.append(chr((0x20 | (v & 0x1F)) + 63))
        v >>= 5
    out.append(chr(v + 63))
    return "".join(out)


def encode_polyline(points, precision=5):
    factor = 10 ** precision
    last_lat = last_lon = 0
    out = []
    for lat, lon in points:
        ilat, ilon = int(round(lat * factor)), int(round(lon * factor))
        out.append(_enc_value(ilat - last_lat))
        out.append(_enc_value(ilon - last_lon))
        last_lat, last_lon = ilat, ilon
    return "".join(out)


def decode_polyline(text, precision=5):
    factor = 10 ** precision
    data = text.encode("utf-8")
    index, lat, lon, points = 0, 0, 0, []

    def read(i):
        result = shift = 0
        while True:
            if i >= len(data):
                return None, i
            byte = data[i] - 63
            i += 1
            if byte < 0:
                return None, i
            result |= (byte & 0x1F) << shift
            shift += 5
            if byte < 0x20:
                break
            if shift > 60:
                return None, i
        return (~(result >> 1) if result & 1 else result >> 1), i

    while index < len(data):
        dlat, index = read(index)
        dlon, index = read(index)
        if dlat is None or dlon is None:
            break
        lat, lon = lat + dlat, lon + dlon
        points.append((lat / factor, lon / factor))
    return points


def simplify(points, tolerance_m=20.0):
    if len(points) <= 2:
        return list(points)
    keep = [False] * len(points)
    keep[0] = keep[-1] = True
    stack = [(0, len(points) - 1)]
    while stack:
        start, end = stack.pop()
        if end <= start + 1:
            continue
        furthest, best = start, 0.0
        for index in range(start + 1, end):
            distance = ndist_m(points[index], points[start], points[end])
            if distance > best:
                best, furthest = distance, index
        if best > tolerance_m:
            keep[furthest] = True
            stack += [(start, furthest), (furthest, end)]
    return [point for point, kept in zip(points, keep) if kept]


# --- station names ----------------------------------------------------------

def fold(text):
    return " ".join(str(text).strip().lower().replace("ё", "е").split())


def loose_candidates(key):
    parts = [p for p in key.split("-") if p]
    out, trimmed = [], list(parts)
    while len(trimmed) > 1:
        trimmed = trimmed[:-1]
        candidate = "-".join(trimmed)
        if candidate != key and candidate and candidate not in out:
            out.append(candidate)
    if parts and parts[0] != key and parts[0] not in out:
        out.append(parts[0])
    return out


class Catalog:
    def __init__(self, path):
        raw = json.load(open(path, encoding="utf-8"))
        self.index, self.loose = {}, {}
        for name, pair in raw.items():
            if not isinstance(pair, list) or len(pair) != 2:
                continue
            key = fold(name)
            if key:
                self.index[key] = (float(pair[0]), float(pair[1]))
        for key in sorted(self.index):
            for candidate in loose_candidates(key):
                self.loose.setdefault(candidate, self.index[key])

    def point(self, name):
        key = fold(name)
        if key in self.index:
            return self.index[key]
        if key in self.loose:
            return self.loose[key]
        for candidate in loose_candidates(key):
            if candidate in self.loose:
                return self.loose[candidate]
        return None


# --- Overpass ---------------------------------------------------------------

class OverpassError(RuntimeError):
    def __init__(self, message, status=None, retry_after=None):
        super().__init__(message)
        self.status, self.retry_after = status, retry_after


class Overpass:
    def __init__(self, cache_dir=None, max_attempts=3, timeout=180,
                 cooldown=45.0, endpoints=None, verbose=True):
        self.cache_dir, self.max_attempts = cache_dir, max_attempts
        self.timeout, self.cooldown = timeout, cooldown
        self.endpoints, self.verbose = list(endpoints or ENDPOINTS), verbose
        self.requests = self.bytes_fetched = self.cache_hits = 0
        self.statuses = []
        if cache_dir:
            os.makedirs(cache_dir, exist_ok=True)

    def _fetch(self, query, endpoint):
        body = urllib.parse.urlencode({"data": query}).encode("utf-8")
        request = urllib.request.Request(endpoint, data=body,
                                         headers={"User-Agent": USER_AGENT})
        try:
            with urllib.request.urlopen(request, timeout=self.timeout) as response:
                return response.read()
        except urllib.error.HTTPError as error:
            raise OverpassError(f"HTTP {error.code}", error.code,
                                error.headers.get("Retry-After") if error.headers else None)

    def query(self, query, cache_key=None):
        path = None
        if self.cache_dir and cache_key:
            digest = hashlib.sha1(cache_key.encode("utf-8")).hexdigest()[:20]
            path = os.path.join(self.cache_dir, digest + ".json")
            if os.path.exists(path):
                self.cache_hits += 1
                if self.verbose:
                    print(f"    cache hit {digest}.json", flush=True)
                return json.load(open(path, encoding="utf-8"))

        last = None
        for attempt in range(1, self.max_attempts + 1):
            endpoint = self.endpoints[(attempt - 1) % len(self.endpoints)]
            started = time.time()
            try:
                payload = self._fetch(query, endpoint)
            except OverpassError as error:
                last = error
                self.statuses.append(error.status)
                if self.verbose:
                    print(f"    [{endpoint.split('/')[2]}] {error}", flush=True)
                if attempt < self.max_attempts:
                    delay = error.retry_after or min(300.0, self.cooldown * 2 ** (attempt - 1))
                    try:
                        delay = float(delay)
                    except (TypeError, ValueError):
                        delay = self.cooldown
                    time.sleep(delay)
                continue
            except Exception as error:
                last = error
                if self.verbose:
                    print(f"    [{endpoint.split('/')[2]}] {type(error).__name__}: {error}", flush=True)
                time.sleep(5)
                continue
            self.requests += 1
            self.bytes_fetched += len(payload)
            if self.verbose:
                print(f"    [{endpoint.split('/')[2]}] {len(payload)} B in {time.time() - started:.1f}s",
                      flush=True)
            parsed = json.loads(payload)
            if path:
                json.dump(parsed, open(path, "w", encoding="utf-8"))
            return parsed
        raise OverpassError(f"all attempts failed: {last}", getattr(last, "status", None))


# --- corridor ---------------------------------------------------------------

def corridor_tiles(a, b, buffer_m, chunk_km=50.0, grid=0.02):
    chunks = max(1, int(math.ceil(haversine_m(a, b) / 1000.0 / chunk_km)))
    lat_pad = buffer_m / 111320.0
    tiles = []
    for index in range(chunks):
        start, end = lerp(a, b, index / chunks), lerp(a, b, (index + 1) / chunks)
        lon_pad = buffer_m / (111320.0 * max(0.2, math.cos(math.radians(start[0]))))
        tile = (math.floor((min(start[0], end[0]) - lat_pad) / grid) * grid,
                math.floor((min(start[1], end[1]) - lon_pad) / grid) * grid,
                math.ceil((max(start[0], end[0]) + lat_pad) / grid) * grid,
                math.ceil((max(start[1], end[1]) + lon_pad) / grid) * grid)
        if tile not in tiles:
            tiles.append(tile)
    return tiles


def rail_query(tiles):
    parts = [f'way["railway"="rail"]({s:.4f},{w:.4f},{n:.4f},{e:.4f});'
             for s, w, n, e in tiles]
    return "[out:json][timeout:180];(" + "".join(parts) + ");out body;>;out skel qt;"


def station_query(south, west, north, east):
    return ("[out:json][timeout:180];"
            f'node["railway"~"^(station|halt)$"]["name"]'
            f"({south:.4f},{west:.4f},{north:.4f},{east:.4f});out body;")


def bbox_around(points, pad_km):
    lat_pad = pad_km / 111.32
    mean_lat = (min(p[0] for p in points) + max(p[0] for p in points)) / 2
    lon_pad = pad_km / (111.32 * max(0.2, math.cos(math.radians(mean_lat))))
    return (min(p[0] for p in points) - lat_pad, min(p[1] for p in points) - lon_pad,
            max(p[0] for p in points) + lat_pad, max(p[1] for p in points) + lon_pad)


# --- graph ------------------------------------------------------------------

class Graph:
    def __init__(self):
        self.nodes, self.adjacency, self.ways = {}, {}, 0

    def add(self, payload):
        coords = {e["id"]: (e["lat"], e["lon"]) for e in payload.get("elements", [])
                  if e.get("type") == "node"}
        for element in payload.get("elements", []):
            if element.get("type") != "way":
                continue
            chain = [(nid, coords[nid]) for nid in element.get("nodes") or [] if nid in coords]
            if len(chain) < 2:
                continue
            self.ways += 1
            for nid, point in chain:
                self.nodes.setdefault(nid, point)
            for (id_a, point_a), (id_b, point_b) in zip(chain, chain[1:]):
                distance = haversine_m(point_a, point_b)
                if distance > 5000:
                    continue
                self.adjacency.setdefault(id_a, []).append((id_b, distance))
                self.adjacency.setdefault(id_b, []).append((id_a, distance))

    def near(self, a, b, radius_m):
        return {nid: [(o, d) for o, d in self.adjacency[nid]
                      if ndist_m(self.nodes[o], a, b) <= radius_m]
                for nid in self.adjacency if ndist_m(self.nodes[nid], a, b) <= radius_m}

    def nearest(self, point, nodes=None):
        best, best_distance = None, float("inf")
        for nid, candidate in (nodes or self.nodes).items():
            distance = haversine_m(point, candidate)
            if distance < best_distance:
                best, best_distance = nid, distance
        return best, best_distance


def bridge_gaps(graph, max_gap_m=8000.0):
    """Join OSM ways that touch but do not share a node (holes up to `max_gap_m`).

    A single missing junction node splits the network into components that a
    Dijkstra can never cross; the extract around Сенная has a 6.7 km hole, so
    the bridge limit is a parameter, not a constant.
    """
    parent = {}

    def find(item):
        parent.setdefault(item, item)
        while parent[item] != item:
            parent[item] = parent[parent[item]]
            item = parent[item]
        return item

    def union(left, right):
        left, right = find(left), find(right)
        if left != right:
            parent[left] = right

    for nid, neighbours in graph.adjacency.items():
        for other, _ in neighbours:
            union(nid, other)

    cell = 0.01  # ~1.1 km
    grid = {}
    for nid, point in graph.nodes.items():
        grid.setdefault((int(point[0] / cell), int(point[1] / cell)), []).append(nid)

    span = int(math.ceil(max_gap_m / (cell * 111320.0))) + 1
    added = 0
    for nid, point in graph.nodes.items():
        ki, kj = int(point[0] / cell), int(point[1] / cell)
        for di in range(-span, span + 1):
            for dj in range(-span, span + 1):
                for other in grid.get((ki + di, kj + dj), ()):
                    if other <= nid or find(other) == find(nid):
                        continue
                    distance = haversine_m(point, graph.nodes[other])
                    if distance > max_gap_m:
                        continue
                    graph.adjacency.setdefault(nid, []).append((other, distance))
                    graph.adjacency.setdefault(other, []).append((nid, distance))
                    union(nid, other)
                    added += 1
    return added


def dijkstra(adjacency, start, goal, limit_m):
    if start not in adjacency or goal not in adjacency:
        return None
    distances, previous, visited = {start: 0.0}, {}, set()
    queue = [(0.0, start)]
    while queue:
        distance, node = heapq.heappop(queue)
        if node in visited:
            continue
        visited.add(node)
        if node == goal:
            break
        for other, weight in adjacency.get(node, ()):
            candidate = distance + weight
            if candidate < distances.get(other, float("inf")) and candidate <= limit_m:
                distances[other] = candidate
                previous[other] = node
                heapq.heappush(queue, (candidate, other))
    if goal not in distances:
        return None
    path = [goal]
    while path[-1] != start:
        path.append(previous[path[-1]])
    return path[::-1]


# --- pipeline ---------------------------------------------------------------

def relocate(overpass, catalog, stops, minutes=None, pad_km=12.0, max_offset_km=60.0):
    table = [catalog.point(stop) for stop in stops]
    known = [point for point in table if point]
    if not known:
        return table, {"status": "no-coordinates"}
    payload = overpass.query(station_query(*bbox_around(known, pad_km)),
                            cache_key=f"stations:{stops[0]}-{stops[-1]}:{len(known)}")
    by_name = {}
    for element in payload.get("elements", []):
        name = (element.get("tags") or {}).get("name")
        if name:
            by_name.setdefault(fold(name), []).append((element["lat"], element["lon"]))

    coords, moved = [], []
    for stop, point in zip(stops, table):
        if point is None:
            coords.append(None)
            continue
        candidates = list(by_name.get(fold(stop), ()))
        if not candidates:
            for candidate in loose_candidates(fold(stop)):
                if candidate in by_name:
                    candidates = list(by_name[candidate])
                    break
        if not candidates:
            coords.append(point)
            continue
        best = min(candidates, key=lambda candidate: haversine_m(point, candidate))
        offset = haversine_m(point, best)
        if offset <= max_offset_km * 1000:
            coords.append(best)
            if offset > 200:
                moved.append({"stop": stop, "offset_m": round(offset, 1),
                              "table": point, "osm": best})
        else:
            coords.append(point)

    reverted = []
    if minutes and len(minutes) == len(stops):
        for index in range(len(stops) - 1):
            if not (coords[index] and coords[index + 1]):
                continue
            duration = (minutes[index + 1] or 0) - (minutes[index] or 0)
            if duration <= 0:
                continue
            speed = haversine_m(coords[index], coords[index + 1]) / 1000.0 / duration * 60.0
            if speed > 160.0:  # name clash: same station name somewhere else
                moved_from = haversine_m(table[index], coords[index]) if table[index] else 0
                moved_to = haversine_m(table[index + 1], coords[index + 1]) if table[index + 1] else 0
                drop = index + 1 if moved_to >= moved_from else index
                reverted.append({"stop": stops[drop], "implied_kmh": round(speed, 1)})
                coords[drop] = table[drop]
    return coords, {"status": "ok", "osm_names": len(by_name),
                    "moved": moved, "reverted": reverted}


def route_leg(leg, graph, a, b, buffer_km, tolerance_m, snap_max_m):
    if not (a and b):
        leg["status"] = "missing-coordinate"
        return leg
    adjacency = graph.near(a, b, max(buffer_km * 2500.0, 15000.0))
    if not adjacency:
        leg["status"] = "no-rail-near-corridor"
        return leg
    nodes = {nid: graph.nodes[nid] for nid in adjacency}
    start_id, start_distance = graph.nearest(a, nodes)
    goal_id, goal_distance = graph.nearest(b, nodes)
    leg["snap_from_m"], leg["snap_to_m"] = round(start_distance, 1), round(goal_distance, 1)
    if start_distance > snap_max_m or goal_distance > snap_max_m:
        leg["status"] = f"snap-too-far ({start_distance:.0f}/{goal_distance:.0f} m)"
        return leg
    node_path = dijkstra(adjacency, start_id, goal_id, haversine_m(a, b) * 3.0 + 20000.0)
    if not node_path:
        leg["status"] = "no-rail-path"
        return leg
    points = [a] + [graph.nodes[nid] for nid in node_path] + [b]
    kilometres = path_length_m(points) / 1000.0
    leg.update(status="ok", path_km=round(kilometres, 2),
               ratio=round(kilometres / leg["straight_km"], 3) if leg["straight_km"] else None)
    simplified = simplify(points, tolerance_m)
    leg["vertices"] = len(simplified)
    leg["polyline"] = encode_polyline(simplified)
    leg["polyline_bytes"] = len(leg["polyline"])
    return leg


def run(overpass, catalog, stops, minutes=None, buffer_km=8.0, chunk_km=50.0,
        tolerance_m=20.0, snap_max_m=3000.0, retry_buffer_km=16.0,
        max_gap_km=8.0, verbose=True):
    started = time.time()
    before = (overpass.requests, overpass.bytes_fetched)

    coords, relocation = relocate(overpass, catalog, stops, minutes)
    table = [catalog.point(stop) for stop in stops]

    tiles = []
    for a, b in zip(coords, coords[1:]):
        if a and b:
            for tile in corridor_tiles(a, b, buffer_km * 1000.0, chunk_km):
                if tile not in tiles:
                    tiles.append(tile)

    graph, status = Graph(), "ok"
    bridged = 0
    if tiles:
        try:
            graph.add(overpass.query(rail_query(tiles), cache_key=rail_query(tiles)))
            bridged += bridge_gaps(graph, max_gap_km * 1000.0)
        except OverpassError as error:
            status = f"overpass-error: {error}"

    legs = []
    for index, (from_name, to_name) in enumerate(zip(stops, stops[1:])):
        a, b = coords[index], coords[index + 1]
        leg = {"from": from_name, "to": to_name, "status": "ok",
               "table_from": table[index], "table_to": table[index + 1],
               "table_km": round(haversine_m(table[index], table[index + 1]) / 1000, 2)
               if table[index] and table[index + 1] else None,
               "relocated_km": round(haversine_m(table[index], a) / 1000, 2) if table[index] and a else None,
               "straight_km": round(haversine_m(a, b) / 1000, 2) if a and b else None,
               "path_km": None, "ratio": None, "vertices": 0, "polyline_bytes": 0,
               "snap_from_m": None, "snap_to_m": None, "polyline": None, "escalated": False}
        if status != "ok":
            leg["status"] = status
        else:
            route_leg(leg, graph, a, b, buffer_km, tolerance_m, snap_max_m)
        legs.append(leg)

    failed = [i for i, leg in enumerate(legs)
              if leg["status"] not in ("ok", "missing-coordinate")
              and not leg["status"].startswith("overpass-error")]
    escalated = []
    if failed and retry_buffer_km > buffer_km:
        for index in failed:
            a, b = coords[index], coords[index + 1]
            if a and b:
                for tile in corridor_tiles(a, b, retry_buffer_km * 1000.0, chunk_km):
                    if tile not in escalated:
                        escalated.append(tile)
        if escalated:
            try:
                graph.add(overpass.query(rail_query(escalated), cache_key=rail_query(escalated)))
                bridged += bridge_gaps(graph, max_gap_km * 1000.0)
            except OverpassError as error:
                status = f"overpass-error: {error}"
            for index in failed:
                legs[index]["escalated"] = True
                route_leg(legs[index], graph, coords[index], coords[index + 1],
                          retry_buffer_km, tolerance_m, max(snap_max_m, 6000.0))

    stitched, gaps = [], []
    for leg in legs:
        if leg["status"] != "ok":
            continue
        points = decode_polyline(leg["polyline"])
        if stitched:
            gaps.append(round(haversine_m(stitched[-1], points[0]), 1))
            if gaps[-1] < 1.0:
                points = points[1:]
        stitched.extend(points)

    out = {"stops": list(stops), "relocation": relocation, "legs": legs,
           "ok_legs": sum(1 for leg in legs if leg["status"] == "ok"),
           "total_legs": len(legs), "tiles": len(tiles),
           "escalation": {"buffer_km": retry_buffer_km, "tiles": len(escalated)},
           "graph": {"nodes": len(graph.nodes), "ways": graph.ways},
           "bridged_gaps": bridged,
           "requests": overpass.requests - before[0],
           "bytes": overpass.bytes_fetched - before[1],
           "statuses": overpass.statuses,
           "stitched_km": round(path_length_m(stitched) / 1000.0, 2) if stitched else 0.0,
           "stitched_vertices": len(stitched),
           "leg_gaps_m": gaps,
           "polyline": encode_polyline(stitched) if stitched else None,
           "seconds": round(time.time() - started, 1)}
    out["polyline_bytes"] = len(out["polyline"] or "")
    return out


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--train")
    parser.add_argument("--stops", nargs="+")
    parser.add_argument("--from", dest="first_stop")
    parser.add_argument("--to", dest="last_stop")
    parser.add_argument("--buffer-km", type=float, default=8.0)
    parser.add_argument("--chunk-km", type=float, default=50.0)
    parser.add_argument("--tolerance-m", type=float, default=20.0)
    parser.add_argument("--snap-m", type=float, default=3000.0)
    parser.add_argument("--max-gap-km", type=float, default=8.0,
                        help="bridge OSM way holes up to this size")
    parser.add_argument("--cache-dir", default=os.path.join(HERE, ".overpass_cache"))
    parser.add_argument("--no-cache", action="store_true")
    parser.add_argument("--endpoint", action="append")
    parser.add_argument("--max-attempts", type=int, default=3)
    parser.add_argument("--out")
    parser.add_argument("--geometry")
    parser.add_argument("--quiet", action="store_true")
    args = parser.parse_args(argv)

    catalog = Catalog(os.path.join(RESOURCES, "station_coords.json"))
    minutes = None
    if args.stops:
        stops, train = args.stops, args.train or "manual"
    elif args.train:
        trains = {t["n"]: t for t in json.load(open(
            os.path.join(RESOURCES, "schedules.json"), encoding="utf-8"))["trains"]}
        if args.train not in trains:
            parser.error(f"train {args.train} not in schedules.json")
        entries = trains[args.train]["s"]
        stops = [entry["n"] for entry in entries]
        minutes = [entry.get("d") if entry.get("d") is not None else entry.get("a")
                   for entry in entries]
        start, end = 0, len(stops)
        if args.first_stop:
            start = stops.index(args.first_stop)
        if args.last_stop:
            end = stops.index(args.last_stop) + 1
        stops, minutes = stops[start:end], minutes[start:end]
        train = args.train
    else:
        parser.error("pass --stops or --train")

    overpass = Overpass(cache_dir=None if args.no_cache else args.cache_dir,
                        max_attempts=args.max_attempts,
                        endpoints=args.endpoint, verbose=not args.quiet)
    if not args.quiet:
        print(f"== {train}: {stops[0]} → {stops[-1]} ({len(stops)} stops)", flush=True)

    chain = run(overpass, catalog, stops, minutes, buffer_km=args.buffer_km,
                chunk_km=args.chunk_km, tolerance_m=args.tolerance_m,
                snap_max_m=args.snap_m, max_gap_km=args.max_gap_km,
                verbose=not args.quiet)

    if not args.quiet:
        for move in chain["relocation"].get("moved", []):
            print(f"   relocated {move['stop']}: {move['offset_m'] / 1000:.1f} km "
                  f"{move['table']} → {move['osm']}", flush=True)
        for revert in chain["relocation"].get("reverted", []):
            print(f"   reverted {revert['stop']}: implied {revert['implied_kmh']} km/h", flush=True)
        for leg in chain["legs"]:
            print(f"   {leg['from']} → {leg['to']}: {leg['status']} {leg['path_km']} km "
                  f"(table {leg['table_km']} km, x{leg['ratio']}), {leg['vertices']} v, "
                  f"{leg['polyline_bytes']} B, snap {leg['snap_from_m']}/{leg['snap_to_m']} m"
                  f"{' [escalated]' if leg['escalated'] else ''}", flush=True)
        print(f"   TOTAL {chain['ok_legs']}/{chain['total_legs']} legs, {chain['stitched_km']} km, "
              f"{chain['stitched_vertices']} v, {chain['polyline_bytes']} B, "
              f"{chain['requests']} req, {chain['bytes']} B raw, {chain['seconds']}s", flush=True)

    if args.out:
        payload = dict(chain)
        payload["legs"] = [{k: v for k, v in leg.items() if k != "polyline"} for leg in chain["legs"]]
        with open(args.out, "w", encoding="utf-8") as handle:
            json.dump(payload, handle, ensure_ascii=False, indent=2)
    if args.geometry:
        key = f"{train}:{stops[0]}-{stops[-1]}"
        payload = {key: chain["polyline"]} if chain["ok_legs"] == chain["total_legs"] else {}
        with open(args.geometry, "w", encoding="utf-8") as handle:
            json.dump(payload, handle, ensure_ascii=False)
    return 0 if chain["ok_legs"] == chain["total_legs"] else 1


if __name__ == "__main__":
    sys.exit(main())
