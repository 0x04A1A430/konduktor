#!/usr/bin/env python3
"""Replace interpolated station coordinates with real Yandex Rasp points.

Pipeline
--------
1. Read Yandex Rasp ``stations_list`` (cached at /tmp/stlist.json) and build a
   candidate map: folded name -> stations that carry an ``esr_code`` (only real
   rail stations have one) with lat/lon.
2. Read schedules.json (stop lists), stations.json and station_coords.json.
   Current coordinates are the starting assignment.
3. Disambiguate names with several candidates: for every name take the set of
   its direct neighbours across all trains and score each candidate by the
   median distance to the neighbours' currently assigned coordinates. The best
   candidate wins. Repeat PASSES times so assignments stabilise; a station whose
   point is already within ANCHOR_TOL_KM of a curated OSM anchor never moves.
4. A move further than MAX_MOVE_KM is only accepted when the neighbours are
   consistent and the misfit over the incident edges drops by more than
   MISFIT_GAIN (30 %).
5. Write stations whose chosen point moved more than WRITE_EPS_KM, keeping the
   key set intact, sorted, 4 decimals, compact JSON (same style as today).

Report: ambiguous names with candidate counts and the chosen point, moves
(> 1 km) with the worst ten, unresolved names, and an adjacency sanity check
(max adjacent distance / pairs > 200 km before and after).

python3, standard library only, deterministic.
"""

import argparse
import ast
import collections
import hashlib
import json
import math
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RES = os.path.join(ROOT, "Packages", "Core", "Sources", "Core", "Resources")
STATIONS_PATH = os.path.join(RES, "stations.json")
COORDS_PATH = os.path.join(RES, "station_coords.json")
SCHEDULES_PATH = os.path.join(RES, "schedules.json")
GEN_COORDS_PATH = os.path.join(ROOT, "Tools", "gen_coords.py")

STLIST_PATH = os.environ.get("YANDEX_STATIONS", "/tmp/stlist.json")

DECIMALS = 4
WRITE_EPS_KM = 0.25      # below this a move is not written
REPORT_MOVE_KM = 1.0     # moves worth listing
MAX_MOVE_KM = 40.0       # larger moves need a strong neighbour case
ANCHOR_TOL_KM = 2.0      # curated anchor this close to OSM: never moves
MISFIT_GAIN = 0.30       # required drop of the neighbour misfit
MISFIT_CAP_KM = 250.0    # candidate must stay this close to its neighbours
PASSES = 3
SANITY_KM = 200.0
EARTH_R = 6371.0088


def fold(name):
    """lowercase, ё -> е, keep alphanumerics only."""
    return re.sub(r"[^0-9a-zа-я]", "", name.lower().replace("ё", "е"))


def haversine(a, b):
    p1, p2 = math.radians(a[0]), math.radians(b[0])
    dp = p2 - p1
    dl = math.radians(b[1] - a[1])
    h = math.sin(dp / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ** 2
    return 2 * EARTH_R * math.asin(math.sqrt(h))


def median(values):
    v = sorted(values)
    if not v:
        return float("inf")
    m = len(v) // 2
    return v[m] if len(v) % 2 else (v[m - 1] + v[m]) / 2.0


def load_anchors():
    """Curated OSM coordinates from gen_coords.py (single source of truth)."""
    with open(GEN_COORDS_PATH, encoding="utf-8") as f:
        tree = ast.parse(f.read())
    for node in tree.body:
        targets = getattr(node, "targets", [])
        if any(getattr(t, "id", "") == "ANCHORS" for t in targets):
            return ast.literal_eval(node.value)
    return {}


def load_candidates(path):
    """folded title -> [(lat, lon, esr, title)] for stations with esr_code."""
    with open(path, encoding="utf-8") as f:
        data = json.load(f)
    out = collections.defaultdict(list)
    seen = set()
    for country in data.get("countries", []):
        for region in country.get("regions", []):
            for settlement in region.get("settlements", []):
                for station in settlement.get("stations", []):
                    esr = (station.get("codes") or {}).get("esr_code")
                    if not esr:
                        continue
                    lat, lon = station.get("latitude"), station.get("longitude")
                    if lat is None or lon is None:
                        continue
                    try:
                        lat, lon = float(lat), float(lon)
                    except (TypeError, ValueError):
                        continue
                    key = (esr, round(lat, 5), round(lon, 5))
                    if key in seen:
                        continue
                    seen.add(key)
                    out[fold(station["title"])].append(
                        (lat, lon, str(esr), station["title"]))
    return out


def load_schedules():
    with open(SCHEDULES_PATH, encoding="utf-8") as f:
        return json.load(f)


def build_neighbours(schedules):
    """Undirected adjacency (set of names) over every train's stop list."""
    nbs = collections.defaultdict(set)
    for train in schedules["trains"]:
        names = [stop["n"] for stop in train["s"]]
        for a, b in zip(names, names[1:]):
            if a == b:
                continue
            nbs[a].add(b)
            nbs[b].add(a)
    return nbs


def misfit(point, neighbour_points):
    return sum(haversine(point, p) for p in neighbour_points)


def choose(name, point_now, origin, candidates, neighbour_points, pinned):
    """Decide the point for one name.

    Returns (point or None, reason, score, title, esr). ``point is None`` means
    "keep the current coordinate".
    """
    if name in pinned:
        return None, "anchor", None, "", ""
    if not candidates:
        return None, "no-candidates", None, "", ""
    if not neighbour_points:
        return None, "no-neighbours", None, "", ""

    scored = []
    for lat, lon, esr, title in candidates:
        point = (lat, lon)
        scored.append((median([haversine(point, p) for p in neighbour_points]),
                       haversine(point, point_now), title, esr, point))
    scored.sort(key=lambda t: (t[0], t[1], t[3]))
    score, _, title, esr, best = scored[0]

    if haversine(origin, best) <= MAX_MOVE_KM:
        return best, "move", score, title, esr

    # A long move needs the neighbours to back it up: the candidate has to fit
    # them at route scale (or clearly better than the current point does).
    before = misfit(point_now, neighbour_points)
    after = misfit(best, neighbour_points)
    if score > max(MISFIT_CAP_KM, 0.7 * median(
            [haversine(point_now, p) for p in neighbour_points])):
        return None, "far:cap", score, title, esr
    if before > 0 and (before - after) / before > MISFIT_GAIN:
        return best, "move", score, title, esr
    return None, "far:gain", score, title, esr


def resolve(current, candidates, neighbours, pinned):
    assigned = dict(current)
    decisions = {}
    for _ in range(PASSES):
        nxt = dict(assigned)
        decisions = {}
        for name in sorted(current):
            nbs = [assigned[n] for n in neighbours.get(name, ())
                   if n in assigned]
            point, reason, score, title, esr = choose(
                name, assigned[name], current[name], candidates.get(fold(name)),
                nbs, pinned)
            decisions[name] = (point, reason, score, title, esr)
            if point is not None:
                nxt[name] = point
        assigned = nxt
    return assigned, decisions


def sanity(edges, coords):
    max_d, max_pair, over = 0.0, None, 0
    for a, b in edges:
        d = haversine(coords[a], coords[b])
        if d > max_d:
            max_d, max_pair = d, (a, b)
        if d > SANITY_KM:
            over += 1
    return max_d, max_pair, over


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--dry-run", action="store_true",
                    help="print the report, do not write station_coords.json")
    ap.add_argument("--stlist", default=STLIST_PATH,
                    help="path to the cached Yandex stations_list JSON")
    args = ap.parse_args(argv)

    if not os.path.exists(args.stlist):
        sys.exit("missing %s: download the Yandex stations_list once "
                 "(see the curl in AGENTS / task notes)" % args.stlist)

    with open(COORDS_PATH, encoding="utf-8") as f:
        current = {k: (float(v[0]), float(v[1])) for k, v in json.load(f).items()}
    stations = json.load(open(STATIONS_PATH, encoding="utf-8"))
    schedules = load_schedules()
    candidates = load_candidates(args.stlist)
    neighbours = build_neighbours(schedules)
    anchors = load_anchors()

    pinned = {n for n, p in anchors.items()
              if n in current and haversine(current[n], p) <= ANCHOR_TOL_KM}

    resolved, decisions = resolve(current, candidates, neighbours, pinned)

    # ---- report -----------------------------------------------------------
    names_by_fold = collections.defaultdict(list)
    for k in current:
        names_by_fold[fold(k)].append(k)
    ambiguous = sorted(f for f in {fold(k) for k in current}
                       if len(candidates.get(f, ())) > 1)

    reasons = collections.Counter(decisions[k][1] for k in decisions)

    moved = []
    for name in sorted(current):
        d = haversine(current[name], resolved[name])
        if d > REPORT_MOVE_KM:
            moved.append((d, name, current[name], resolved[name]))
    moved.sort(reverse=True)

    written = [n for n in current
               if haversine(current[n], resolved[n]) > WRITE_EPS_KM]
    unresolved = sorted(n for n in current if not candidates.get(fold(n)))

    edges = sorted({tuple(sorted((a, b)))
                    for a in neighbours for b in neighbours[a]
                    if a in current and b in current})
    b_max, b_pair, b_over = sanity(edges, current)
    a_max, a_pair, a_over = sanity(edges, resolved)

    print("yandex stations with esr: %d folded names; cached: %s"
          % (sum(len(v) for v in candidates.values()), args.stlist))
    print("station_coords keys: %d, stations.json: %d (%d with esr), "
          "schedules: %d trains, pinned anchors: %d"
          % (len(current), len(stations),
             sum(1 for s in stations if s.get("esr")),
             len(schedules["trains"]), len(pinned)))
    print("resolved names: %d of %d"
          % (sum(1 for n in current if candidates.get(fold(n))), len(current)))

    print("\nambiguous names: %d" % len(ambiguous))
    for folded in ambiguous:
        cands = candidates[folded]
        for name in sorted(names_by_fold[folded]):
            point, reason, score, title, esr = decisions[name]
            dist = haversine(current[name], resolved[name])
            chosen = title if point is not None else "keep (%s)" % reason
            if score is None:
                score = median([haversine(resolved[name], resolved[n])
                                for n in neighbours.get(name, ())
                                if n in resolved])
            print("  %-32s %2d cand -> %-30s esr %-7s score %7.1f km, "
                  "move %7.1f km" % (name, len(cands), chosen, esr or "-",
                                     score, dist))

    print("\nmoved > %.1f km: %d" % (REPORT_MOVE_KM, len(moved)))
    for dist, name, old, new in moved[:10]:
        print("  %-32s %7.1f km  (%.4f, %.4f) -> (%.4f, %.4f)"
              % (name, dist, old[0], old[1], new[0], new[1]))
    if len(moved) > 10:
        print("  ... %d more" % (len(moved) - 10))

    print("\ndecisions: " + ", ".join("%s %d" % kv for kv in sorted(
        reasons.items())))
    print("\nunresolved names (no esr candidate): %d (%d of them anchors)"
          % (len(unresolved), sum(1 for n in unresolved if n in pinned)))
    line = []
    for name in unresolved:
        line.append(name)
        if sum(len(x) + 2 for x in line) > 96:
            print("  " + ", ".join(line))
            line = []
    if line:
        print("  " + ", ".join(line))

    print("\nadjacency sanity (%d unique adjacent pairs):" % len(edges))
    print("  max adjacent distance  %.1f km (%s - %s) -> %.1f km (%s - %s)"
          % (b_max, b_pair[0], b_pair[1], a_max, a_pair[0], a_pair[1]))
    print("  pairs > %.0f km         %d -> %d" % (SANITY_KM, b_over, a_over))

    print("\nwritten (> %.0f m): %d of %d keys" % (WRITE_EPS_KM * 1000,
                                                   len(written), len(current)))
    print("anchors pinned: %d, anchors free: %d"
          % (len(pinned), len(anchors) - len(pinned)))

    if args.dry_run:
        print("dry run: station_coords.json not written")
        return 0

    out = {}
    for name in sorted(current):
        point = resolved[name]
        if haversine(current[name], point) <= WRITE_EPS_KM:
            point = current[name]  # untouched: keep the old bytes
        out[name] = [round(point[0], DECIMALS), round(point[1], DECIMALS)]
    assert len(out) == len(current), "key set changed"
    payload = json.dumps(out, separators=(",", ":"), ensure_ascii=False,
                         sort_keys=True)
    blob = payload.encode("utf-8")
    with open(COORDS_PATH, "wb") as f:
        f.write(blob)
    print("wrote %s: %d bytes, md5 %s"
          % (COORDS_PATH, len(blob), hashlib.md5(blob).hexdigest()))
    return 0


if __name__ == "__main__":
    sys.exit(main())
