#!/usr/bin/env python3
"""Resolve the bundled timetable's last departure days from the Yandex Rasp API.

What it does
------------
1. Reads the unique *origin* stations from
   ``Packages/Core/Sources/Core/Resources/schedules.json`` (the first stop of
   every train, 67 names today).
2. Resolves every name to a Yandex station code through
   ``/v3.0/stations_list/`` (34 MB, reused for 30 days).
3. Fetches ``/v3.0/schedule/`` once per resolved station code and keeps the
   raw body in ``Tools/.cache/days/schedule-<code>.json``; that cache never
   expires, so a rerun costs zero requests.
4. Matches the ``thread.number`` of every needed train and parses the human
   ``days`` string: explicit dates («28, 30 мая, 1, 3 июня», «только 31
   декабря, 4, 8 января», «по чётным») into year-less ``MM-DD`` pairs, and
   weekday patterns («чт, вс», «пт, вс по 13.12», «ежедневно») into ISO
   weekday numbers 1–7.
5. Writes ``Tools/train_days.json``::

       {"generated": "2026-12-04",
        "trains": {"047Ж": {"text": "28, 30 мая, …",
                            "dates": ["05-28", "05-30", "06-01", …],
                            "wk": [4, 7]}}}

The API key is read from ``YANDEX_RASP_KEY`` or, when unset, from
``/root/.secrets/yandex-rasp.key`` (mode 600). It is never printed, logged or
written anywhere under the repository.

Only the Python standard library is used.  ``--max-requests`` (default 400)
is a hard cap on real network calls: an already-cached response never counts.

Usage::

    python3 Tools/fetch_days.py [--max-requests 400]
"""

from __future__ import annotations

import argparse
import calendar
import hashlib
import json
import os
import re
import sys
import time
import unicodedata
import urllib.error
import urllib.parse
import urllib.request
from datetime import datetime, timezone

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SCHEDULES_PATH = os.path.join(
    ROOT, "Packages", "Core", "Sources", "Core", "Resources", "schedules.json"
)
TOOLS_DIR = os.path.dirname(os.path.abspath(__file__))
CACHE_DIR = os.path.join(TOOLS_DIR, ".cache", "days")
STATIONS_LIST_PATH = os.path.join(CACHE_DIR, "stations_list.json")
OUT_PATH = os.path.join(TOOLS_DIR, "train_days.json")
SECRET_PATH = "/root/.secrets/yandex-rasp.key"

BASE = "https://api.rasp.yandex.net/v3.0"
USER_AGENT = "journey-days/1.0 (offline timetable generator)"
TIMEOUT = 60
STATIONS_LIST_MAX_AGE = 30 * 24 * 60 * 60  # seconds

# Instruction: prefer real boarding points over platforms; a bus stop is not
# a railway station and never resolves a timetable origin.
STATION_TYPE_RANK = {"station": 0, "train_station": 1, "platform": 2}

MONTHS = {
    "января": 1,
    "февраля": 2,
    "марта": 3,
    "апреля": 4,
    "мая": 5,
    "июня": 6,
    "июля": 7,
    "августа": 8,
    "сентября": 9,
    "октября": 10,
    "ноября": 11,
    "декабря": 12,
}


class BudgetExhausted(Exception):
    """Raised before a network call that would exceed --max-requests."""


class Budget:
    def __init__(self, cap):
        self.cap = max(0, cap)
        self.used = 0

    def take(self):
        if self.used >= self.cap:
            raise BudgetExhausted()
        self.used += 1


# --------------------------------------------------------------------------
# Key and HTTP
# --------------------------------------------------------------------------

def read_key():
    key = os.environ.get("YANDEX_RASP_KEY", "").strip()
    if key:
        return key
    try:
        with open(SECRET_PATH, encoding="utf-8") as fh:
            key = fh.read().strip()
    except FileNotFoundError:
        key = ""
    if not key:
        sys.stderr.write(
            "Yandex Rasp API key not found.\n"
            "Export YANDEX_RASP_KEY or place the key in %s (mode 600).\n"
            % SECRET_PATH
        )
        sys.exit(2)
    return key


def http_bytes(path, params, key, budget):
    """GET an API path, never leaking the key into errors or output."""
    budget.take()
    query = dict(params)
    query.update({"apikey": key, "lang": "ru_RU", "format": "json"})
    url = BASE + path + "?" + urllib.parse.urlencode(query)
    request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    try:
        with urllib.request.urlopen(request, timeout=TIMEOUT) as response:
            return response.read()
    except urllib.error.HTTPError as error:
        raise RuntimeError("HTTP %s on %s" % (error.code, path))
    except urllib.error.URLError as error:
        raise RuntimeError("network error on %s: %s" % (path, error.reason))


def load_stations_list(key, budget, stats):
    """Parsed stations_list, reused while the cache is younger than 30 days."""
    fresh = False
    if os.path.exists(STATIONS_LIST_PATH):
        age = time.time() - os.path.getmtime(STATIONS_LIST_PATH)
        fresh = age < STATIONS_LIST_MAX_AGE
        stats["stations_cache_age_days"] = age / 86400.0

    if fresh:
        stats["stations_source"] = "cache"
        with open(STATIONS_LIST_PATH, encoding="utf-8") as fh:
            return json.load(fh)

    try:
        raw = http_bytes("/stations_list/", {}, key, budget)
        stats["stations_source"] = "fetched"
        os.makedirs(CACHE_DIR, exist_ok=True)
        with open(STATIONS_LIST_PATH, "wb") as fh:
            fh.write(raw)
        return json.loads(raw.decode("utf-8"))
    except (RuntimeError, BudgetExhausted) as error:
        if os.path.exists(STATIONS_LIST_PATH):
            sys.stderr.write("stations_list refresh failed (%s); using stale cache\n" % error)
            stats["stations_source"] = "stale-cache"
            with open(STATIONS_LIST_PATH, encoding="utf-8") as fh:
                return json.load(fh)
        raise


# --------------------------------------------------------------------------
# Station name resolution
# --------------------------------------------------------------------------

def fold(text):
    """Lowercase, ё→е, punctuation dropped — the same idea as the Swift catalog."""
    text = unicodedata.normalize("NFKC", str(text))
    text = text.lower().replace("ё", "е")
    text = "".join(ch if (ch.isalnum() or ch.isspace()) else " " for ch in text)
    return " ".join(text.split())


def build_station_index(payload):
    index = {}
    for country in payload.get("countries") or []:
        country_title = country.get("title") or ""
        for region in country.get("regions") or []:
            region_title = region.get("title") or ""
            for settlement in region.get("settlements") or []:
                settlement_title = settlement.get("title") or ""
                for station in settlement.get("stations") or []:
                    title = station.get("title") or ""
                    codes = station.get("codes") or {}
                    code = codes.get("yandex_code")
                    if not title or not code:
                        continue
                    record = {
                        "title": title,
                        "type": station.get("station_type") or "",
                        "code": str(code),
                        "esr": codes.get("esr_code"),
                        "settlement": settlement_title,
                        "region": region_title,
                        "country": country_title,
                    }
                    index.setdefault(fold(title), []).append(record)
    return index


def rank_pool(pool):
    return sorted(
        pool,
        key=lambda c: (
            STATION_TYPE_RANK.get(c["type"], 9),
            c["country"],
            c["region"],
            c["settlement"],
            c["code"],
        ),
    )


def find_unique(index, predicate):
    """The single rail station with an esr code whose folded title matches."""
    hits = {}
    for title, candidates in index.items():
        if not predicate(title):
            continue
        for candidate in candidates:
            if candidate["type"] in STATION_TYPE_RANK and candidate.get("esr"):
                hits[candidate["code"]] = candidate
    if len(hits) == 1:
        return next(iter(hits.values()))
    return None


# Our catalogue name → a fragment of the Yandex title.  Yandex renames
# terminals and abbreviates «Пассажирский» as «Пасс.»; exact folding cannot
# bridge those, so each case is listed explicitly.  The fragment only has to
# occur in one esr-coded rail station title, which keeps the match unique.
ALIASES = {
    "Москва-Казанская": "Казанский вокзал",
    "Москва-Павелецкая": "Павелецкий вокзал",
    "Москва-Курская": "Курский вокзал",
    "Москва-Ленинградская": "Ленинградский вокзал",
    "Москва-Ярославская": "Ярославский вокзал",
    "Москва-Белорусская": "Белорусский вокзал",
    "Москва-Киевская": "Киевский вокзал",
    "Москва-Восточная": "Восточный вокзал",
    "Астрахань": "Астрахань-1",
    "Екатеринбург-Пассажирский": "Екатеринбург-Пасс.",
    "Иркутск-Пассажирский": "Иркутск-Пасс.",
    "Казань-Пассажирская": "Казань-Пасс.",
    "Киров": "Киров-Пасс.",
    "Красноярск-Пассажирский": "Красноярск-Пасс.",
    "Магнитогорск-Пассажирский": "Магнитогорск-Пасс.",
    "Нижневартовск": "Нижневартовск-1",
    "Нижний Новгород-Московский": "Нижний Новгород (Московский вокзал)",
    "Санкт-Петербург-Главный": "Санкт-Петербург (Московский вокзал)",
    "Саранск": "Саранск-1",
    "Саратов-1": "Саратов-1-Пасс.",
    "Симферополь": "Симферополь-Пасс.",
    "Сириус": "Сириус (Имеретинский курорт)",
    "Сириус (Олимпийский Парк)": "Сириус (Имеретинский курорт)",
    "Ташкент Пасс Центр.": "Ташкент-Центральный",
    "Ульяновск-Центральный": "Ульяновск-Центр.",
}
ALIASES_FOLDED = {fold(name): fragment for name, fragment in ALIASES.items()}


def resolve_station(name, index):
    """Best Yandex station for ``name`` plus an ambiguity flag and match source.

    Order: exact folded title, explicit alias fragment, a trailing ``-1``/``-2``
    suffix dropped once, then a unique esr-coded station whose folded title
    starts or ends with the folded query.  Candidates are ranked by station
    type, then by a deterministic administrative key.
    """
    key = fold(name)
    candidates = index.get(key, [])
    rail = [c for c in candidates if c["type"] in STATION_TYPE_RANK]
    if rail:
        pool = rank_pool(rail)
        return pool[0], len(pool) > 1, "exact"

    fragment = ALIASES.get(name) or ALIASES_FOLDED.get(key)
    if fragment:
        folded_fragment = fold(fragment)
        record = find_unique(
            index,
            lambda title: folded_fragment in title,
        )
        if record is not None:
            return record, False, "alias:%s" % fragment

    stripped = re.sub(r"-\d+$", "", name.strip())
    if stripped and stripped != name.strip():
        candidates = index.get(fold(stripped), [])
        rail = [c for c in candidates if c["type"] in STATION_TYPE_RANK]
        if rail:
            pool = rank_pool(rail)
            return pool[0], len(pool) > 1, "suffix-strip"

    record = find_unique(
        index,
        lambda title: title.startswith(key) or title.endswith(key),
    )
    if record is not None:
        return record, False, "prefix/suffix"

    return None, False, ""


# --------------------------------------------------------------------------
# Days parsing
# --------------------------------------------------------------------------

def all_days():
    """Every MM-DD of a non-leap year (Feb 29 is never a running day)."""
    days = set()
    for month in range(1, 13):
        for day in range(1, calendar.monthrange(2001, month)[1] + 1):
            days.add("%02d-%02d" % (month, day))
    return days


def _tokens(text):
    text = text.lower().replace("ё", "е").replace("…", " ").replace("...", " ")
    return [part.strip() for part in re.split(r"[,;]|\s+и\s+", text) if part.strip()]


def parse_day_tokens(text):
    """Year-less ``MM-DD`` set from «28, 30 мая, 1 июня»-style text.

    Numbers before a month name belong to it; numbers after the last month
    name belong to the last month seen («только 31 декабря, 4, 8 января»).
    Numbers with no month at all are discarded — without a month they cannot
    become a date.
    """
    dates = set()
    month = None
    pending = []
    for token in _tokens(text):
        for word in re.findall(r"[0-9a-zа-я]+", token):
            if word.isdigit():
                pending.append(int(word))
            elif word in MONTHS:
                month = MONTHS[word]
                for day in pending:
                    if 1 <= day <= calendar.monthrange(2001, month)[1]:
                        dates.add("%02d-%02d" % (month, day))
                pending = []
    if month is not None:
        for day in pending:
            if 1 <= day <= calendar.monthrange(2001, month)[1]:
                dates.add("%02d-%02d" % (month, day))
    return dates


def parse_days(text):
    """``days`` string → (``MM-DD`` set, ISO weekday set).

    Explicit dates («28, 30 мая, 1 июня», «только 31 декабря, 4 января») go
    to the first set; recurring weekday patterns («чт, вс», «пт, вс по 13.12»)
    to the second.  «Ежедневно» means all seven weekdays.  Start/end bounds in
    weekday patterns are ignored because the output is year-less: the weekday
    set is the year-round model, not a single schedule horizon.
    """
    if not text:
        return set(), set()
    normalized = text.lower().replace("ё", "е")
    if "ежедневн" in normalized:
        return set(), set(range(1, 8))

    weekdays = weekday_tokens(normalized)
    if re.search(r"по\s+неч[её]тн", normalized):
        return {d for d in all_days() if int(d[3:]) % 2 == 1}, weekdays
    if re.search(r"по\s+ч[её]тн", normalized):
        return {d for d in all_days() if int(d[3:]) % 2 == 0}, weekdays
    return parse_day_tokens(normalized), weekdays


WEEKDAYS = {"пн": 1, "вт": 2, "ср": 3, "чт": 4, "пт": 5, "сб": 6, "вс": 7}


def weekday_tokens(text):
    """ISO weekdays named in a ``days`` string: «чт, вс», «по будням»."""
    found = set()
    for token in _tokens(text):
        for word in re.findall(r"[а-я]+", token):
            if word in WEEKDAYS:
                found.add(WEEKDAYS[word])
    if re.search(r"по\s+будн", text):
        found |= {1, 2, 3, 4, 5}
    if re.search(r"по\s+выходн", text):
        found |= {6, 7}
    return found


# --------------------------------------------------------------------------
# Scheduling
# --------------------------------------------------------------------------

def normalize_number(raw):
    return "".join(ch for ch in str(raw).upper() if ch.isalnum())


def load_schedules():
    with open(SCHEDULES_PATH, encoding="utf-8") as fh:
        return json.load(fh)


def schedule_cache_path(code):
    safe = re.sub(r"[^0-9A-Za-z]+", "_", str(code))
    return os.path.join(CACHE_DIR, "schedule-%s.json" % safe)


def load_schedule(code, key, budget, stats):
    path = schedule_cache_path(code)
    if os.path.exists(path):
        try:
            with open(path, encoding="utf-8") as fh:
                stats["schedule_cached"] += 1
                return json.load(fh)
        except ValueError:
            stats["schedule_cached"] += 1  # corrupt file: refetch below
    try:
        raw = http_bytes("/schedule/", {"station": code, "transport_types": "train"}, key, budget)
    except RuntimeError as error:
        stats["schedule_failed"].append((code, str(error)))
        return None
    os.makedirs(CACHE_DIR, exist_ok=True)
    with open(path, "wb") as fh:
        fh.write(raw)
    stats["schedule_fetched"] += 1
    return json.loads(raw.decode("utf-8"))


def md5(path):
    digest = hashlib.md5()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--max-requests", type=int, default=400,
                        help="hard cap on real API calls (default 400)")
    args = parser.parse_args(argv)

    key = read_key()
    budget = Budget(args.max_requests)

    schedules = load_schedules()
    trains = schedules.get("trains") or []
    origins = []
    seen = set()
    for train in trains:
        stops = train.get("s") or []
        if stops:
            name = stops[0].get("n")
            if name and name not in seen:
                seen.add(name)
                origins.append(name)

    needed = {}
    for train in trains:
        needed.setdefault(normalize_number(train.get("n")), train.get("n"))

    stats = {
        "stations_source": "",
        "stations_cache_age_days": None,
        "schedule_fetched": 0,
        "schedule_cached": 0,
        "schedule_failed": [],
    }

    stations_payload = load_stations_list(key, budget, stats)
    index = build_station_index(stations_payload)

    resolved = {}
    unresolved = []
    ambiguous = []
    alias_matches = []
    for name in origins:
        record, is_ambiguous, source = resolve_station(name, index)
        if record is None:
            unresolved.append(name)
            continue
        resolved[name] = record
        if is_ambiguous:
            ambiguous.append((name, record["title"], record["code"]))
        if source != "exact":
            alias_matches.append((name, record["title"], source))

    # One schedule request per distinct code.
    codes = []
    code_to_names = {}
    for name, record in resolved.items():
        code = record["code"]
        if code not in code_to_names:
            codes.append(code)
        code_to_names.setdefault(code, []).append(name)

    collected = {}  # normalized number -> {"texts", "dates", "weekdays"}
    unparsed = []
    budget_exhausted = False

    for code in codes:
        try:
            payload = load_schedule(code, key, budget, stats)
        except BudgetExhausted:
            budget_exhausted = True
            break
        if payload is None:
            continue
        for item in payload.get("schedule") or []:
            thread = item.get("thread") or {}
            number = thread.get("number") or ""
            normalized = normalize_number(number)
            if normalized not in needed:
                continue
            text = (item.get("days") or "").strip()
            dates, weekdays = parse_days(text)
            bucket = collected.setdefault(
                normalized, {"texts": [], "dates": set(), "weekdays": set()}
            )
            if text and text not in bucket["texts"]:
                bucket["texts"].append(text)
            bucket["dates"] |= dates
            bucket["weekdays"] |= weekdays
            if text and not dates and not weekdays:
                unparsed.append((number, text))

    # Thread numbers must keep the spelling the catalogue uses.
    output = {}
    for normalized, bucket in collected.items():
        if not bucket["dates"] and not bucket["weekdays"]:
            continue
        number = needed.get(normalized, normalized)
        entry = {
            "text": "; ".join(bucket["texts"]),
            "dates": sorted(bucket["dates"]),
        }
        if bucket["weekdays"]:
            entry["wk"] = sorted(bucket["weekdays"])
        output[number] = entry

    payload = {
        "generated": datetime.now(timezone.utc).strftime("%Y-%m-%d"),
        "trains": {number: output[number] for number in sorted(output)},
    }
    text = json.dumps(payload, ensure_ascii=False, indent=2, sort_keys=True) + "\n"
    with open(OUT_PATH, "w", encoding="utf-8") as fh:
        fh.write(text)

    total = len(trains)
    matched = len(output)
    print("requests used         : %d / %d" % (budget.used, budget.cap))
    age = stats["stations_cache_age_days"]
    age_text = " (%.1f d old)" % age if age is not None else ""
    print("stations_list         : %s%s" % (stats["stations_source"], age_text))
    print("stations resolved     : %d / %d" % (len(resolved), len(origins)))
    if unresolved:
        print("unresolved            : %d %s" % (len(unresolved), sorted(unresolved)))
    if alias_matches:
        print("alias/secondary       : %d" % len(alias_matches))
        for name, title, source in alias_matches[:30]:
            print("  %s -> %s [%s]" % (name, title, source))
    if ambiguous:
        print("ambiguous (first pick): %d" % len(ambiguous))
        for name, title, code in ambiguous[:10]:
            print("  %s -> %s [%s]" % (name, title, code))
    print("schedule requests     : fetched %d, cached %d, failed %d"
          % (stats["schedule_fetched"], stats["schedule_cached"],
             len(stats["schedule_failed"])))
    if stats["schedule_failed"]:
        for code, error in stats["schedule_failed"][:5]:
            print("  station %s: %s" % (code, error))
    if budget_exhausted:
        print("WARNING               : request cap reached, some stations skipped")
    print("trains matched        : %d / %d (explicit dates %d, weekdays %d)"
          % (matched, total,
             sum(1 for entry in output.values() if entry["dates"]),
             sum(1 for entry in output.values() if entry.get("wk"))))
    if unparsed:
        print("unparsed days strings : %d" % len(unparsed))
        for number, text in unparsed[:5]:
            print("  %s: %s" % (number, text))
    print("train_days bytes/md5  : %d / %s" % (os.path.getsize(OUT_PATH), md5(OUT_PATH)))
    print("sample entries        :")
    for number in list(sorted(output))[:5]:
        entry = output[number]
        preview = ", ".join(entry["dates"][:6])
        weekdays = entry.get("wk")
        suffix = " wk=%s" % weekdays if weekdays else ""
        print("  %s: %s -> %s%s%s" % (
            number, entry["text"], preview,
            " …" if len(entry["dates"]) > 6 else "",
            suffix,
        ))
    return 0


if __name__ == "__main__":
    sys.exit(main())
