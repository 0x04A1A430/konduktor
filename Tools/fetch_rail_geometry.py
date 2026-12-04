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
2. Union-find over the graph, then bridge OSM holes: the nearest node pair
   across two different components is joined with an edge carrying its real
   haversine length, for gaps up to 8 km. A second pass closes holes whose two
   sides connect the long way around the network (so union-find already sees
   one component): a way end is joined to the nearest node within 8 km when no
   path between them stays inside a 12 km radius. The Сенная→Сухой Карабулак
   corridor needs both passes.
3. Re-anchor every station named in `schedules.json` on the nearest OSM node
   tagged `railway=station|halt` with the same name. `station_coords.json` is
   town-level and up to 32 km off for small stops; the new anchor is accepted
   only when it is within 40 km of the old coordinate (a same-name station in
   another region would be hundreds of km away).
4. Snap each anchor to its nearest graph node within 3 km, route every unique
   canonical pair with Dijkstra (one search per origin node, all its partners
   as targets), accept a leg when the routed/straight detour is <= 4x.
5. Each leg is simplified (Douglas–Peucker, 60 m) and encoded as a
   precision-5 Google polyline, byte-identical to `Core.PolylineCodec`. If the
   bundle exceeds 3 MB the legs are re-simplified at 90 m.
6. Accepted anchors that moved by more than 5 km are written back into
   `station_coords.json` in `Tools/gen_coords.py`'s format (4 decimals, sorted);
   every other line stays byte-identical.

Stdlib only. Pairs with a station outside the cached bbox are not stored.

    python3 Tools/fetch_rail_geometry.py                 # build + report
    python3 Tools/fetch_rail_geometry.py --refetch       # re-download extract
    python3 Tools/fetch_rail_geometry.py --refetch-stations
    python3 Tools/fetch_rail_geometry.py --no-coords-write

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
RAW_META = os.path.join(CACHE, "saratov-rail.meta.json")
STATIONS_RAW = os.path.join(CACHE, "saratov-stations.json")
STATIONS_META = os.path.join(CACHE, "saratov-stations.meta.json")
SCHEDULES = os.path.join(RESOURCES, "schedules.json")
COORDS = os.path.join(RESOURCES, "station_coords.json")
OUT = os.path.join(RESOURCES, "rail_legs.json")
REPORT = os.path.join(HERE, "rail_geometry_report.md")

BBOX_DEFAULT = (40.0, 36.0, 62.0, 62.0)  # south, west, north, east
STATION_PAD_DEG = 0.1                    # station-node query padding
OVERPASS_ENDPOINT = "https://overpass.openstreetmap.fr/api/interpreter"
USER_AGENT = "konduktor-rail-geometry/3.0 (per-pair legs; OSM Overpass)"
EARTH_R = 6371008.8

BRIDGE_MAX_M = 8000.0     # longest OSM hole joined across components
HOLE_LOCAL_M = 12000.0    # a path that leaves this radius does not close a hole
SNAP_MAX_M = 10000.0       # anchor → nearest graph node
ANCHOR_ACCEPT_M = 40000.0 # re-anchor accepted only this close to the old point
ANCHOR_EXPECTED_M = 25000.0  # typical displacement of the offenders (reporting)
MAX_RATIO = 4.0           # routed/straight acceptance for every stored leg
ANCHOR_SPUR_M = 2000.0    # station marker is joined when the snap is this close
MIN_STRAIGHT_M = 1000.0   # degenerate pairs are left to the schematic line
TOLERANCE_M = 60.0
TOLERANCE_FALLBACK_M = 90.0
BUDGET_BYTES = 3 * 1000 * 1000
COORD_DECIMALS = 4
COORD_WRITE_MIN_M = 250.0

DROP_RAILWAY = {"abandoned", "disused", "razed", "construction", "proposed", "platform"}
DEAD_STATION_KEYS = ("disused", "abandoned", "abandoned:railway", "razed", "construction")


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
        self.index, self.loose, self.raw_name = {}, {}, {}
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
                self.raw_name.setdefault(key, name)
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

    def exact_key(self, name):
        """Raw key of `station_coords.json` when the name matches it directly."""
        key = fold(name)
        return self.raw_name.get(key) if key in self.index else None


# ------------------------------------------------------------ station nodes ---

def station_query(bbox):
    south, west, north, east = bbox
    return ("[out:json][timeout:300];"
            f'node["railway"~"^(station|halt)$"]["name"]'
            f"({south:.4f},{west:.4f},{north:.4f},{east:.4f});out body;")


def fetch_station_nodes(bbox, verbose=True):
    """Download `railway=station|halt` nodes over the extract bbox (+ padding)."""
    south, west, north, east = bbox
    padded = (south - STATION_PAD_DEG, west - STATION_PAD_DEG,
              north + STATION_PAD_DEG, east + STATION_PAD_DEG)
    query = station_query(padded)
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
    with open(STATIONS_RAW + ".tmp", "wb") as handle:
        handle.write(payload)
    os.replace(STATIONS_RAW + ".tmp", STATIONS_RAW)
    with open(STATIONS_META, "w", encoding="utf-8") as handle:
        json.dump({"endpoint": OVERPASS_ENDPOINT, "query": query, "bytes": len(payload),
                   "seconds": round(time.time() - started, 2),
                   "fetched": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())},
                  handle, ensure_ascii=False, indent=2)
    if verbose:
        print(f"fetched stations {len(payload)} B in {time.time() - started:.1f}s")
    return STATIONS_RAW


def load_station_nodes(path):
    with open(path, encoding="utf-8") as handle:
        payload = json.load(handle)
    nodes = []
    for element in payload.get("elements", []):
        if element.get("type") != "node":
            continue
        tags = element.get("tags") or {}
        name = tags.get("name")
        if not name or tags.get("railway") not in ("station", "halt"):
            continue
        point = (float(element["lat"]), float(element["lon"]))
        dead = any(key in tags for key in DEAD_STATION_KEYS)
        nodes.append({"name": name, "point": point, "active": not dead})
    return nodes


def reanchor(catalog, names, station_nodes, verbose=True, accept_m=ANCHOR_ACCEPT_M):
    """Nearest same-name OSM station node, accepted within `accept_m` metres.

    Returns `anchors` (usable point per station), `moved` (every accepted
    displacement) and `rejected` (name clashes beyond the guard).
    """
    by_name = {}
    for node in station_nodes:
        by_name.setdefault(fold(node["name"]), []).append(node)

    anchors, moved, rejected = {}, [], []
    for name in names:
        old = catalog.point(name)
        if old is None:
            continue
        key = fold(name)
        candidates, matched = list(by_name.get(key, ())), "exact"
        if not candidates:
            matched = "loose"
            for candidate in loose_candidates(key):
                if candidate in by_name:
                    candidates = list(by_name[candidate])
                    break
        record = {"name": name, "old": old, "new": old, "offset_m": 0.0,
                  "accepted": False, "matched": matched, "raw_key": catalog.exact_key(name)}
        if not candidates:
            record["reason"] = "no OSM station node"
            anchors[name] = record
            continue
        active = [node for node in candidates if node["active"]] or candidates
        best = min(active, key=lambda node: haversine_m(old, node["point"]))
        offset = haversine_m(old, best["point"])
        record["offset_m"] = offset
        record["new"] = best["point"]
        if offset <= accept_m:
            record["accepted"] = True
            anchors[name] = record
            if offset > 0.5:
                moved.append(record)
        else:
            record["reason"] = (f"nearest OSM node {offset / 1000:.1f} km away "
                                f"> {accept_m / 1000:g} km")
            anchors[name] = record
            rejected.append(record)

    if verbose:
        accepted = sum(1 for record in anchors.values() if record["accepted"])
        big = sum(1 for record in moved if record["offset_m"] >= 5000.0)
        print(f"anchors: {len(anchors)} stations, {accepted} re-anchored, "
              f"{len(moved)} moved, {big} moved >= 5 km, {len(rejected)} rejected")
    return anchors, moved, rejected


# ----------------------------------------------------------------- extract ---

def extract_bbox(path):
    """Bounding box of the way geometries actually present in the extract."""
    with open(path, encoding="utf-8") as handle:
        payload = json.load(handle)
    south = west = math.inf
    north = east = -math.inf
    for element in payload.get("elements", []):
        for point in element.get("geometry") or []:
            lat, lon = point["lat"], point["lon"]
            south, north = min(south, lat), max(north, lat)
            west, east = min(west, lon), max(east, lon)
    if not (south < north and west < east):
        return BBOX_DEFAULT
    return (south, west, north, east)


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
    with open(RAW_META, "w", encoding="utf-8") as handle:
        json.dump({"endpoint": OVERPASS_ENDPOINT, "query": query, "bytes": len(payload),
                   "seconds": round(time.time() - started, 2),
                   "fetched": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())},
                  handle, ensure_ascii=False, indent=2)
    if verbose:
        print(f"fetched {len(payload)} B in {time.time() - started:.1f}s")
    return RAW


# ------------------------------------------------------------------- graph ---

class Graph:
    def __init__(self, ways_total, ways_used, nodes, adjacency, bbox=None, endpoints=()):
        self.ways_total = ways_total
        self.ways_used = ways_used
        self.nodes = nodes            # node id -> (lat, lon)
        self.adjacency = adjacency    # node id -> [(node id, metres)]
        self.bbox = bbox
        self.endpoints = set(endpoints)  # first/last node of every used way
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

    # ---------------------------------------------------------- union-find ---

    def components(self):
        parent = {}

        def find(item):
            parent.setdefault(item, item)
            root = item
            while parent[root] != root:
                root = parent[root]
            while parent[item] != root:
                parent[item], item = root, parent[item]
            return root

        def union(left, right):
            left, right = find(left), find(right)
            if left == right:
                return False
            parent[left] = right
            return True

        for node_id, neighbours in self.adjacency.items():
            for other, _ in neighbours:
                union(node_id, other)
        return find, union, parent

    def bridge(self, max_gap_m=BRIDGE_MAX_M, verbose=True, only_endpoints=False):
        """Join the nearest node pair across components while the gap is small."""
        find, union, _ = self.components()
        sizes = {}
        for node_id in self.nodes:
            root = find(node_id)
            sizes[root] = sizes.get(root, 0) + 1
        before = len(sizes)

        cell = 0.02  # ~2.2 km
        span = int(math.ceil(max_gap_m / (cell * 111320.0))) + 1
        grid = {}
        for node_id, (lat, lon) in self.nodes.items():
            grid.setdefault((int(math.floor(lat / cell)),
                             int(math.floor(lon / cell))), []).append(node_id)

        candidates = []
        for node_id in (sorted(self.endpoints) if only_endpoints else self.nodes):
            point = self.nodes[node_id]
            root = find(node_id)
            ci = int(math.floor(point[0] / cell))
            cj = int(math.floor(point[1] / cell))
            best = (max_gap_m, None)
            for di in range(-span, span + 1):
                for dj in range(-span, span + 1):
                    for other in grid.get((ci + di, cj + dj), ()):
                        if other == node_id or find(other) == root:
                            continue
                        distance = haversine_m(point, self.nodes[other])
                        if distance < best[0]:
                            best = (distance, other)
            if best[1] is not None:
                candidates.append((best[0], node_id, best[1]))

        candidates.sort()
        added = []
        for distance, node_id, other in candidates:
            if not union(node_id, other):
                continue
            self.adjacency.setdefault(node_id, []).append((other, distance))
            self.adjacency.setdefault(other, []).append((node_id, distance))
            added.append((node_id, other, distance))

        after = len({find(node_id) for node_id in self.nodes})
        if verbose:
            longest = max((distance for _, _, distance in added), default=0.0)
            print(f"bridges: {len(added)} gap(s) <= {max_gap_m / 1000:g} km, "
                  f"longest {longest / 1000:.2f} km, components {before} -> {after}")
        return {"count": len(added), "components_before": before,
                "components_after": after,
                "longest_m": max((distance for _, _, distance in added), default=0.0)}

    def local_reach(self, start, radius_m):
        """Nodes reachable from `start` without leaving `radius_m` of it."""
        seen, stack, origin = {start}, [start], self.nodes[start]
        while stack:
            node = stack.pop()
            for other, _ in self.adjacency.get(node, ()):
                if other in seen:
                    continue
                if haversine_m(origin, self.nodes[other]) > radius_m:
                    continue
                seen.add(other)
                stack.append(other)
        return seen

    def fill_holes(self, max_gap_m=BRIDGE_MAX_M, local_m=HOLE_LOCAL_M, verbose=True,
                   restrict_points=None, restrict_m=20000.0):
        """Join way ends that are close in space but only connected the long way.

        Union-find bridging never sees these: both sides of the hole are already
        in one component because the network loops around. A way end is joined
        to the nearest node within `max_gap_m` when the local reach (paths that
        stay inside `local_m`) cannot get there.

        `restrict_points` limits the way ends considered (used by the per-box
        driver to keep the cost proportional to the stations being routed).
        """
        cell = 0.02  # ~2.2 km
        span = int(math.ceil(max_gap_m / (cell * 111320.0))) + 1
        grid = {}
        for node_id, (lat, lon) in self.nodes.items():
            grid.setdefault((int(math.floor(lat / cell)),
                             int(math.floor(lon / cell))), []).append(node_id)

        allowed = None
        if restrict_points:
            allowed = set()
            radius_cells = int(math.ceil(restrict_m / (cell * 111320.0))) + 1
            wanted = {}
            for point in restrict_points:
                wanted.setdefault((int(math.floor(point[0] / cell)),
                                   int(math.floor(point[1] / cell))), []).append(point)
            for node_id in self.endpoints:
                point = self.nodes.get(node_id)
                if point is None:
                    continue
                centre = (int(math.floor(point[0] / cell)), int(math.floor(point[1] / cell)))
                found = False
                for dy in range(-radius_cells, radius_cells + 1):
                    for dx in range(-radius_cells, radius_cells + 1):
                        for other in wanted.get((centre[0] + dy, centre[1] + dx), ()):
                            if haversine_m(point, other) <= restrict_m:
                                found = True
                                break
                        if found:
                            break
                    if found:
                        break
                if found:
                    allowed.add(node_id)

        added = []
        for node_id in sorted(self.endpoints if allowed is None else allowed):
            point = self.nodes.get(node_id)
            if point is None:
                continue
            centre_lat = int(math.floor(point[0] / cell))
            centre_lon = int(math.floor(point[1] / cell))
            candidates = []
            for dy in range(-span, span + 1):
                for dx in range(-span, span + 1):
                    for other in grid.get((centre_lat + dy, centre_lon + dx), ()):
                        if other == node_id:
                            continue
                        distance = haversine_m(point, self.nodes[other])
                        if distance <= max_gap_m:
                            candidates.append((distance, other))
            if not candidates:
                continue
            candidates.sort()
            reachable = self.local_reach(node_id, local_m)
            for distance, other in candidates:
                if other in reachable:
                    continue
                self.adjacency.setdefault(node_id, []).append((other, distance))
                self.adjacency.setdefault(other, []).append((node_id, distance))
                added.append((node_id, other, distance))
                break

        if verbose:
            longest = max((distance for _, _, distance in added), default=0.0)
            teleports = sum(1 for _, _, distance in added if distance <= 1.0)
            print(f"holes: {len(added)} same-component gap(s) <= {max_gap_m / 1000:g} km "
                  f"({teleports} coincident nodes), longest {longest / 1000:.2f} km")
        return {"count": len(added), "coincident": sum(1 for _, _, distance in added if distance <= 1.0),
                "longest_m": max((distance for _, _, distance in added), default=0.0)}


def load_graph(path):
    with open(path, encoding="utf-8") as handle:
        payload = json.load(handle)
    elements = payload.get("elements", [])
    ways = [element for element in elements if element.get("type") == "way"]
    nodes, adjacency, used, endpoints = {}, {}, 0, set()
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
        endpoints.add(refs[0])
        endpoints.add(refs[-1])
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
    return Graph(len(ways), used, nodes, adjacency, endpoints=endpoints)


# ------------------------------------------------------- geojson source ---

def _feature_bbox(points):
    lats = [point[0] for point in points]
    lons = [point[1] for point in points]
    return (min(lats), min(lons), max(lats), max(lons))


def _bbox_hits(bbox, feature_bbox):
    """bbox is (south, west, north, east); feature_bbox likewise."""
    south, west, north, east = bbox
    return not (feature_bbox[2] < south or feature_bbox[0] > north
                or feature_bbox[3] < west or feature_bbox[1] > east)


def iter_geojson_features(path):
    """Yield features from a GeoJSON FeatureCollection or newline-delimited file."""
    with open(path, encoding="utf-8") as handle:
        head = handle.read(4096)
        handle.seek(0)
        if '"FeatureCollection"' in head:
            payload = json.load(handle)
            for feature in payload.get("features") or ():
                yield feature
            return
        for line in handle:
            line = line.strip().lstrip("\x1e").strip()
            if line:
                yield json.loads(line)


def graph_from_source(path, bbox=None, verbose=True):
    """Graph + station points from `osmium export` GeoJSON (FeatureCollection or lines).

    OSM ways share node coordinates exactly, so a node id is the coordinate
    rounded to 7 decimals (1 cm). That keeps topology without node ids.
    """
    nodes, adjacency, used, total, endpoints = {}, {}, 0, 0, set()
    stations = []
    for feature in iter_geojson_features(path):
        geometry = feature.get("geometry") or {}
        kind = geometry.get("type")
        props = feature.get("properties") or {}
        if kind == "Point":
            if props.get("railway") in ("station", "halt") and props.get("name"):
                lon, lat = geometry["coordinates"][0], geometry["coordinates"][1]
                dead = any(key in props for key in DEAD_STATION_KEYS)
                stations.append({"name": props["name"], "point": (float(lat), float(lon)),
                                 "active": not dead})
            continue
        if kind == "LineString":
            lines = [geometry.get("coordinates") or ()]
        elif kind == "MultiLineString":
            lines = geometry.get("coordinates") or ()
        else:
            continue
        if (props.get("service") or props.get("usage") == "industrial"
                or props.get("railway") in DROP_RAILWAY):
            continue
        total += 1
        for coordinates in lines:
            points = [(float(p[1]), float(p[0])) for p in coordinates if len(p) >= 2]
            if len(points) < 2:
                continue
            if bbox is not None and not _bbox_hits(bbox, _feature_bbox(points)):
                continue
            used += 1
            ids = [(round(lat, 7), round(lon, 7)) for lat, lon in points]
            endpoints.add(ids[0])
            endpoints.add(ids[-1])
            for node_id, point in zip(ids, points):
                nodes.setdefault(node_id, point)
            for a, b in zip(ids, ids[1:]):
                if a == b:
                    continue
                weight = haversine_m(nodes[a], nodes[b])
                if weight <= 0.5:
                    continue
                adjacency.setdefault(a, []).append((b, weight))
                adjacency.setdefault(b, []).append((a, weight))
    if verbose:
        print(f"source: {used}/{total} ways kept, {len(nodes)} nodes, "
              f"{len(stations)} station points")
    return Graph(total, used, nodes, adjacency, bbox=bbox, endpoints=endpoints), stations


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


def snap_stations(graph, points, verbose=True):
    """Anchor → nearest graph node within 3 km (after bridging)."""
    snaps = {}
    for name, point in points.items():
        node, distance = graph.nearest(point, SNAP_MAX_M)
        if node is not None:
            snaps[name] = {"node": node, "distance_m": distance}
    if verbose:
        print(f"snap: {len(snaps)}/{len(points)} anchors within {SNAP_MAX_M / 1000:g} km")
    return snaps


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
    station anchors, not between the snapped nodes.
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
            if origin == goal:
                results[(a, b)] = {"status": "same rail node"}
                continue
            node_path = reconstruct(previous, origin, goal)
            if not node_path:
                results[(a, b)] = {"status": "no path in graph"}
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


# ------------------------------------------------------------------ assemble ---

def build_legs(pairs, results, snaps, points, bbox):
    """Canonical (alphabetical) pair → path, plus the skip reasons."""
    legs, skipped = {}, {}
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
            skipped[key] = f"no rail node within {SNAP_MAX_M / 1000:g} km: {missing}"
            continue
        result = results.get((a, b))
        if not result:
            skipped[key] = "no rail node within 3 km"
            continue
        if result["status"] != "ok":
            skipped[key] = result["status"]
            continue
        if result["ratio"] > MAX_RATIO:
            skipped[key] = f"detour x{result['ratio']:.2f} > {MAX_RATIO:g}"
            continue
        legs[key] = result["path"]
    return legs, skipped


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


# ------------------------------------------------------------ station coords ---

def write_coord_updates(path, updates):
    """Apply `{raw_key: (lat, lon)}` in gen_coords.py's exact serialisation.

    Refuses to write when the untouched file does not round-trip byte-identically
    (that would mean the format drifted), and returns the old/new pairs so the
    caller can report them.
    """
    with open(path, encoding="utf-8") as handle:
        text = handle.read()
    payload = json.loads(text)
    dry = json.dumps(payload, separators=(",", ":"),
                     ensure_ascii=False, sort_keys=True)
    if dry == text:
        trailing = ""
    elif dry + "\n" == text:
        trailing = "\n"
    else:
        raise SystemExit("station_coords.json does not match gen_coords.py's format; not writing")

    changed = []
    for name, point in updates.items():
        if name not in payload:
            continue
        old = payload[name]
        payload[name] = [round(point[0], COORD_DECIMALS), round(point[1], COORD_DECIMALS)]
        changed.append((name, old, payload[name]))
    if not changed:
        return changed
    data = json.dumps(payload, separators=(",", ":"),
                      ensure_ascii=False, sort_keys=True) + trailing
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as handle:
        handle.write(data)
    os.replace(tmp, path)
    return changed


# -------------------------------------------------------------------- report ---

def train_coverage(schedules, legs):
    total, complete, any_legs = 0, 0, 0
    legs_present = legs_total = 0
    rows = []
    for train in schedules["trains"]:
        names = [stop["n"] for stop in train["s"]]
        hops = [(a, b) for a, b in zip(names, names[1:]) if a != b]
        if not hops:
            continue
        total += 1
        present = 0
        keys = []
        for a, b in hops:
            key = f"{min(a, b)}|{max(a, b)}"
            keys.append(key)
            if key in legs:
                present += 1
        legs_present += present
        legs_total += len(hops)
        if present:
            any_legs += 1
        if present == len(hops):
            complete += 1
        rows.append((train["n"], present, len(hops)))
    return {"total": total, "complete": complete, "any": any_legs,
            "legs_present": legs_present, "legs_total": legs_total,
            "rows": sorted(rows, key=lambda row: (-(row[1] / row[2]), row[0]))}


def reason_category(reason):
    """Fold per-station reasons into one report row per cause."""
    if reason.startswith("no rail node within"):
        return "no rail node within 3 km of the anchor"
    if reason.startswith("detour x"):
        return f"routed detour > {MAX_RATIO:g}x"
    return reason


def render_report(context):
    lines = ["# Real railway geometry — per-pair legs", ""]
    lines.append(f"generated: {time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime())}")
    lines.append("")
    lines.append(f"bbox: S{context['bbox'][0]:.3f} W{context['bbox'][1]:.3f} "
                 f"N{context['bbox'][2]:.3f} E{context['bbox'][3]:.3f}")
    lines.append(f"source: {OVERPASS_ENDPOINT}")
    lines.append(f"extract: {context['extract_mb']:.1f} MB, "
                 f"ways {context['ways_total']} (used {context['ways_used']}), "
                 f"nodes {context['nodes']}, edges {context['edges']}")
    lines.append("")
    lines.append("## Graph gaps")
    lines.append(f"- union-find bridges (nearest pair across components, <= {BRIDGE_MAX_M / 1000:g} km): "
                 f"{context['bridges']['count']}")
    lines.append(f"- components: {context['bridges']['components_before']} -> "
                 f"{context['bridges']['components_after']}")
    lines.append(f"- longest component bridge: {context['bridges']['longest_m'] / 1000:.2f} km")
    lines.append(f"- same-component holes filled (way end -> nearest node, "
                 f"local reach {HOLE_LOCAL_M / 1000:g} km): {context['holes']['count']}")
    lines.append(f"  - coincident nodes (ways touch, no shared node): {context['holes']['coincident']}")
    lines.append(f"  - longest hole: {context['holes']['longest_m'] / 1000:.2f} km")
    lines.append("")
    lines.append("## Station anchors")
    lines.append(f"- stations named in schedules.json: {context['stations']}")
    lines.append(f"- re-anchored on OSM `railway=station|halt`: {context['anchored']}")
    lines.append(f"  - moved: {context['moved']} (accepted within 40 km)")
    lines.append(f"  - moved >= 5 km: {context['moved_big']}")
    lines.append(f"- re-anchor rejected (> 40 km away): {len(context['rejected'])}")
    if context["rejected"]:
        lines.append(f"  - {', '.join(record['name'] for record in context['rejected'])}")
    lines.append(f"- no OSM station node found: {context['no_node']}")
    lines.append(f"- snapped to a rail node <= 3 km: {context['snapped']}/{context['located']}")
    lines.append("")
    lines.append("## Legs")
    lines.append(f"- unique station pairs in schedules.json: {context['pairs_total']}")
    lines.append(f"- included in bundle: {context['legs']}")
    lines.append(f"- skipped: {context['skipped_total']}")
    for reason, count in context["skipped_reasons"]:
        lines.append(f"  - {reason}: {count}")
    lines.append("")
    lines.append("## File")
    lines.append(f"- {os.path.relpath(OUT, os.path.dirname(HERE))}: "
                 f"{context['bytes'] / 1024:.0f} KB ({context['bytes']} B), "
                 f"{context['vertices']} points, tolerance {context['tolerance']:.0f} m")
    lines.append(f"- budget {context['budget'] / 1000:.0f} kB: "
                 f"{'ok' if context['bytes'] <= context['budget'] else 'OVER'}")
    if context["fallback"]:
        lines.append(f"- re-simplified at {context['tolerance']:.0f} m "
                     f"(first pass at {TOLERANCE_M:.0f} m exceeded the budget)")
    lines.append("")
    coverage = context["coverage"]
    lines.append("## Coverage per train")
    lines.append(f"- templates with **all** legs present: {coverage['complete']}/{coverage['total']}")
    lines.append(f"- templates with at least one leg: {coverage['any']}/{coverage['total']}")
    lines.append(f"- legs present across all templates: {coverage['legs_present']}/"
                 f"{coverage['legs_total']}")
    lines.append("")
    lines.append("Best covered templates:")
    for number, present, total in coverage["rows"][:10]:
        lines.append(f"- {number}: {present}/{total}")
    lines.append("")
    lines.append("## Worst detour ratios")
    for key, ratio, routed, straight in context["worst"]:
        lines.append(f"- {key.replace('|', ' → ')}: x{ratio:.3f} "
                     f"({routed:.1f} vs {straight:.1f} km)")
    lines.append("")
    lines.append("## Anchors that moved the most (old → new)")
    for record in context["moved_top"]:
        flag = "" if record["accepted"] else " (not accepted)"
        lines.append(f"- {record['name']}: {record['offset_m'] / 1000:.1f} km "
                     f"({record['old'][0]:.4f},{record['old'][1]:.4f} → "
                     f"{record['new'][0]:.4f},{record['new'][1]:.4f}){flag}")
    lines.append("")
    lines.append("## station_coords.json updates")
    lines.append(f"- written (accepted, moved >= 5 km): {len(context['coord_written'])}")
    for name, old, new in context["coord_written"]:
        lines.append(f"  - {name}: ({old[0]:.4f},{old[1]:.4f}) → ({new[0]:.4f},{new[1]:.4f})")
    if context["coord_skipped"]:
        lines.append(f"- skipped, matched through a loose key: "
                     f"{', '.join(context['coord_skipped'])}")
    lines.append("")
    return "\n".join(lines)


# ---------------------------------------------------------------------- main ---

def main(argv=None):
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--tolerance-m", type=float, default=TOLERANCE_M)
    parser.add_argument("--fallback-tolerance-m", type=float, default=TOLERANCE_FALLBACK_M)
    parser.add_argument("--budget-bytes", type=int, default=BUDGET_BYTES)
    parser.add_argument("--out", default=OUT)
    parser.add_argument("--report", default=REPORT)
    parser.add_argument("--refetch", action="store_true")
    parser.add_argument("--refetch-stations", action="store_true")
    parser.add_argument("--no-coords-write", action="store_true")
    parser.add_argument("--source", default=None,
                        help="GeoJSON / newline-delimited GeoJSON rail+station export "
                             "(replaces the Overpass JSON cache)")
    parser.add_argument("--pairs-file", default=None,
                        help="JSON list of [a, b] pairs to route instead of all schedules.json pairs")
    parser.add_argument("--bbox", default=None,
                        help="minLon,minLat,maxLon,maxLat: box the source is clipped to")
    parser.add_argument("--anchor-max-km", type=float, default=ANCHOR_ACCEPT_M / 1000.0,
                        help="accept a same-name OSM station node this far from the table")
    parser.add_argument("--anchor-map", default=None,
                        help="JSON {station: [lat, lon]} overriding the re-anchored points")
    parser.add_argument("--partial-out", default=None,
                        help="write routed points (not the bundle) for a later merge")
    parser.add_argument("--graph-repair", choices=("full", "fast"), default="full",
                        help="fast: bridge only way ends, fill holes only near the stations")
    parser.add_argument("--quiet", action="store_true")
    args = parser.parse_args(argv)

    started = time.time()
    verbose = not args.quiet

    box = None
    if args.bbox:
        min_lon, min_lat, max_lon, max_lat = (float(value) for value in args.bbox.split(","))
        box = (min_lat, min_lon, max_lat, max_lon)

    station_nodes = None
    if args.source:
        graph, station_nodes = graph_from_source(args.source, box, verbose=verbose)
        if graph.bbox is None:
            graph.bbox = box
    else:
        if args.refetch or not os.path.exists(RAW):
            fetch_extract(BBOX_DEFAULT, verbose=verbose)
        if not os.path.exists(RAW):
            raise SystemExit(f"no cached extract at {RAW} and the download failed")

        graph = load_graph(RAW)
        graph.bbox = extract_bbox(RAW)
    edges = sum(len(neighbours) for neighbours in graph.adjacency.values()) // 2
    if verbose:
        print(f"graph: {graph.ways_used}/{graph.ways_total} ways, "
              f"{len(graph.nodes)} nodes, {edges} edges")

    bridges = holes = None
    if station_nodes is None:
        if args.refetch_stations or not os.path.exists(STATIONS_RAW):
            fetch_station_nodes(graph.bbox, verbose=verbose)
        if not os.path.exists(STATIONS_RAW):
            raise SystemExit(f"no cached station nodes at {STATIONS_RAW}")

    catalog = StationCatalog(COORDS)
    if args.pairs_file:
        with open(args.pairs_file, encoding="utf-8") as handle:
            pairs = [tuple(pair) for pair in json.load(handle)]
    else:
        pairs = load_pairs(SCHEDULES)
    with open(SCHEDULES, encoding="utf-8") as handle:
        schedules = json.load(handle)

    names = sorted({name for pair in pairs for name in pair})
    if station_nodes is None:
        station_nodes = load_station_nodes(STATIONS_RAW)
    records, moved, rejected = reanchor(catalog, names, station_nodes, verbose=verbose,
                                        accept_m=args.anchor_max_km * 1000.0)
    # A rejected re-anchor must not move the station: `record["new"]` is the
    # nearest same-name node even when it is hundreds of km away, and routing
    # from there silently links two unrelated stations of the same name.
    points = {}
    for name, record in records.items():
        if record["accepted"]:
            points[name] = record["new"]
            continue
        fallback = catalog.point(name)
        if fallback is not None:
            points[name] = fallback
    if args.anchor_map:
        with open(args.anchor_map, encoding="utf-8") as handle:
            override = json.load(handle)
        for name, point in override.items():
            if name in names and isinstance(point, list) and len(point) == 2:
                points[name] = (float(point[0]), float(point[1]))
        if verbose:
            print(f"anchor map: {sum(1 for name in override if name in points)} override(s)")

    fast = args.graph_repair == "fast"
    bridges = graph.bridge(BRIDGE_MAX_M, verbose=verbose, only_endpoints=fast)
    holes = graph.fill_holes(BRIDGE_MAX_M, HOLE_LOCAL_M, verbose=verbose,
                             restrict_points=list(points.values()) if fast else None)

    snaps = snap_stations(graph, points, verbose=verbose)
    anchors = anchors_for(points, snaps, graph.nodes)
    results = route_pairs(graph, pairs, snaps, points, anchors)

    legs, skipped = build_legs(pairs, results, snaps, points, graph.bbox)
    if verbose:
        print(f"legs: {len(legs)}/{len(pairs)} pairs routed, {len(skipped)} skipped")

    if args.partial_out:
        worst = max((result["ratio"] for result in results.values()
                     if result["status"] == "ok"), default=0.0)
        stats = {
            "pairs": len(pairs), "legs": len(legs), "skipped": skipped,
            "stations": len(names), "located": len(points), "snapped": len(snaps),
            "anchored": sum(1 for record in records.values() if record["accepted"]),
            "moved_over_40km": sum(1 for record in moved if record["offset_m"] > 40000.0),
            "orphan_names": sorted(name for name, point in points.items() if name not in snaps),
            "ways_used": graph.ways_used, "graph_nodes": len(graph.nodes),
            "bridges": bridges, "holes": holes, "worst_ratio": worst,
            "seconds": round(time.time() - started, 1),
        }
        payload = {
            "legs": {key: [[lat, lon] for lat, lon in path] for key, path in legs.items()},
            "anchors": {name: [anchors[name][0], anchors[name][1]]
                        for name in names if name in anchors},
            "stats": stats,
        }
        with open(args.partial_out, "w", encoding="utf-8") as handle:
            json.dump(payload, handle, ensure_ascii=False, separators=(",", ":"))
        if verbose:
            print(f"partial: {len(legs)} legs, {len(payload['anchors'])} anchors, "
                  f"worst x{worst:.2f}, {stats['seconds']}s")
        return 0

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

    # station_coords.json: accepted anchors that moved >= 5 km.
    updates, coord_skipped = {}, []
    for record in moved:
        if record["offset_m"] < COORD_WRITE_MIN_M or not record["accepted"]:
            continue
        key = record["raw_key"]
        if key is None:
            coord_skipped.append(record["name"])
            continue
        updates[key] = record["new"]
    coord_written = []
    if updates and not args.no_coords_write:
        coord_written = write_coord_updates(COORDS, updates)
        if verbose:
            print(f"station_coords.json: updated {len(coord_written)} anchor(s)")

    coverage = train_coverage(schedules, legs)

    ratios = []
    for (a, b), result in results.items():
        if result["status"] != "ok":
            continue
        key = f"{a}|{b}"
        if key not in legs:
            continue
        ratios.append((key, result["ratio"], result["routed_km"], result["straight_km"]))
    ratios.sort(key=lambda item: item[1], reverse=True)

    reasons = {}
    for reason in skipped.values():
        category = reason_category(reason)
        reasons[category] = reasons.get(category, 0) + 1
    reason_rows = sorted(reasons.items(), key=lambda item: (-item[1], item[0]))

    moved_top = sorted(moved, key=lambda record: record["offset_m"], reverse=True)[:10]

    context = {
        "bbox": graph.bbox,
        "extract_mb": os.path.getsize(RAW) / (1024 * 1024),
        "ways_total": graph.ways_total,
        "ways_used": graph.ways_used,
        "nodes": len(graph.nodes),
        "edges": edges,
        "bridges": bridges,
        "holes": holes,
        "stations": len(names),
        "located": len(points),
        "anchored": sum(1 for record in records.values() if record["accepted"]),
        "moved": len(moved),
        "moved_big": sum(1 for record in moved if record["offset_m"] >= COORD_WRITE_MIN_M),
        "rejected": rejected,
        "no_node": sum(1 for record in records.values()
                       if not record["accepted"] and "no OSM" in record.get("reason", "")),
        "snapped": len(snaps),
        "pairs_total": len(pairs),
        "legs": len(legs),
        "skipped_total": len(skipped),
        "skipped_reasons": reason_rows,
        "bytes": size,
        "budget": args.budget_bytes,
        "vertices": vertices,
        "tolerance": tolerance,
        "fallback": fallback,
        "coverage": coverage,
        "worst": ratios[:5],
        "moved_top": moved_top,
        "coord_written": coord_written,
        "coord_skipped": coord_skipped,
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
