#!/usr/bin/env python3
"""Fill station_coords.json gaps from schedule stop times.

Known anchors come from the existing station_coords.json. Unknown stops are
placed along the time-fraction between the surrounding known anchors of the
train that visits them (3 passes, so points placed in one pass become anchors
for other trains). Whatever is left gets the nearest same-timezone known
station shifted by +0.05 deg.

python3, standard library only.
"""

import hashlib
import json
import os
import sys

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


def load(path):
    with open(path, "r", encoding="utf-8") as f:
        return json.load(f)


def md5(path):
    h = hashlib.md5()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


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


def main():
    stations = load(STATIONS_PATH)
    coords = load(COORDS_PATH)
    schedules = load(SCHEDULES_PATH)
    trains = schedules.get("trains") or []

    station_names = [s["name"] for s in stations]
    tz_by_name = {s["name"]: s.get("timeZoneID") for s in stations}
    origin = dict(coords)
    coords = {k: (float(v[0]), float(v[1])) for k, v in coords.items()}
    extra_keys = [k for k in origin if k not in tz_by_name]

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

    # ---- assemble output ---------------------------------------------------
    out = {}
    for name in station_names:
        if name not in coords:
            continue
        p = coords[name]
        out[name] = [round(p[0], DECIMALS), round(p[1], DECIMALS)]
    for k in extra_keys:  # coords for names absent from stations.json: keep
        out[k] = [round(float(v), DECIMALS) for v in origin[k]]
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
    dupes = []
    for i in range(len(pts)):
        for j in range(i + 1, len(pts)):
            d = deg_dist(pts[i][1], pts[j][1])
            if d < DUPE_EPS:
                dupes.append((pts[i][0], pts[j][0], round(d, 6)))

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
    print("max dist from segment : %.4f deg [%s]  (< %.1f)"
          % (max_seg, max_seg_name, SEG_MAX))
    print("max extrap from anchor: %.4f deg  (<= %.1f)" % (max_from_anchor, MAX_EXTRAP))
    print("dupes < %.3f deg      : %d %s"
          % (DUPE_EPS, len(dupes), dupes[:5] if dupes else ""))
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

    ok = (not missing and not dupes and not bad_round and in_order
          and max_seg < SEG_MAX and max_from_anchor <= MAX_EXTRAP
          and len(fallback) < 30 and size < 120 * 1024)
    print("checks                : %s" % ("PASS" if ok else "FAIL"))
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
