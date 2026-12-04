#!/usr/bin/env python3
"""Merge the tutu.ru scrape into the bundled resources.

Input
-----
* ``real_trains.json`` — every template the scraper in ``Tools/fetch_tutu.py``
  produced from tutu.ru route pages (compact schema ``{v,trains:[...]}``).
* the authored Балаково block (047Б/047Д/047Ж/047Й) from
  ``Tools/gen_schedules.py``'s ``AUTHORED_TRAINS``, imported rather than
  retyped.

Output
------
* ``Packages/Core/Sources/Core/Resources/schedules.json`` — ONLY real data:
  the tutu templates plus the authored ones whose numbers tutu does not serve
  (a duplicate number keeps the tutu entry: the user's source of truth),
  sorted by numeric part and letter, compact schema, no synthetic trains.
* ``Packages/Core/Sources/Core/Resources/stations.json`` — the previous
  catalogue plus one entry for every merged stop name that was missing,
  sorted by name.  A new station's zone is inferred from the nearest already
  known stop on the same train, falling back to the template zone.
* ``Packages/Core/Sources/Core/Resources/station_coords.json`` is not touched
  here; run ``Tools/gen_coords.py`` afterwards.

Validation (a failing train is dropped and reported, never shipped):
  * at least 8 stops;
  * first stop has no arrival and departs at 0;
  * last stop arrives and has no departure;
  * offsets strictly increase, dwell never negative;
  * departure minutes within 0...1439, a route title and a zone are present.

Run from the repository root::

    python3 Tools/merge_real.py
"""

from __future__ import annotations

import importlib.util
import json
import os
import sys
import unicodedata

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RES = os.path.join(ROOT, "Packages", "Core", "Sources", "Core", "Resources")
REAL_PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)), "real_trains.json")
DAYS_PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)), "train_days.json")
SCHEDULES_PATH = os.path.join(RES, "schedules.json")
STATIONS_PATH = os.path.join(RES, "stations.json")
AUTHORED_SCRIPT = os.path.join(ROOT, "Tools", "gen_schedules.py")

MIN_STOPS = 8


# --------------------------------------------------------------------------
# Loading
# --------------------------------------------------------------------------

def load_json(path):
    with open(path, encoding="utf-8") as fh:
        return json.load(fh)


def load_authored_templates():
    """Build the authored block by importing gen_schedules.py (main guarded)."""
    spec = importlib.util.spec_from_file_location("gen_schedules", AUTHORED_SCRIPT)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module.build_authored_templates(), set(module.AUTHORED_NUMBERS)


# --------------------------------------------------------------------------
# Normalisation and validation
# --------------------------------------------------------------------------

def normalise_name(name):
    text = unicodedata.normalize("NFC", str(name))
    text = text.replace("\u00a0", " ")
    text = " ".join(text.split())
    return text.strip()


def normalise_train(train):
    stops = []
    for stop in train["s"]:
        stops.append({
            "n": normalise_name(stop["n"]),
            "a": stop["a"],
            "d": stop["d"],
            "t": bool(stop.get("t", False)),
            "p": int(stop.get("p", 0)),
        })
    return {
        "n": normalise_name(train["n"]),
        "r": normalise_name(train["r"]),
        "d": train["d"],
        "z": train["z"],
        "s": stops,
    }


def validate(train):
    stops = train["s"]
    if len(stops) < MIN_STOPS:
        return "only %d stops" % len(stops)
    if not train["n"] or not train["r"] or not train["z"]:
        return "empty number, route or zone"
    if " " in train["n"]:
        return "bad number %r" % train["n"]
    if stops[0]["a"] is not None:
        return "first stop has an arrival"
    if stops[0]["d"] != 0:
        return "first departure is not 0"
    if stops[-1]["d"] is not None:
        return "last stop has a departure"
    if stops[-1]["a"] is None:
        return "last stop has no arrival"
    previous = 0
    for index, stop in enumerate(stops):
        if index == 0:
            continue
        arrival = stop["a"] if stop["a"] is not None else stop["d"]
        if arrival is None or arrival <= previous:
            return "offset not increasing at %s" % stop["n"]
        if index < len(stops) - 1:
            departure = stop["d"] if stop["d"] is not None else arrival
            if departure < arrival:
                return "departure before arrival at %s" % stop["n"]
            previous = departure
        else:
            previous = arrival
    if not 0 <= train["d"] <= 1439:
        return "departure minutes %d out of range" % train["d"]
    return None


def sort_key(train):
    number = train["n"]
    digits = "".join(ch for ch in number if ch.isdigit())
    return (digits, number)


# --------------------------------------------------------------------------
# Running days (optional Tools/train_days.json from fetch_days.py)
# --------------------------------------------------------------------------

def load_days():
    """Run days keyed by train number, or ``None`` when the file is absent.

    ``dy`` keeps the human string the API gave («28, 30 мая, …»), ``dm`` the
    sorted ``MMDD`` integers (528, 601) the Swift model stores as a set, and
    ``dw`` the ISO weekdays (1 Monday … 7 Sunday) of recurring patterns.
    """
    if not os.path.exists(DAYS_PATH):
        return None
    data = load_json(DAYS_PATH)
    days = {}
    for number, entry in (data.get("trains") or {}).items():
        text = (entry.get("text") or "").strip()
        marks = set()
        for value in entry.get("dates") or []:
            try:
                month, day = str(value).split("-")
                month, day = int(month), int(day)
            except (TypeError, ValueError):
                continue
            if 1 <= month <= 12 and 1 <= day <= 31:
                marks.add(month * 100 + day)
        weekdays = set()
        for value in entry.get("wk") or []:
            try:
                weekday = int(value)
            except (TypeError, ValueError):
                continue
            if 1 <= weekday <= 7:
                weekdays.add(weekday)
        if text or marks or weekdays:
            days[number] = {
                "dy": text,
                "dm": sorted(marks),
                "dw": sorted(weekdays),
            }
    return days


def annotate(train, days):
    """Insert ``dy``/``dm``/``dw`` after ``z``; the rest of the key order is untouched."""
    entry = days.get(train["n"]) if days else None
    if not entry:
        return train
    out = {key: train[key] for key in ("n", "r", "d", "z")}
    if entry["dy"]:
        out["dy"] = entry["dy"]
    if entry["dm"]:
        out["dm"] = entry["dm"]
    if entry["dw"]:
        out["dw"] = entry["dw"]
    out["s"] = train["s"]
    return out


# --------------------------------------------------------------------------
# Stations
# --------------------------------------------------------------------------

def load_stations():
    entries = load_json(STATIONS_PATH)
    return {entry["name"]: entry for entry in entries}


def infer_zones(trains, known):
    """Zone for every stop name missing from ``known``.

    Each occurrence votes with the zone of the nearest known stop on the same
    train; a train with no known stop votes with its own template zone.  The
    strongest-weighted neighbour wins, ties fall back to frequency and name.
    """
    scores = {}
    counts = {}
    reasons = {}
    for train in trains:
        stops = train["s"]
        known_indices = [i for i, stop in enumerate(stops) if stop["n"] in known]
        for index, stop in enumerate(stops):
            name = stop["n"]
            if name in known:
                continue
            if known_indices:
                nearest = min(known_indices, key=lambda j: (abs(j - index), j))
                zone = known[stops[nearest]["n"]]["timeZoneID"]
                weight = 1.0 / (1.0 + abs(nearest - index))
                source = "neighbour"
            else:
                zone = train["z"]
                weight = 0.01
                source = "template"
            if not zone:
                continue
            scores.setdefault(name, {})
            scores[name][zone] = scores[name].get(zone, 0.0) + weight
            counts.setdefault(name, {})
            counts[name][zone] = counts[name].get(zone, 0) + 1
            reasons.setdefault(name, {}).setdefault(zone, source)

    zones = {}
    for name, bucket in scores.items():
        best = sorted(
            bucket,
            key=lambda zone: (-bucket[zone], -counts[name][zone], zone),
        )[0]
        zones[name] = best
    return zones, reasons


def merge_stations(trains, known):
    zones, reasons = infer_zones(trains, known)
    added = []
    for name, zone in zones.items():
        if name in known:
            continue
        known[name] = {"name": name, "timeZoneID": zone, "esr": None}
        added.append((name, zone, reasons.get(name, {}).get(zone, "neighbour")))

    entries = sorted(known.values(), key=lambda entry: entry["name"])
    return entries, added


# --------------------------------------------------------------------------
# Writing
# --------------------------------------------------------------------------

def write_json(path, payload):
    text = json.dumps(payload, ensure_ascii=False, separators=(",", ":")) + "\n"
    with open(path, "w", encoding="utf-8") as fh:
        fh.write(text)
    return text


def md5(text):
    import hashlib
    return hashlib.md5(text.encode("utf-8")).hexdigest()


def main():
    real = load_json(REAL_PATH)
    tutu = real.get("trains") or []
    authored, authored_numbers = load_authored_templates()

    dropped = []
    merged = {}

    for train in tutu:
        normalised = normalise_train(train)
        reason = validate(normalised)
        if reason:
            dropped.append((normalised["n"], "tutu: " + reason))
            continue
        merged[normalised["n"]] = (normalised, "tutu")

    for train in authored:
        normalised = normalise_train(train)
        reason = validate(normalised)
        if reason:
            dropped.append((normalised["n"], "authored: " + reason))
            continue
        if normalised["n"] in merged:
            dropped.append((
                normalised["n"],
                "authored duplicate, tutu template kept",
            ))
            continue
        merged[normalised["n"]] = (normalised, "authored")

    trains = [entry[0] for entry in merged.values()]
    trains.sort(key=sort_key)

    numbers = [train["n"] for train in trains]
    if len(numbers) != len(set(numbers)):
        raise SystemExit("duplicate train numbers after merge")

    for train in trains:
        reason = validate(train)
        if reason:
            raise SystemExit("invalid train slipped through: %s %s" % (train["n"], reason))

    days = load_days()
    if days is not None:
        trains = [annotate(train, days) for train in trains]

    stations, added = merge_stations(trains, load_stations())

    schedules_text = write_json(SCHEDULES_PATH, {"v": 1, "trains": trains})
    stations_text = write_json(STATIONS_PATH, stations)

    stops = sum(len(train["s"]) for train in trains)
    names = set()
    for train in trains:
        for stop in train["s"]:
            names.add(stop["n"])
    catalog = {entry["name"] for entry in stations}

    print("tutu templates        : %d" % len(tutu))
    print("authored templates    : %d %s" % (len(authored), sorted(authored_numbers)))
    print("merged templates      : %d" % len(trains))
    if days is not None:
        annotated = sum(1 for train in trains if "dm" in train or "dw" in train)
        dated = sum(1 for train in trains if "dm" in train)
        weekly = sum(1 for train in trains if "dw" in train)
        print("day annotations       : %d / %d trains (dates %d, weekdays %d)"
              % (annotated, len(trains), dated, weekly))
    print("stops                 : %d (unique names %d)" % (stops, len(names)))
    print("stations              : %d (added %d)" % (len(stations), len(added)))
    print("unresolved stops      : %d %s"
          % (len(names - catalog), sorted(names - catalog)[:10]))
    print("schedules bytes/md5   : %d / %s"
          % (os.path.getsize(SCHEDULES_PATH), md5(schedules_text)))
    print("stations bytes/md5    : %d / %s"
          % (os.path.getsize(STATIONS_PATH), md5(stations_text)))
    print("dropped during merge  : %d" % len(dropped))
    for number, reason in dropped:
        print("  %s — %s" % (number, reason))
    return 0


if __name__ == "__main__":
    sys.exit(main())
