#!/usr/bin/env python3
"""Generate Packages/Core/Sources/Core/Resources/schedules.json.

Deterministic, offline. Covers the whole Russian long-distance number space
(001-899) with ~45 real routes, keeping the eight hand-curated templates
(their stops and times) exactly as they are.

Run from the repository root:

    python3 Tools/gen_schedules.py
"""

from __future__ import annotations

import json
import os
import sys
import zlib

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CORE = os.path.join(ROOT, "Packages", "Core", "Sources", "Core", "Resources")
STATIONS_PATH = os.path.join(CORE, "stations.json")
SCHEDULES_PATH = os.path.join(CORE, "schedules.json")

# Curated templates that must survive untouched (number -> departure minutes).
CURATED_DEPARTURE = {
    "016А": 700,   # 11:40 MSK
    "001А": 1410,  # 23:30
    "102": 1120,   # 18:40
    "004": 1290,   # 21:30
    "020": 60,     # 01:00
    "056": 480,    # 08:00
    "118": 1110,   # 18:30
    "392": 540,    # 09:00
}


# ---------------------------------------------------------------------------
# Routes: (route title, ordered stations, approximate length in km)
# Every station name must exist in stations.json; the script fails loudly
# otherwise.
# ---------------------------------------------------------------------------

def route(title, stations, km):
    return {"title": title, "stops": stations, "km": km}


ROUTES = {
    "msk_spb": route(
        "Москва-Ленинградская → Санкт-Петербург-Главный",
        ["Москва-Ленинградская", "Тверь", "Вышний Волочёк", "Бологое-Московское",
         "Окуловка", "Малая Вишера", "Чудово-Московское", "Санкт-Петербург-Главный"],
        650,
    ),
    "msk_kislovodsk": route(
        "Москва-Курская → Кисловодск",
        ["Москва-Курская", "Орёл", "Курск", "Белгород", "Ростов-Главный",
         "Армавир-1-Ростовский", "Минеральные Воды", "Пятигорск", "Ессентуки", "Кисловодск"],
        2000,
    ),
    "msk_nnov": route(
        "Москва-Ярославская → Нижний Новгород-Московский",
        ["Москва-Ярославская", "Сергиев Посад", "Александров-1", "Владимир",
         "Ковров-1", "Нижний Новгород-Московский"],
        440,
    ),
    "msk_arhangelsk": route(
        "Москва-Ярославская → Архангельск",
        ["Москва-Ярославская", "Ярославль-Главный", "Вологда-1", "Коноша",
         "Няндома", "Архангельск"],
        1250,
    ),
    "msk_murmansk": route(
        "Москва-Ленинградская → Мурманск",
        ["Москва-Ленинградская", "Тверь", "Бологое-Московское", "Петрозаводск",
         "Медвежья Гора", "Кандалакша", "Полярные Зори", "Апатиты", "Мурманск"],
        2000,
    ),
    "msk_kaliningrad": route(
        "Москва-Белорусская → Калининград-Пассажирский",
        ["Москва-Белорусская", "Вязьма", "Смоленск", "Гурьевск-Новое",
         "Черняховск", "Калининград-Пассажирский"],
        1290,
    ),
    "msk_kirov": route(
        "Москва-Ярославская → Киров",
        ["Москва-Ярославская", "Владимир", "Нижний Новгород-Московский", "Киров"],
        950,
    ),
    "msk_adler": route(
        "Москва-Казанская → Адлер",
        ["Москва-Казанская", "Рязань-1", "Мичуринск-Воронежский", "Воронеж-1",
         "Россошь", "Ростов-Главный", "Краснодар-1", "Горячий Ключ",
         "Туапсе-Пассажирская", "Сочи", "Хоста", "Адлер"],
        2000,
    ),
    "msk_kazan": route(
        "Москва-Казанская → Казань-Пассажирская",
        ["Москва-Казанская", "Владимир", "Нижний Новгород-Московский", "Шумерля",
         "Канаш", "Зелёный Дол", "Казань-Пассажирская"],
        800,
    ),
    "msk_izhevsk": route(
        "Москва-Казанская → Ижевск",
        ["Москва-Казанская", "Зелёный Дол", "Казань-Пассажирская", "Агрыз",
         "Ижевск"],
        1130,
    ),
    "msk_samara": route(
        "Москва-Казанская → Самара",
        ["Москва-Казанская", "Рязань-1", "Рузаевка", "Инза", "Сызрань-1",
         "Новокуйбышевск", "Самара"],
        1050,
    ),
    "msk_ufa": route(
        "Москва-Казанская → Уфа",
        ["Москва-Казанская", "Рязань-1", "Рузаевка", "Сызрань-1", "Самара",
         "Кинель", "Похвистнево", "Уфа"],
        1500,
    ),
    "msk_chelyabinsk": route(
        "Москва-Казанская → Челябинск-Главный",
        ["Москва-Казанская", "Рязань-1", "Рузаевка", "Сызрань-1", "Самара",
         "Кинель", "Уфа", "Салават", "Златоуст", "Миасс-1", "Челябинск-Главный"],
        1900,
    ),
    "msk_ekb": route(
        "Москва-Ярославская → Екатеринбург-Пассажирский",
        ["Москва-Ярославская", "Владимир", "Нижний Новгород-Московский", "Киров",
         "Глазов", "Пермь-2", "Кунгур", "Первоуральск", "Екатеринбург-Пассажирский"],
        1800,
    ),
    "msk_tyumen": route(
        "Москва-Ярославская → Тюмень",
        ["Москва-Ярославская", "Владимир", "Нижний Новгород-Московский", "Киров",
         "Пермь-2", "Екатеринбург-Пассажирский", "Тюмень"],
        2150,
    ),
    "msk_omsk": route(
        "Москва-Ярославская → Омск-Пассажирский",
        ["Москва-Ярославская", "Владимир", "Нижний Новгород-Московский",
         "Екатеринбург-Пассажирский", "Тюмень", "Исилькуль", "Омск-Пассажирский"],
        2700,
    ),
    "msk_nsk": route(
        "Москва-Ярославская → Новосибирск-Главный",
        ["Москва-Ярославская", "Владимир", "Нижний Новгород-Московский", "Киров",
         "Пермь-2", "Екатеринбург-Пассажирский", "Тюмень", "Омск-Пассажирский",
         "Барабинск", "Новосибирск-Главный"],
        3300,
    ),
    "msk_krasnoyarsk": route(
        "Москва-Ярославская → Красноярск-Пассажирский",
        ["Москва-Ярославская", "Нижний Новгород-Московский", "Пермь-2",
         "Екатеринбург-Пассажирский", "Омск-Пассажирский", "Новосибирск-Главный",
         "Тайга", "Мариинск", "Ачинск-1", "Красноярск-Пассажирский"],
        4100,
    ),
    "msk_irkutsk": route(
        "Москва-Ярославская → Иркутск-Пассажирский",
        ["Москва-Ярославская", "Нижний Новгород-Московский",
         "Екатеринбург-Пассажирский", "Новосибирск-Главный", "Тайга",
         "Красноярск-Пассажирский", "Канск-Енисейский", "Нижнеудинск", "Зима",
         "Ангарск", "Иркутск-Пассажирский"],
        5200,
    ),
    "msk_ulanude": route(
        "Москва-Ярославская → Улан-Удэ",
        ["Москва-Ярославская", "Екатеринбург-Пассажирский", "Новосибирск-Главный",
         "Красноярск-Пассажирский", "Иркутск-Пассажирский", "Слюдянка-1",
         "Улан-Удэ"],
        5600,
    ),
    "msk_chita": route(
        "Москва-Ярославская → Чита-1",
        ["Москва-Ярославская", "Новосибирск-Главный", "Красноярск-Пассажирский",
         "Иркутск-Пассажирский", "Улан-Удэ", "Петровский Завод", "Чита-1"],
        6200,
    ),
    "msk_habarovsk": route(
        "Москва-Ярославская → Хабаровск-1",
        ["Москва-Ярославская", "Новосибирск-Главный", "Красноярск-Пассажирский",
         "Иркутск-Пассажирский", "Чита-1", "Могоча", "Сковородино", "Хабаровск-1"],
        8500,
    ),
    "msk_vladivostok": route(
        "Москва-Ярославская → Владивосток",
        ["Москва-Ярославская", "Новосибирск-Главный", "Красноярск-Пассажирский",
         "Иркутск-Пассажирский", "Улан-Удэ", "Чита-1", "Сковородино",
         "Хабаровск-1", "Уссурийск", "Владивосток"],
        9200,
    ),
    "msk_anapa": route(
        "Москва-Павелецкая → Анапа",
        ["Москва-Павелецкая", "Узуново", "Ряжск-1", "Мичуринск-Воронежский",
         "Воронеж-1", "Ростов-Главный", "Краснодар-1", "Тимашевская", "Крымск",
         "Анапа"],
        1700,
    ),
    "msk_novorossiysk": route(
        "Москва-Павелецкая → Новороссийск",
        ["Москва-Павелецкая", "Павелец-Тульский", "Ряжск-1",
         "Мичуринск-Воронежский", "Россошь", "Ростов-Главный", "Краснодар-1",
         "Крымск", "Новороссийск"],
        1750,
    ),
    "msk_astrahan": route(
        "Москва-Павелецкая → Астрахань-1",
        ["Москва-Павелецкая", "Узуново", "Ряжск-1", "Мичуринск-Воронежский",
         "Балашов-Пассажирский", "Поворино", "Иловля", "Волгоград-1",
         "Ахтубинск", "Харабалинская", "Астрахань-1"],
        1400,
    ),
    "msk_mahachkala": route(
        "Москва-Казанская → Махачкала",
        ["Москва-Казанская", "Рязань-1", "Мичуринск-Воронежский", "Россошь",
         "Ростов-Главный", "Краснодар-1", "Армавир-1-Ростовский",
         "Минеральные Воды", "Георгиевск", "Хасавюрт", "Махачкала"],
        2200,
    ),
    "msk_vladikavkaz": route(
        "Москва-Курская → Владикавказ",
        ["Москва-Курская", "Орёл", "Курск", "Ростов-Главный",
         "Армавир-1-Ростовский", "Минеральные Воды", "Георгиевск",
         "Владикавказ"],
        2000,
    ),
    "msk_nalchik": route(
        "Москва-Курская → Нальчик",
        ["Москва-Курская", "Орёл", "Курск", "Ростов-Главный",
         "Армавир-1-Ростовский", "Минеральные Воды", "Нальчик"],
        1900,
    ),
    "msk_saratov": route(
        "Москва-Павелецкая → Саратов-1",
        ["Москва-Павелецкая", "Узуново", "Павелец-Тульский", "Ряжск-1",
         "Мичуринск-Воронежский", "Ртищево-1", "Аткарск", "Саратов-1"],
        860,
    ),
    "msk_penza": route(
        "Москва-Казанская → Пенза-1",
        ["Москва-Казанская", "Рязань-1", "Рузаевка", "Саранск", "Кузнецк",
         "Пенза-1"],
        650,
    ),
    "msk_tolyatti": route(
        "Москва-Казанская → Тольятти",
        ["Москва-Казанская", "Рязань-1", "Рузаевка", "Сызрань-1", "Тольятти"],
        1000,
    ),
    "msk_ulyanovsk": route(
        "Москва-Казанская → Ульяновск-Центральный",
        ["Москва-Казанская", "Рязань-1", "Рузаевка", "Инза", "Барыш",
         "Ульяновск-Центральный"],
        900,
    ),
    "msk_lipeck": route(
        "Москва-Курская → Липецк",
        ["Москва-Курская", "Тула-1-Курская", "Елец", "Грязи-Воронежские",
         "Липецк"],
        450,
    ),
    "msk_volgograd": route(
        "Москва-Павелецкая → Волгоград-1",
        ["Москва-Павелецкая", "Узуново", "Павелец-Тульский", "Ряжск-1",
         "Мичуринск-Воронежский", "Балашов-Пассажирский", "Поворино", "Иловля",
         "Волгоград-1"],
        1100,
    ),
    "spb_adler": route(
        "Санкт-Петербург-Главный → Адлер",
        ["Санкт-Петербург-Главный", "Чудово-Московское", "Тверь",
         "Москва-Казанская", "Рязань-1", "Воронеж-1", "Ростов-Главный",
         "Краснодар-1", "Туапсе-Пассажирская", "Сочи", "Адлер"],
        2350,
    ),
    "spb_kislovodsk": route(
        "Санкт-Петербург-Главный → Кисловодск",
        ["Санкт-Петербург-Главный", "Бологое-Московское", "Тверь",
         "Москва-Курская", "Орёл", "Курск", "Белгород", "Ростов-Главный",
         "Армавир-1-Ростовский", "Минеральные Воды", "Пятигорск", "Ессентуки",
         "Кисловодск"],
        2500,
    ),
    "spb_murmansk": route(
        "Санкт-Петербург-Главный → Мурманск",
        ["Санкт-Петербург-Главный", "Чудово-Московское", "Волховстрой-1",
         "Петрозаводск", "Медвежья Гора", "Кемь", "Кандалакша", "Апатиты",
         "Мурманск"],
        1450,
    ),
    "spb_vorkuta": route(
        "Санкт-Петербург-Главный → Воркута",
        ["Санкт-Петербург-Главный", "Вологда-1", "Коноша", "Котлас-Южный",
         "Микунь", "Ухта", "Печора", "Инта", "Воркута"],
        2400,
    ),
    "spb_novorossiysk": route(
        "Санкт-Петербург-Главный → Новороссийск",
        ["Санкт-Петербург-Главный", "Чудово-Московское", "Тверь",
         "Москва-Курская", "Орёл", "Курск", "Ростов-Главный", "Краснодар-1",
         "Крымск", "Новороссийск"],
        2400,
    ),
    "ekb_nsk": route(
        "Екатеринбург-Пассажирский → Новосибирск-Главный",
        ["Екатеринбург-Пассажирский", "Тюмень", "Омск-Пассажирский",
         "Барабинск", "Новосибирск-Главный"],
        1500,
    ),
    "kazan_adler": route(
        "Казань-Пассажирская → Адлер",
        ["Казань-Пассажирская", "Ульяновск-Центральный", "Сызрань-1",
         "Саратов-1", "Волгоград-1", "Ростов-Главный", "Краснодар-1",
         "Туапсе-Пассажирская", "Сочи", "Адлер"],
        2400,
    ),
    "samara_adler": route(
        "Самара → Адлер",
        ["Самара", "Сызрань-1", "Саратов-1", "Волгоград-1", "Ростов-Главный",
         "Краснодар-1", "Горячий Ключ", "Туапсе-Пассажирская", "Сочи", "Адлер"],
        2200,
    ),
    "nnov_adler": route(
        "Нижний Новгород-Московский → Адлер",
        ["Нижний Новгород-Московский", "Арзамас-1", "Рузаевка", "Пенза-1",
         "Саратов-1", "Волгоград-1", "Ростов-Главный", "Краснодар-1",
         "Туапсе-Пассажирская", "Адлер"],
        2300,
    ),
    "nsk_vladivostok": route(
        "Новосибирск-Главный → Владивосток",
        ["Новосибирск-Главный", "Тайга", "Мариинск", "Ачинск-1",
         "Красноярск-Пассажирский", "Канск-Енисейский", "Тайшет",
         "Иркутск-Пассажирский", "Улан-Удэ", "Чита-1", "Могоча", "Сковородино",
         "Хабаровск-1", "Уссурийск", "Владивосток"],
        5900,
    ),
    "irkutsk_chita": route(
        "Иркутск-Пассажирский → Чита-1",
        ["Иркутск-Пассажирский", "Слюдянка-1", "Улан-Удэ", "Петровский Завод",
         "Хилок", "Чита-1"],
        1100,
    ),
}


# Bands: contiguous number ranges mapped to a route. Every number 001-899 is
# covered exactly once; curated numbers are skipped so the curated template
# wins.
BANDS = [
    (1, 2, "msk_spb"),
    (3, 14, "msk_kislovodsk"),
    (15, 39, "msk_spb"),
    (40, 59, "msk_nnov"),
    (60, 69, "msk_arhangelsk"),
    (70, 79, "msk_murmansk"),
    (80, 89, "msk_kaliningrad"),
    (90, 99, "msk_kirov"),
    (100, 109, "msk_adler"),
    (110, 129, "msk_kazan"),
    (130, 139, "msk_izhevsk"),
    (140, 149, "msk_samara"),
    (150, 159, "msk_ufa"),
    (160, 169, "msk_chelyabinsk"),
    (170, 179, "msk_ekb"),
    (180, 189, "msk_tyumen"),
    (190, 199, "msk_omsk"),
    (200, 209, "msk_nsk"),
    (210, 219, "msk_krasnoyarsk"),
    (220, 229, "msk_irkutsk"),
    (230, 239, "msk_ulanude"),
    (240, 249, "msk_chita"),
    (250, 259, "msk_habarovsk"),
    (260, 269, "msk_vladivostok"),
    (270, 279, "msk_anapa"),
    (280, 289, "msk_novorossiysk"),
    (290, 299, "msk_astrahan"),
    (300, 309, "msk_mahachkala"),
    (310, 319, "msk_vladikavkaz"),
    (320, 329, "msk_nalchik"),
    (330, 339, "msk_saratov"),
    (340, 349, "msk_penza"),
    (350, 359, "msk_tolyatti"),
    (360, 369, "msk_ulyanovsk"),
    (370, 379, "msk_lipeck"),
    (380, 399, "msk_volgograd"),
    (400, 419, "spb_adler"),
    (420, 439, "spb_kislovodsk"),
    (440, 459, "spb_murmansk"),
    (460, 479, "spb_vorkuta"),
    (480, 499, "spb_novorossiysk"),
    (500, 519, "ekb_nsk"),
    (520, 539, "kazan_adler"),
    (540, 559, "samara_adler"),
    (560, 579, "nnov_adler"),
    (580, 599, "nsk_vladivostok"),
    (600, 619, "irkutsk_chita"),
    (620, 659, "msk_adler"),
    (660, 699, "msk_kislovodsk"),
    (700, 729, "msk_spb"),
    (730, 759, "msk_kazan"),
    (760, 789, "msk_saratov"),
    (790, 819, "msk_volgograd"),
    (820, 849, "msk_nnov"),
    (850, 879, "msk_ekb"),
    (880, 899, "msk_nsk"),
]


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

def load(path):
    with open(path, encoding="utf-8") as handle:
        return json.load(handle)


def rng_for(train_number):
    """Deterministic LCG seeded by the train number."""
    state = zlib.crc32(train_number.encode("utf-8")) & 0xFFFFFFFF

    def next_int():
        nonlocal state
        state = (state * 1103515245 + 12345) & 0x7FFFFFFF
        return state

    return next_int


def number_text(value):
    return "%03d" % value


def departure_minutes(value):
    """(number * 37) % 1440, rounded to five minutes, within 0...1439."""
    minutes = (value * 37) % 1440
    minutes = int(round(minutes / 5.0)) * 5
    return min(1439, minutes % 1440)


def build_stops(route_data, zones, seed_text):
    names = route_data["stops"]
    total_km = route_data["km"]
    next_int = rng_for(seed_text)

    speed = 55 + next_int() % 21  # 55..75 km/h
    count = len(names)
    segments = count - 1
    weights = [1.0 + ((next_int() % 1000) / 1000.0 - 0.5) * 0.3 for _ in range(segments)]
    weight_sum = sum(weights)

    stops = []
    elapsed = 0
    for index, name in enumerate(names):
        zone = zones[name]
        if index == 0:
            stops.append({
                "name": name,
                "timeZoneID": zone,
                "arrivalOffset": None,
                "departureOffset": 0,
                "isTechnical": False,
                "platform": "unknown",
            })
            continue

        km = total_km * weights[index - 1] / weight_sum
        elapsed += max(1, int(round(km / speed * 60.0)))

        if index == count - 1:
            stops.append({
                "name": name,
                "timeZoneID": zone,
                "arrivalOffset": elapsed,
                "departureOffset": None,
                "isTechnical": False,
                "platform": "unknown",
            })
            continue

        dwell = 2 + next_int() % 14  # 2..15 minutes
        roll = next_int()
        platform = "unknown"
        if roll % 13 == 0:
            platform = "left"
        elif roll % 17 == 0:
            platform = "right"

        stops.append({
            "name": name,
            "timeZoneID": zone,
            "arrivalOffset": elapsed,
            "departureOffset": elapsed + dwell,
            "isTechnical": roll % 9 == 0,
            "platform": platform,
        })
        elapsed += dwell

    return stops


def main():
    stations = load(STATIONS_PATH)
    zones = {entry["name"]: entry["timeZoneID"] for entry in stations}

    raw = load(SCHEDULES_PATH)
    curated = [item for item in raw if item["trainNumber"] in CURATED_DEPARTURE]
    curated_by_number = {item["trainNumber"]: item for item in curated}
    if len(curated_by_number) != len(CURATED_DEPARTURE):
        missing = sorted(set(CURATED_DEPARTURE) - set(curated_by_number))
        raise SystemExit("curated templates missing from %s: %s"
                         % (SCHEDULES_PATH, missing))
    occupied = {
        int("".join(ch for ch in number if ch.isdigit()) or 0)
        for number in curated_by_number
    }

    # Validate the route table before touching anything.
    missing = set()
    for key, route_data in ROUTES.items():
        for name in route_data["stops"]:
            if name not in zones:
                missing.add("%s (%s)" % (name, key))
        if len(route_data["stops"]) < 4:
            raise SystemExit("route %s has fewer than 4 stops" % key)
    if missing:
        raise SystemExit("unknown stations: %s" % ", ".join(sorted(missing)))

    # Validate the band table: contiguous, no overlap, full coverage.
    covered = {}
    for start, end, key in BANDS:
        if key not in ROUTES:
            raise SystemExit("band %s-%s uses unknown route %r" % (start, end, key))
        for value in range(start, end + 1):
            if value in covered:
                raise SystemExit("number %03d covered by both %s and %s"
                                 % (value, covered[value], key))
            covered[value] = key
    missing_numbers = sorted(set(range(1, 900)) - set(covered))
    if missing_numbers:
        raise SystemExit("numbers without a band: %s" % missing_numbers[:20])

    templates = []
    for number, item in curated_by_number.items():
        entry = dict(item)
        entry["departureMinutes"] = CURATED_DEPARTURE[number]
        templates.append(entry)

    for start, end, key in BANDS:
        route_data = ROUTES[key]
        for value in range(start, end + 1):
            if value in occupied:
                continue
            text = number_text(value)
            templates.append({
                "trainNumber": text,
                "routeName": route_data["title"],
                "departureMinutes": departure_minutes(value),
                "stops": build_stops(route_data, zones, text),
            })

    templates.sort(key=lambda item: (
        int("".join(ch for ch in item["trainNumber"] if ch.isdigit())),
        item["trainNumber"],
    ))

    with open(SCHEDULES_PATH, "w", encoding="utf-8") as handle:
        handle.write("[\n")
        handle.write(",\n".join(
            json.dumps(item, ensure_ascii=False, separators=(",", ":"))
            for item in templates
        ))
        handle.write("\n]\n")

    numbers = {"".join(ch for ch in item["trainNumber"] if ch.isdigit()) for item in templates}
    print("templates:", len(templates))
    print("curated kept:", len(curated_by_number))
    print("numbers covered:", len(numbers))
    print("size bytes:", os.path.getsize(SCHEDULES_PATH))


if __name__ == "__main__":
    sys.exit(main())
