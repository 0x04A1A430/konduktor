#!/usr/bin/env python3
"""Build the bundled train timetable from tutu.ru.

For every station in the input list the script resolves the station page on
tutu.ru (through the site's own suggestion API + 301 redirect), reads the
station board, then opens the route page of every train found and turns its
stop table into the compact envelope the iOS app already understands::

    {"v":1,"trains":[{"n","r","d","z","s":[{"n","a","d","t","p"}]}]}

Only the Python standard library is used.  Every response body is cached
under /tmp/tutu-cache/<sha1(url)>.html, so a second run works offline.

Usage:
    python3 Tools/fetch_tutu.py --stations <file> --out <file>

<file> may be a plain text file (one name per line), a JSON array of names or
objects, or simply a comma separated list of station names.
"""

from __future__ import annotations

import argparse
import difflib
import hashlib
import html as htmllib
import json
import os
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from datetime import datetime, timedelta
from zoneinfo import ZoneInfo

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
STATIONS_JSON = os.path.join(ROOT, "Packages/Core/Sources/Core/Resources/stations.json")
CACHE_DIR = "/tmp/tutu-cache"
BASE = "https://www.tutu.ru"

USER_AGENT = (
    "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
)
HEADERS = {
    "User-Agent": USER_AGENT,
    "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
    "Accept-Language": "ru-RU,ru;q=0.9,en;q=0.8",
}

TIMEOUT = 25
RETRIES = 2
DELAY = 1.2
MAX_CONSECUTIVE_FAILURES = 5

DEFAULT_STATIONS = [
    "Саратов-1", "Балаково", "Вольск-1", "Вольск-2", "Сенная", "Аткарск",
    "Ртищево-1", "Балашов-Пассажирский", "Калининск-Саратовский", "Пугачёвск",
    "Ершов", "Красный Кут", "Новоузенск", "Маркс", "Энгельс-1", "Хвалынск",
    "Татищево", "Озинки", "Дергачи", "Степное", "Мокроус", "Питерка",
    "Александров-Гай", "Аркадак", "Тамала", "Умёт", "Кирсанов", "Тамбов-1",
    "Мичуринск-Воронежский", "Ряжск-1", "Рязань-1", "Москва-Павелецкая",
    "Москва-Казанская", "Пенза-1", "Самара", "Волгоград-1",
    "Ульяновск-Центр-1", "Астрахань-1", "Сызрань-1",
]

# Alternative queries tried when the suggestion API finds nothing for a name.
SEARCH_ALIASES = {
    "Москва-Павелецкая": ["Павелецкий вокзал", "Москва Павелецкая"],
    "Москва-Казанская": ["Казанский вокзал", "Москва Казанская"],
    "Москва-Курская": ["Курский вокзал"],
    "Москва-Ленинградская": ["Ленинградский вокзал"],
    "Москва-Ярославская": ["Ярославский вокзал"],
    "Москва-Белорусская": ["Белорусский вокзал"],
    "Москва-Киевская": ["Киевский вокзал"],
}

# Stop names tutu prints differently from the app's station catalogue.
STOP_ALIASES = {
    "Павелец-1-Тульский": "Павелец-Тульский",
    "Мичуринск-Уральский": "Мичуринск-Воронежский",
    "Александров Гай": "Александров-Гай",
    "Саратов-1 Пасс.": "Саратов-1",
    "Балашов-Пасс.": "Балашов-Пассажирский",
    "Балашов": "Балашов-Пассажирский",
    "Москва Павелецкая": "Москва-Павелецкая",
    "Москва Казанская": "Москва-Казанская",
    "Москва Курская": "Москва-Курская",
    "Москва Ленинградская": "Москва-Ленинградская",
    "Москва Ярославская": "Москва-Ярославская",
    "Москва Белорусская": "Москва-Белорусская",
    "Москва Киевская": "Москва-Киевская",
    "Армавир Ростовский": "Армавир-1-Ростовский",
    "Армавир Туапсинский": "Армавир-2-Туапсинский",
    "Ростов Великий": "Ростов-Ярославский",
}

STOP_SUFFIXES = ("пасс.", "пасс", "пассажирский", "пассажирская", "сорт.", "сорт")

# Railway abbreviations tutu prints in stop tables.
ABBREVIATIONS = {
    "пасс": ("пассажирский", "пассажирская"),
    "главн": ("главный", "главная"),
    "центр": ("центральный", "центральная"),
    "моск": ("московский", "московская"),
    "сорт": ("сортировочный", "сортировочная"),
    "тов": ("товарный", "товарная"),
}

# --------------------------------------------------------------------------
# HTTP + cache
# --------------------------------------------------------------------------

_final_urls_path = os.path.join(CACHE_DIR, "_final_urls.json")
_final_urls: dict[str, str] = {}
_consecutive_failures = 0
_request_count = 0


def _load_final_urls() -> None:
    global _final_urls
    try:
        with open(_final_urls_path, encoding="utf-8") as fh:
            _final_urls = json.load(fh)
    except (OSError, ValueError):
        _final_urls = {}


def _save_final_urls() -> None:
    try:
        tmp = _final_urls_path + ".tmp"
        with open(tmp, "w", encoding="utf-8") as fh:
            json.dump(_final_urls, fh, ensure_ascii=False)
        os.replace(tmp, _final_urls_path)
    except OSError:
        pass


def _cache_path(url: str) -> str:
    return os.path.join(CACHE_DIR, hashlib.sha1(url.encode("utf-8")).hexdigest() + ".html")


class Blocked(Exception):
    """tutu.ru answered with 403 or a captcha page."""


def fetch(url: str) -> tuple[int, str, str]:
    """Return (status, final_url, body) for ``url``, using the disk cache."""
    global _consecutive_failures, _request_count

    os.makedirs(CACHE_DIR, exist_ok=True)
    path = _cache_path(url)
    if os.path.exists(path):
        with open(path, encoding="utf-8", errors="replace") as fh:
            body = fh.read()
        return 200, _final_urls.get(url, url), body

    last_error = None
    for attempt in range(RETRIES + 1):
        if _request_count:
            time.sleep(DELAY)
        _request_count += 1
        req = urllib.request.Request(url, headers=HEADERS)
        try:
            with urllib.request.urlopen(req, timeout=TIMEOUT) as resp:
                raw = resp.read()
                final = resp.geturl()
                status = resp.status
        except urllib.error.HTTPError as exc:
            status = exc.code
            final = url
            raw = b""
            if status == 404:
                return 404, url, ""
            last_error = f"HTTP {status}"
            _consecutive_failures += 1
            if _consecutive_failures >= MAX_CONSECUTIVE_FAILURES:
                raise Blocked(f"{url} -> {last_error}")
            time.sleep(DELAY)
            continue
        except (urllib.error.URLError, TimeoutError, OSError) as exc:
            last_error = f"{type(exc).__name__}: {exc}"
            _consecutive_failures += 1
            if _consecutive_failures >= MAX_CONSECUTIVE_FAILURES:
                raise Blocked(f"{url} -> {last_error}")
            time.sleep(DELAY)
            continue

        body = raw.decode("utf-8", errors="replace")
        if status == 403 or _looks_like_captcha(body):
            _consecutive_failures += 1
            if _consecutive_failures >= MAX_CONSECUTIVE_FAILURES:
                raise Blocked(f"{url} -> 403/captcha")
            last_error = "403/captcha"
            time.sleep(DELAY)
            continue

        _consecutive_failures = 0
        with open(path, "w", encoding="utf-8") as fh:
            fh.write(body)
        if final != url:
            _final_urls[url] = final
            _save_final_urls()
        return status, final, body

    raise Blocked(f"{url} -> {last_error}")


def _looks_like_captcha(body: str) -> bool:
    head = body[:4000].lower()
    return "captcha" in head or "подтвердите, что вы не робот" in head


def get_json(url: str):
    status, _, body = fetch(url)
    if status != 200:
        return None
    try:
        return json.loads(body)
    except ValueError:
        return None


# --------------------------------------------------------------------------
# Text helpers
# --------------------------------------------------------------------------

_FOLD_RE = re.compile(r"[^0-9a-zа-я]+")


def fold(text: str) -> str:
    text = text.replace("ё", "е").replace("Ё", "Е").lower()
    return _FOLD_RE.sub("", text)


def clean(text: str) -> str:
    text = htmllib.unescape(text or "").replace("\xa0", " ")
    return re.sub(r"\s+", " ", text).strip()


def strip_suffix(name: str) -> str:
    lowered = name.lower().rstrip("")
    for suffix in STOP_SUFFIXES:
        for separator in (" ", "-"):
            tail = separator + suffix
            if lowered.endswith(tail) and len(name) > len(tail):
                return name[: -len(tail)].strip()
    return name


def expand_abbreviations(name: str) -> list[str]:
    """`Ульяновск Центр.` -> [`Ульяновск Центральный`, ...]."""
    m = re.match(r"^(.*?[ \t\-–—])([А-Яа-яЁё]+)\.?$", name)
    if not m:
        return []
    head, tail = m.group(1), m.group(2).lower()
    return [head + variant.capitalize() for variant in ABBREVIATIONS.get(tail, ())]


def parse_clock(value):
    m = re.match(r"^(\d{1,2}):(\d{2})$", value or "")
    if not m:
        return None
    return int(m.group(1)) * 60 + int(m.group(2))


def parse_duration(value):
    if not value or value in {"–", "-", "—", ""}:
        return None
    total = 0
    found = False
    for amount, unit in re.findall(r"(\d+)\s*(д|ч|м)", value):
        total += int(amount) * {"д": 1440, "ч": 60, "м": 1}[unit]
        found = True
    return total if found else None


# --------------------------------------------------------------------------
# Station catalogue (for time zones and stop-name normalisation)
# --------------------------------------------------------------------------

class Catalogue:
    def __init__(self, path: str):
        with open(path, encoding="utf-8") as fh:
            entries = json.load(fh)
        self.exact: dict[str, str] = {}
        self.folded: dict[str, str] = {}
        self.zone: dict[str, str] = {}
        for entry in entries:
            name = entry["name"]
            self.exact.setdefault(name, name)
            self.folded.setdefault(fold(name), name)
            self.zone[name] = entry.get("timeZoneID") or "Europe/Moscow"
        self.fold_keys = list(self.folded)

    def _direct(self, name: str):
        if name in self.exact:
            return self.exact[name], "exact"
        key = fold(name)
        if key in self.folded:
            return self.folded[key], "folded"
        base = strip_suffix(name)
        if base != name:
            if base in self.exact:
                return self.exact[base], "suffix"
            if fold(base) in self.folded:
                return self.folded[fold(base)], "suffix"
        alias = STOP_ALIASES.get(name) or STOP_ALIASES.get(base)
        if alias:
            if alias in self.exact:
                return self.exact[alias], "alias"
            if fold(alias) in self.folded:
                return self.folded[fold(alias)], "alias"
        return None

    def _suffix_variant(self, name: str):
        """`Туапсе-Пасс.` -> `Туапсе-Пассажирская` when it is the only option."""
        base = fold(strip_suffix(name))
        if len(base) < 4:
            return None
        tail_re = re.compile(r"^(пассажирская|пассажирский|главный|центральная|центральный)$")
        hits = []
        for folded, canonical in self.folded.items():
            if not folded.startswith(base) or folded == base:
                continue
            if tail_re.match(folded[len(base):]):
                hits.append(canonical)
        if len(set(hits)) == 1:
            return self.exact[hits[0]], "suffix-variant"
        return None

    def resolve(self, raw: str) -> tuple[str | None, str]:
        """Return (catalogue name or None, how it was matched)."""
        name = clean(raw)
        found = self._direct(name)
        if found:
            return found

        # "Придача (Воронеж Южный)", "Иваново (ж/д вокзал)" carry a city hint
        # in parentheses that is not part of the station name.
        without_hint = re.sub(r"\s*\([^()]*\)\s*$", "", name).strip()
        if without_hint and without_hint != name:
            found = self._direct(without_hint)
            if found:
                return found
            found = self._suffix_variant(without_hint)
            if found:
                return found

        found = self._suffix_variant(name)
        if found:
            return found

        for variant in expand_abbreviations(name):
            found = self._direct(variant)
            if found:
                return found

        numbered = re.sub(r"-\d+$", "", name)
        if numbered != name:
            found = self._direct(numbered)
            if found:
                return found

        # Deliberately no similarity guessing: a wrongly matched stop would get
        # another station's time zone and coordinates.  Unmatched names are
        # kept verbatim and listed in the report instead.
        return None, "unmatched"

    def tz(self, name: str) -> str:
        return self.zone.get(name, "")


# --------------------------------------------------------------------------
# Station resolution
# --------------------------------------------------------------------------

def _suggest(name: str):
    url = f"{BASE}/suggest/railway_simple/?name={urllib.parse.quote(name)}"
    data = get_json(url)
    if isinstance(data, list):
        return [item for item in data if isinstance(item, dict) and item.get("id")]
    return []


def _score(target: str, value: str) -> float:
    ft, fv = fold(target), fold(value)
    if ft == fv:
        return 100.0
    score = 40.0 * difflib.SequenceMatcher(None, ft, fv).ratio()
    target_tokens = [fold(t) for t in re.split(r"[\s\-–—/]+", target) if fold(t)]
    value_tokens = [fold(t) for t in re.split(r"[\s\-–—/()]+", value) if fold(t)]
    for token in target_tokens:
        stem = token[:4]
        if len(stem) < 3:
            continue
        if any(v.startswith(stem) for v in value_tokens):
            score += 15.0
    if ft in fv:
        score += 20.0
    if fv and ft.startswith(fv) and len(fv) < len(ft):
        # `Александров` is not `Александров-Гай`: penalise truncated answers.
        score -= 25.0
    return score


TRANSLIT = {
    "а": "a", "б": "b", "в": "v", "г": "g", "д": "d", "е": "e", "ё": "e",
    "ж": "zh", "з": "z", "и": "i", "й": "j", "к": "k", "л": "l", "м": "m",
    "н": "n", "о": "o", "п": "p", "р": "r", "с": "s", "т": "t", "у": "u",
    "ф": "f", "х": "h", "ц": "c", "ч": "ch", "ш": "sh", "щ": "shch",
    "ъ": "", "ы": "y", "ь": "", "э": "e", "ю": "yu", "я": "ya",
}
TRANSLIT_VARIANTS = {
    "й": ("j", "i", "y"),
    "ы": ("y", "i"),
    "ю": ("yu", "u", "iu"),
    "я": ("ya", "ia"),
    "ё": ("e", "yo"),
    "е": ("e", "ye"),
}


def translit(name: str, variant: int) -> str:
    out = []
    for char in name.lower():
        if char in " -–—":
            out.append("-")
        elif char in TRANSLIT:
            choices = TRANSLIT_VARIANTS.get(char, (TRANSLIT[char],))
            out.append(choices[min(variant, len(choices) - 1)])
        elif char.isalnum():
            out.append(char)
    slug = re.sub(r"-+", "-", "".join(out)).strip("-")
    return slug[:1].upper() + slug[1:]


def slug_candidates(name: str) -> list[str]:
    bases = [name]
    base = strip_suffix(name)
    if base != name:
        bases.append(base)
    if "-" in name:
        bases.append(name.split("-")[0])
    slugs: list[str] = []
    for base in bases:
        for variant in range(3):
            slug = translit(base, variant)
            if slug and slug not in slugs:
                slugs.append(slug)
            for suffix in ("-1", "-2", "-Passazhirskiy"):
                if base.count("-") == 0:
                    candidate = slug + suffix
                    if candidate not in slugs:
                        slugs.append(candidate)
    return slugs


def candidates(name: str):
    """Yield candidate station pages: suggestion hits first, then slugs.

    ``trusted`` marks answers tutu itself gave for this exact name (or for one
    of the curated aliases); untrusted fallbacks must pass a strict name check
    before they are accepted.
    """
    queries = [name] + SEARCH_ALIASES.get(name, [])
    trusted_queries = {name, *SEARCH_ALIASES.get(name, [])}
    if "-" in name:
        queries.append(name.split("-")[0])
    queries.append(name.split()[0] if " " in name else name.split("-")[0])

    seen_queries: set[str] = set()
    seen_codes: set[str] = set()
    for query in queries:
        if query in seen_queries:
            continue
        seen_queries.add(query)
        items = _suggest(query)
        for item in sorted(items, key=lambda it: _score(name, it.get("value", "")), reverse=True):
            code = str(item["id"])
            if code in seen_codes:
                continue
            seen_codes.add(code)
            yield {
                "kind": "code",
                "code": code,
                "suggest": item.get("value", ""),
                "trusted": query in trusted_queries,
            }

    for slug in slug_candidates(name):
        yield {"kind": "slug", "slug": slug, "trusted": False}


def open_candidate(name: str, candidate: dict):
    if candidate["kind"] == "code":
        url = f"{BASE}/poezda/station_d.php?nnst={candidate['code']}"
        suggest = candidate["suggest"]
    else:
        url = f"{BASE}/poezda/{urllib.parse.quote(candidate['slug'])}"
        suggest = candidate["slug"]
    status, final, body = fetch(url)
    if status != 200 or not body:
        return None
    slug_url = final
    m = re.search(r'<link rel="canonical" href="([^"]+)"', body)
    if m:
        slug_url = htmllib.unescape(m.group(1))
    return {
        "target": name,
        "suggest": suggest,
        "url": slug_url,
        "slug": slug_url.rstrip("/").rsplit("/", 1)[-1],
        "body": body,
    }


# --------------------------------------------------------------------------
# Station board
# --------------------------------------------------------------------------

def parse_board(body: str) -> tuple[str, list[dict]]:
    """Return (station name, [{number, route, arrival, departure, hash}]).

    Two layouts exist on tutu.ru; both are handled.
    """
    m = re.search(r'<script id="__NEXT_DATA__"[^>]*>(.*?)</script>', body, re.S)
    if m:
        data = json.loads(m.group(1))
        page = data["props"]["pageProps"]
        station = clean(page.get("vkzInfo", {}).get("name", {}).get("nominative", ""))
        trains = []
        for item in page.get("timetable") or []:
            train = item.get("train") or {}
            route = train.get("route") or {}
            trains.append(
                {
                    "number": clean(train.get("number", "")),
                    "route": " — ".join(
                        part
                        for part in (
                            clean(route.get("arrival", {}).get("name", "")),
                            clean(route.get("departure", {}).get("name", "")),
                        )
                        if part
                    ),
                    "arrival": clean(item.get("arrivalDateTime") or ""),
                    "departure": clean(item.get("departureDateTime") or ""),
                    "hash": clean(train.get("hash", "")),
                }
            )
        return station, trains

    index = body.find("window.params=")
    if index < 0:
        return "", []
    data, _ = json.JSONDecoder().raw_decode(body[index + len("window.params="):])
    component = data.get("componentData") or {}
    station = clean(component.get("stationName", {}).get("nominative", ""))
    trains = []
    for item in component.get("trains") or []:
        times = item.get("times") or {}
        trains.append(
            {
                "number": clean(item.get("number", "")),
                "route": " — ".join(
                    part
                    for part in (
                        clean((item.get("departureStation") or {}).get("name", "")),
                        clean((item.get("arrivalStation") or {}).get("name", "")),
                    )
                    if part
                ),
                "arrival": clean(times.get("arrival", "")),
                "departure": clean(times.get("departure", "")),
                "hash": clean(item.get("hashId", "")),
            }
        )
    return station, trains


# --------------------------------------------------------------------------
# Route page
# --------------------------------------------------------------------------

_TD_RE = "<td[^>]*data-ti=\"%s\"[^>]*>(.*?)</td>"


def _cell(row: str, name: str) -> str:
    m = re.search(_TD_RE % name, row, re.S)
    if not m:
        return ""
    return clean(re.sub(r"<[^>]+>", " ", m.group(1)))


def parse_route(body: str) -> dict | None:
    h1 = re.search(r"<h1[^>]*>(.*?)</h1>", body, re.S)
    title = clean(re.sub(r"<[^>]+>", " ", h1.group(1))) if h1 else ""
    m = re.match(r"Маршрут поезда\s+(\S+)\s+(.+)$", title)
    if not m:
        return None
    number, route_title = clean(m.group(1)), clean(m.group(2))
    route_title = re.sub(r"\s+[—–-]\s+", " — ", route_title, count=1)

    rows = re.findall(r'<tr[^>]*data-ti="train-route-station-row"[^>]*>(.*?)</tr>', body, re.S)
    stops = []
    for row in rows:
        stops.append(
            {
                "name": _cell(row, "train-route-station-name"),
                "arrival": parse_clock(_cell(row, "train-route-arrival")),
                "departure": parse_clock(_cell(row, "train-route-departure")),
                "dwell": parse_duration(_cell(row, "train-route-dwell")),
                "km": _parse_km(_cell(row, "train-route-distance")),
                "travel": parse_duration(_cell(row, "train-route-travel-time")),
            }
        )
    stops = [stop for stop in stops if stop["name"]]
    if len(stops) < 2:
        return None
    return {"number": number, "route": route_title, "stops": stops}


def _parse_km(value: str):
    m = re.match(r"^(\d+)$", value or "")
    return int(m.group(1)) if m else None


def _zone_offset(zone: str, naive: datetime) -> int:
    try:
        tz = ZoneInfo(zone)
    except Exception:
        tz = ZoneInfo("Europe/Moscow")
    delta = naive.replace(tzinfo=tz).utcoffset() or timedelta()
    return int(delta.total_seconds() // 60)


def compute_offsets(stops: list[dict], zones: list[str]) -> tuple[list[dict], str]:
    """Attach ``a``/``d`` offsets (minutes from the first departure).

    Primary source: the cumulative "в пути" column, which is timezone
    independent.  Fallback: wall-clock differences corrected by the zone shift
    of each station.
    """
    if len(stops) < 2:
        return [], "empty"
    with_travel = sum(1 for stop in stops[1:] if stop["travel"] is not None)
    method = "travel" if with_travel >= max(1, len(stops) - 2) else "clock"
    out = []
    for index, stop in enumerate(stops):
        arrival = stop["arrival"]
        departure = stop["departure"]
        if method == "travel":
            if index == 0:
                a = None
                d = 0
            else:
                travel = stop["travel"]
                if travel is None:
                    travel = 0
                a = travel
                d = None if departure is None else travel + (stop["dwell"] or 0)
        else:
            a = d = None
        out.append({"name": stop["name"], "a": a, "d": d, "km": stop["km"]})

    if method == "clock":
        base = stops[0]["arrival"] if stops[0]["arrival"] is not None else stops[0]["departure"]
        base = base if base is not None else 0
        base_dt = datetime(2000, 1, 1) + timedelta(minutes=base)
        prev_local = base
        prev_zone = zones[0]
        prev_abs = 0
        for index, stop in enumerate(stops):
            for key, value in (("a", stop["arrival"]), ("d", stop["departure"])):
                if value is None:
                    continue
                if index == 0 and key == "d":
                    out[index]["d"] = 0
                    prev_local, prev_abs = value, 0
                    continue
                delta = value - prev_local
                prev_offset = _zone_offset(prev_zone, base_dt)
                zone = zones[index]
                cur_offset = _zone_offset(zone, base_dt)
                shift = cur_offset - prev_offset
                best = None
                for k in (-1, 0, 1, 2):
                    real = delta + 1440 * k - shift
                    if 0 <= real < 2880:
                        if best is None or real < best[1]:
                            best = (k, real)
                real = best[1] if best else max(0, delta - shift)
                prev_abs += real
                out[index][key] = prev_abs
                prev_local, prev_zone = value, zone

    return out, method


# --------------------------------------------------------------------------
# Validation
# --------------------------------------------------------------------------

def validate(train: dict) -> str | None:
    stops = train["s"]
    if len(stops) < 8:
        return f"only {len(stops)} stops"
    if not train["n"] or not train["r"]:
        return "empty number or route"
    if " " in train["n"]:
        return f"bad number {train['n']!r}"
    if stops[0]["a"] is not None:
        return "first stop has arrival"
    if stops[0]["d"] != 0:
        return "first departure is not 0"
    if stops[-1]["d"] is not None:
        return "last stop has departure"
    previous = -1
    for snapshot in stops:
        for key in ("a", "d"):
            value = snapshot[key]
            if value is None:
                continue
            if value < previous:
                return f"non-monotonic offset at {snapshot['n']} ({key}={value})"
            previous = value
        if snapshot["a"] is not None and snapshot["d"] is not None and snapshot["d"] < snapshot["a"]:
            return f"departure before arrival at {snapshot['n']}"
    return None


# --------------------------------------------------------------------------
# Main
# --------------------------------------------------------------------------

def load_stations(arg: str) -> list[str]:
    if arg and os.path.exists(arg):
        with open(arg, encoding="utf-8") as fh:
            text = fh.read()
        try:
            data = json.loads(text)
        except ValueError:
            return [line.strip() for line in text.splitlines() if line.strip() and not line.startswith("#")]
        names = []
        for item in data:
            if isinstance(item, str):
                names.append(item)
            elif isinstance(item, dict) and item.get("name"):
                names.append(item["name"])
        return names
    if arg:
        return [part.strip() for part in arg.split(",") if part.strip()]
    return list(DEFAULT_STATIONS)


def _names_agree(target: str, page_name: str) -> bool:
    if not page_name:
        return False
    ft, fp = fold(strip_suffix(target)), fold(strip_suffix(page_name))
    if not fp:
        return False
    if ft == fp or ft in fp or fp in ft:
        return True
    target_tokens = [fold(t) for t in re.split(r"[\s\-–—/]+", target) if len(fold(t)) >= 3]
    page_tokens = [fold(t) for t in re.split(r"[\s\-–—/()]+", page_name) if fold(t)]
    return any(any(p.startswith(t[:4]) for p in page_tokens) for t in target_tokens)


def _names_agree_strict(target: str, page_name: str) -> bool:
    """Every distinct part of the requested name must appear on the page.

    `Александров-Гай` must not silently resolve to `Александров`, while
    `Астрахань-1` may use the city page `Астрахань`.
    """
    if not page_name:
        return False
    ft, fp = fold(strip_suffix(target)), fold(strip_suffix(page_name))
    if not ft or not fp:
        return False
    if ft == fp:
        return True
    without_number = re.sub(r"-\d+$", "", target)
    if without_number != target and fold(without_number) == fp:
        return True
    target_tokens = [fold(t) for t in re.split(r"[\s\-–—/]+", target) if fold(t)]
    page_tokens = [fold(t) for t in re.split(r"[\s\-–—/()]+", page_name) if fold(t)]
    if not target_tokens:
        return False
    for token in target_tokens:
        if token.isdigit():
            if token not in page_tokens:
                return False
            continue
        if len(token) < 3:
            continue
        if not any(candidate.startswith(token[:4]) for candidate in page_tokens):
            return False
    return True


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--stations", default="", help="station list file (or comma separated names)")
    parser.add_argument("--out", default=os.path.join(
        ROOT, "Packages/Core/Sources/Core/Resources/real_trains.json"))
    parser.add_argument("--report", default=os.path.join(ROOT, "Tools/tutu_report.md"))
    parser.add_argument("--limit", type=int, default=0, help="debug: cap the number of route pages")
    args = parser.parse_args(argv)

    _load_final_urls()
    catalogue = Catalogue(STATIONS_JSON)
    targets = load_stations(args.stations)

    report = {
        "stations": [],
        "unresolved": [],
        "trains_per_station": {},
        "failed_boards": [],
        "dropped": [],
        "unmatched": {},
        "fuzzy": [],
        "mismatch": [],
    }

    known_hashes: dict[str, dict] = {}
    for name in targets:
        resolved = None
        page_name, trains = "", []
        try:
            for candidate in candidates(name):
                page = open_candidate(name, candidate)
                if page is None:
                    continue
                try:
                    cand_name, cand_trains = parse_board(page["body"])
                except Exception as exc:  # noqa: BLE001 - report and continue
                    report["failed_boards"].append(f"{name} ({page['slug']}): {type(exc).__name__}: {exc}")
                    continue
                if not candidate.get("trusted") and not _names_agree_strict(name, cand_name):
                    continue
                if resolved is None:
                    resolved, page_name, trains = page, cand_name, cand_trains
                if cand_trains:
                    resolved, page_name, trains = page, cand_name, cand_trains
                    break
        except Blocked as exc:
            print(f"BLOCKED: {exc}", file=sys.stderr)
            _write_report(report, args.report, blocked=str(exc))
            return 2

        if resolved is None:
            report["unresolved"].append(name)
            report["stations"].append({"target": name, "status": "unresolved"})
            print(f"[station] {name}: unresolved", file=sys.stderr)
            continue
        numbers = []
        for train in trains:
            if not train["number"] or not train["hash"]:
                continue
            numbers.append(train["number"])
            known_hashes.setdefault(train["hash"], train)
        report["stations"].append(
            {
                "target": name,
                "status": "ok",
                "slug": resolved["slug"],
                "page_name": page_name,
                "suggest": resolved["suggest"],
                "trains": len(numbers),
            }
        )
        report["trains_per_station"][name] = sorted(set(numbers))
        if not _names_agree(name, page_name):
            report["mismatch"].append(f"{name} -> {page_name} ({resolved['slug']})")
        print(f"[station] {name} -> {resolved['slug']} ({page_name}): {len(set(numbers))} trains",
              file=sys.stderr)

    print(f"[union] {len(known_hashes)} route pages", file=sys.stderr)

    templates: list[dict] = []
    seen_numbers: dict[str, str] = {}
    unmatched_counter: dict[str, int] = {}
    parsed_count = 0

    for index, (hash_id, board_train) in enumerate(sorted(known_hashes.items())):
        if args.limit and index >= args.limit:
            break
        url = f"{BASE}/poezda/view_d.php?np={hash_id}"
        try:
            status, _, body = fetch(url)
        except Blocked as exc:
            print(f"BLOCKED: {exc}", file=sys.stderr)
            _write_report(report, args.report, blocked=str(exc))
            return 2
        if status != 200:
            report["dropped"].append(f"{board_train['number']} ({hash_id}): HTTP {status}")
            continue
        try:
            parsed = parse_route(body)
        except Exception as exc:  # noqa: BLE001
            report["dropped"].append(f"{board_train['number']} ({hash_id}): parse {type(exc).__name__}: {exc}")
            continue
        if not parsed:
            report["dropped"].append(f"{board_train['number']} ({hash_id}): no route table")
            continue

        parsed_count += 1
        number = parsed["number"]

        zones: list[str | None] = []
        names: list[str] = []
        for stop in parsed["stops"]:
            matched, how = catalogue.resolve(stop["name"])
            if matched:
                names.append(matched)
                zones.append(catalogue.tz(matched) or None)
                if how in {"alias", "suffix", "suffix-variant"}:
                    report["fuzzy"].append(f"{stop['name']} -> {matched} ({how})")
            else:
                names.append(stop["name"])
                zones.append(None)
                unmatched_counter[stop["name"]] = unmatched_counter.get(stop["name"], 0) + 1

        # Unmatched names inherit the zone of the closest matched neighbour.
        last_zone = None
        for index, zone in enumerate(zones):
            if zone:
                last_zone = zone
            elif last_zone:
                zones[index] = last_zone
        next_zone = None
        for index in range(len(zones) - 1, -1, -1):
            if zones[index]:
                next_zone = zones[index]
            elif next_zone:
                zones[index] = next_zone
        zones = [zone or "Europe/Moscow" for zone in zones]

        offsets, method = compute_offsets(parsed["stops"], zones)

        first_zone = zones[0] if zones[0] else "Europe/Moscow"
        departure_minutes = parsed["stops"][0]["departure"]
        if departure_minutes is None:
            departure_minutes = parsed["stops"][0]["arrival"] or 0

        train = {
            "n": number,
            "r": parsed["route"],
            "d": departure_minutes,
            "z": first_zone,
            "s": [
                {
                    "n": name,
                    "a": offsets[i]["a"],
                    "d": offsets[i]["d"],
                    "t": False,
                    "p": 0,
                }
                for i, name in enumerate(names)
            ],
        }
        if method != "travel":
            report["fuzzy"].append(f"{number}: offsets from wall clock (no travel column)")

        problem = validate(train)
        if problem:
            report["dropped"].append(f"{number} ({hash_id}): {problem}")
            continue
        if number in seen_numbers:
            report["dropped"].append(f"{number} ({hash_id}): duplicate number, kept {seen_numbers[number]}")
            continue
        seen_numbers[number] = hash_id
        templates.append(train)

    templates.sort(key=lambda item: item["n"])
    report["unmatched"] = unmatched_counter
    report["found"] = len(known_hashes)
    report["parsed_routes"] = parsed_count
    report["total_stops"] = sum(len(train["s"]) for train in templates)
    report["matched_stops"] = sum(
        1 for train in templates for stop in train["s"] if catalogue.resolve(stop["n"])[0]
    )

    envelope = {"v": 1, "trains": templates}
    payload = json.dumps(envelope, ensure_ascii=False, separators=(",", ":"))
    os.makedirs(os.path.dirname(args.out), exist_ok=True)
    with open(args.out, "w", encoding="utf-8") as fh:
        fh.write(payload)
    size = os.path.getsize(args.out)

    _write_report(report, args.report, size=size, count=len(templates), blocked="")

    resolved_stations = sum(1 for item in report["stations"] if item["status"] == "ok")
    top_unmatched = sorted(unmatched_counter.items(), key=lambda kv: (-kv[1], kv[0]))[:20]
    print(f"stations resolved: {resolved_stations}/{len(targets)}")
    print(f"unique trains found: {len(known_hashes)}")
    print(f"route pages parsed: {parsed_count}")
    print(f"valid templates: {len(templates)}")
    print(f"stops: {report['total_stops']} total, {report['matched_stops']} matched")
    print(f"output: {args.out} ({size} bytes)")
    print(f"dropped: {len(report['dropped'])}")
    if top_unmatched:
        print("top unmatched stops:")
        for name, count in top_unmatched:
            print(f"  {count:3d}  {name}")
    return 0


def _write_report(report: dict, path: str, size: int = 0, count: int = 0, blocked: str = "") -> None:
    lines: list[str] = ["# tutu.ru timetable import", ""]
    if blocked:
        lines += [f"**Run aborted: {blocked}**", ""]

    ok = [item for item in report["stations"] if item["status"] == "ok"]
    lines += ["## Stations", "", f"- requested: {len(report['stations'])}",
              f"- resolved: {len(ok)}",
              f"- unresolved: {len(report['stations']) - len(ok)}", ""]
    if ok:
        lines += ["| requested | slug | page name | trains |", "| --- | --- | --- | --- |"]
        for item in ok:
            lines.append(f"| {item['target']} | {item['slug']} | {item['page_name']} | {item['trains']} |")
        lines.append("")
    if report["unresolved"]:
        lines += ["Unresolved: " + ", ".join(report["unresolved"]), ""]
    if report["mismatch"]:
        lines += ["Station pages resolved to a different name:", ""]
        lines += [f"- {item}" for item in report["mismatch"]]
        lines.append("")
    for failure in report["failed_boards"]:
        lines.append(f"- board failed: {failure}")
    if report["failed_boards"]:
        lines.append("")

    union = sorted({number for numbers in report["trains_per_station"].values() for number in numbers})
    lines += ["## Totals", "",
              f"- unique train numbers on station boards: {len(union)}",
              f"- route pages fetched: {report.get('found', 0)}",
              f"- route pages parsed into a stop table: {report.get('parsed_routes', 0)}",
              f"- valid templates: {count}",
              f"- total stops: {report.get('total_stops', 0)}",
              f"- stops matched to stations.json: {report.get('matched_stops', 0)}",
              f"- output size: {size} bytes", ""]

    lines += ["## Dropped trains", ""]
    lines += [f"- {item}" for item in report["dropped"]] or ["- none"]
    lines.append("")

    lines += ["## Name mismatches", ""]
    if report["fuzzy"]:
        unique = sorted(set(report["fuzzy"]))
        lines += [f"- {item}" for item in unique[:200]]
        if len(unique) > 200:
            lines.append(f"- … {len(unique) - 200} more")
    else:
        lines.append("- none")
    lines += ["", "## Unmatched stop names", ""]
    if report["unmatched"]:
        items = sorted(report["unmatched"].items(), key=lambda kv: (-kv[1], kv[0]))
        lines += [f"- {name} ×{count}" for name, count in items]
    else:
        lines.append("- none")
    lines.append("")

    lines += ["## Trains per station", "",
              "Numbers as shown on the station board at scrape time; templates that",
              "failed validation are listed under “Dropped trains”.", ""]
    for name, numbers in report["trains_per_station"].items():
        lines.append(f"- **{name}**: {', '.join(numbers) if numbers else '—'}")
    lines.append("")

    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as fh:
        fh.write("\n".join(lines))


if __name__ == "__main__":
    sys.exit(main())
