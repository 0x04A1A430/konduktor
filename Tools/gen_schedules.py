#!/usr/bin/env python3
"""Generate the Russian rail corridor network resources.

Creates two files next to the Core package resources:

* ``stations.json``  — every station used by a corridor, with its IANA zone.
* ``schedules.json`` — one template for every train number 001..999 in the
  compact app schema::

      {"v":1,"trains":[{"n":"016А","r":"Москва — Саратов","d":700,
        "z":"Europe/Moscow","s":[{"n":"Москва-Павелецкая","a":null,
        "d":0,"t":false,"p":0}]}]}

The generator is fully offline and deterministic: the same input data always
produces byte-identical output (``SEED`` only salts the pseudo-random jitter).
Trains run over contiguous windows of authored corridor lines; the
hand-curated 016А demo keeps its exact times.

Run from the repository root::

    python3 Tools/gen_schedules.py
"""

from __future__ import annotations

import hashlib
import json
import os
import sys
import zlib

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CORE = os.path.join(ROOT, "Packages", "Core", "Sources", "Core", "Resources")
STATIONS_PATH = os.path.join(CORE, "stations.json")
SCHEDULES_PATH = os.path.join(CORE, "schedules.json")

SEED = 20261203
SCHEMA_VERSION = 1

MOSCOW = "Europe/Moscow"
KALININGRAD = "Europe/Kaliningrad"
KIROV = "Europe/Kirov"
SAMARA = "Europe/Samara"
ULYANOVSK = "Europe/Ulyanovsk"
SARATOV = "Europe/Saratov"
VOLGOGRAD = "Europe/Volgograd"
ASTRAKHAN = "Europe/Astrakhan"
EKATERINBURG = "Asia/Yekaterinburg"
OMSK = "Asia/Omsk"
NOVOSIBIRSK = "Asia/Novosibirsk"
KRASNOYARSK = "Asia/Krasnoyarsk"
IRKUTSK = "Asia/Irkutsk"
CHITA = "Asia/Chita"
YAKUTSK = "Asia/Yakutsk"
VLADIVOSTOK = "Asia/Vladivostok"

# ---------------------------------------------------------------------------
# Station groups: ordered by the corridor they belong to, so a group can be
# concatenated into a line without re-typing names.  Every name here ends up
# in stations.json as soon as one line uses it.
# ---------------------------------------------------------------------------

GROUPS = {
    # --- Moscow hub and the Moscow oblast radials -------------------------
    "msk_hub": [
        "Москва-Павелецкая", "Москва-Казанская", "Москва-Курская",
        "Москва-Ленинградская", "Москва-Ярославская", "Москва-Белорусская",
        "Москва-Киевская", "Москва-Восточный", "Москва-Рижская",
        "Москва-Смоленская", "Москва-Сортировочная", "Москва-Товарная",
    ],
    "mo_north": [
        "Химки", "Сходня", "Крюково", "Солнечногорск", "Поварово-1",
        "Клин", "Пушкино", "Мытищи", "Софрино", "Сергиев Посад",
        "Дмитров", "Яхрома", "Талдом-Савёловский", "Вербилки", "Дубна",
        "Лосиноостровская", "Королёв", "Болшево", "Фрязино", "Ивантеевка",
    ],
    "mo_south": [
        "Подольск", "Щербинка", "Бутово", "Царицыно",
        "Бирюлёво-Пассажирская", "Домодедово", "Барыбино", "Михнево",
        "Жилёво", "Узуново", "Серпухов", "Нара", "Чехов", "Столбовая",
        "Львовская", "Гривно", "Силикатная", "Внуково", "Кокошкино",
        "Очаково-1", "Матвеевская", "Поклонная", "Солнечная",
        "Новопеределкино", "Апрелевка",
    ],
    "mo_east": [
        "Люберцы-1", "Раменское", "Бронницы", "Воскресенск", "Коломна",
        "Луховицы", "Орехово-Зуево", "Павловский Посад", "Электрогорск",
        "Куровская", "Шатура", "Реутово", "Железнодорожный", "Кучино",
        "Купавна", "Электроугли", "Фрязево", "Монино", "Обухово",
        "Электросталь", "Ногинск", "Удельная", "Быково", "Малаховка",
        "Отдых", "Кратово",
    ],
    "mo_west": [
        "Голицыно", "Кубинка-1", "Можайск", "Бородино", "Нахабино",
        "Дедовск", "Истра", "Новоиерусалимская", "Волоколамск",
        "Шаховская", "Красногорская", "Павшино", "Снегири",
        "Княжьи Горы", "Кубинка-2", "Петелино",
    ],
    "tver": [
        "Тверь", "Редкино", "Завидово", "Вышний Волочёк",
        "Бологое-Московское", "Бологое-Полоцкое", "Спирово", "Лихославль",
        "Торжок", "Старица", "Ржев", "Нелидово", "Западная Двина",
        "Торопец", "Осташков", "Пено", "Сонково", "Бежецк", "Максатиха",
        "Калязин", "Кашин", "Кимры", "Савёлово", "Кесова Гора",
        "Красный Холм", "Удомля", "Фирово", "Куженкино", "Зубцов",
        "Погорелое Городище",
    ],
    "novgorod": [
        "Новгород-на-Волхове", "Чудово-Московское", "Малая Вишера",
        "Окуловка", "Валдай", "Старая Русса", "Сольцы", "Пестово",
        "Хвойная", "Неболчи", "Любытино", "Боровичи",
    ],
    "pskov": [
        "Псков-Пассажирский", "Порхов", "Остров", "Опочка", "Себеж",
        "Невель", "Великие Луки", "Новосокольники", "Локня", "Бежаницы",
        "Струги Красные", "Плюсса", "Гдов", "Печоры-Псковские", "Дно",
    ],
    "spb": [
        "Санкт-Петербург-Главный", "Санкт-Петербург-Ладожский",
        "Санкт-Петербург-Витебский", "Санкт-Петербург-Финляндский",
        "Санкт-Петербург-Балтийский", "Купчино", "Колпино", "Тосно",
        "Любань", "Волховстрой-1", "Волховстрой-2", "Кириши", "Будогощь",
        "Луга-1", "Гатчина-Варшавская", "Гатчина-Балтийская", "Выборг",
        "Каменногорск", "Приморск", "Сосновый Бор", "Кингисепп",
        "Ивангород", "Сланцы", "Тихвин", "Подборовье", "Пикалёво-1",
        "Волосово", "Всеволожск", "Девяткино", "Зеленогорск",
        "Сестрорецк", "Светогорск", "Лодейное Поле", "Свирь",
        "Подпорожье",
    ],
    "karelia": [
        "Петрозаводск", "Кондопога", "Сегежа", "Медвежья Гора", "Кемь",
        "Беломорск", "Суоярви-1", "Сортавала", "Питкяранта", "Олонец",
    ],
    "murmansk": [
        "Мурманск", "Кола", "Кандалакша", "Апатиты", "Кировск",
        "Полярные Зори", "Ковдор", "Заполярный", "Никель", "Печенга",
        "Мончегорск", "Оленегорск",
    ],
    "arkhangelsk": [
        "Архангельск", "Северодвинск", "Онега", "Няндома", "Коноша",
        "Вельск", "Котлас-Южный", "Коряжма", "Карпогоры", "Исакогорка",
        "Бакарица",
    ],
    "vologda": [
        "Вологда-1", "Череповец-1", "Сокол", "Харовская", "Бабаево",
        "Кадников", "Сухона", "Ядриха", "Череповец-2", "Шексна",
    ],
    "komi": [
        "Сыктывкар", "Ухта", "Печора", "Инта", "Воркута", "Микунь",
        "Емва", "Сосногорск", "Усинск", "Ярега", "Кожва", "Тобысь",
    ],
    # --- Centre ----------------------------------------------------------
    "kaluga": [
        "Калуга-1", "Калуга-2", "Обнинск", "Малоярославец", "Балабаново",
        "Козельск", "Сухиничи-Главные", "Сухиничи-Узловые", "Людиново-1",
        "Воротынск", "Кондрово", "Тихонова Пустынь", "Спас-Деменск",
        "Жиздра", "Фаянсовая", "Барятинская",
    ],
    "tula": [
        "Тула-1-Курская", "Тула-Вяземская", "Новомосковск-1", "Узловая-1",
        "Ефремов", "Богородицк", "Щёкино", "Суворов", "Алексин",
        "Ясногорск", "Венёв", "Кимовск", "Плавск", "Донской",
        "Скуратово", "Лазарево",
    ],
    "ryazan": [
        "Рязань-1", "Рязань-2", "Ряжск-1", "Скопин", "Сасово", "Касимов",
        "Шилово", "Кораблино", "Рыбное", "Ухолово", "Александро-Невская",
        "Чучково",
    ],
    "vladimir": [
        "Владимир", "Ковров-1", "Муром-1", "Александров-1",
        "Гусь-Хрустальный", "Вязники", "Кольчугино", "Юрьев-Польский",
        "Петушки", "Собинка", "Киржач", "Струнино", "Карабаново",
        "Покров", "Костерево", "Гороховец",
    ],
    "ivanovo": [
        "Иваново", "Кинешма", "Шуя", "Вичуга", "Фурманов", "Родники",
        "Тейково", "Приволжск", "Гаврилов-Посад", "Кохма",
    ],
    "kostroma": [
        "Кострома", "Буй", "Шарья", "Нерехта", "Волгореченск", "Галич",
        "Мантурово", "Нея",
    ],
    "yaroslavl": [
        "Ярославль-Главный", "Ярославль-Московский", "Рыбинск-Пассажирский",
        "Углич", "Переславль-Залесский", "Ростов-Ярославский", "Данилов",
        "Гаврилов-Ям", "Рыбинск-Товарный",
    ],
    "nizhny": [
        "Нижний Новгород-Московский", "Нижний Новгород-Сортировочный",
        "Арзамас-1", "Арзамас-2", "Дзержинск", "Кстово", "Сергач",
        "Лукоянов", "Шахунья", "Урень", "Ветлужская", "Пильна",
        "Бутурлино", "Навашино", "Выкса", "Павлово", "Богородск",
        "Володарск", "Ильиногорская",
    ],
    "bryansk": [
        "Брянск-Орловский", "Брянск-Льговский", "Клинцы", "Новозыбков",
        "Унеча", "Сураж", "Почеп", "Навля", "Жуковка", "Дятьково",
        "Фокино", "Карачев", "Севск", "Злынка", "Климово", "Мглин",
    ],
    "oryol": [
        "Орёл", "Мценск", "Ливны-1", "Верховье", "Залегощь", "Нарышкино",
        "Хотынец", "Малоархангельск", "Покровское",
    ],
    "kursk": [
        "Курск", "Льгов-Киевский", "Железногорск", "Щигры", "Обоянь",
        "Поныри", "Золотухино", "Кшень", "Касторная-Новая", "Коренево",
    ],
    "belgorod": [
        "Белгород", "Старый Оскол", "Губкин", "Валуйки", "Алексеевка",
        "Шебекино", "Новый Оскол", "Строитель", "Прохоровка",
    ],
    "lipetsk": [
        "Липецк", "Елец", "Грязи-Воронежские", "Данков", "Лебедянь",
        "Усмань", "Задонск", "Тербуны", "Долгоруково", "Чаплыгин",
    ],
    "tambov": [
        "Тамбов-1", "Мичуринск-Воронежский", "Мичуринск-Уральский",
        "Моршанск", "Кирсанов", "Рассказово", "Котовск", "Уварово",
        "Жердевка", "Сампур", "Никифоровка", "Сабурово", "Избердей",
    ],
    "voronezh": [
        "Воронеж-1", "Лиски", "Россошь", "Борисоглебск", "Поворино",
        "Калач", "Новохопёрск", "Острогожск", "Бобров", "Анна", "Семилуки",
        "Нижнедевицк", "Таловая", "Евдаково",
    ],
    "penza": [
        "Пенза-1", "Пенза-3", "Кузнецк", "Сердобск", "Каменка",
        "Нижний Ломов", "Пачелма", "Башмаково", "Белинская", "Городище",
        "Сурск", "Земетчино",
    ],
    "mordovia": [
        "Саранск", "Рузаевка", "Ковылкино", "Инсар", "Чамзинка",
        "Атяшево", "Торбеево",
    ],
    "chuvash": [
        "Чебоксары", "Новочебоксарск", "Канаш", "Шумерля", "Алатырь",
        "Вурнары", "Ибреси",
    ],
    "mari": ["Йошкар-Ола", "Волжск", "Звенигово", "Новый Торъял", "Красногорский"],
    "tatarstan": [
        "Казань-Пассажирская", "Зелёный Дол", "Свияжск", "Арск", "Кукмор",
        "Агрыз", "Набережные Челны", "Нижнекамск", "Альметьевск",
        "Бугульма", "Круглое Поле", "Юдино",
    ],
    # --- South -----------------------------------------------------------
    "saratov_line": [
        "Москва-Павелецкая", "Домодедово", "Барыбино", "Михнево",
        "Жилёво", "Узуново", "Павелец-Тульский", "Рязань-1", "Ряжск-1",
        "Кораблино", "Мичуринск-Воронежский", "Никифоровка", "Кирсанов",
        "Умёт", "Тамала", "Ртищево-1", "Озёрки", "Вертуновка",
        "Екатериновка", "Аткарск", "Тарханы", "Татищево", "Курдюм",
        "Саратов-1",
    ],
    "saratov_extra": [
        "Саратов-1", "Саратов-2", "Энгельс-1", "Балаково",
        "Балашов-Пассажирский", "Вольск-1", "Пугачёвск", "Ершов",
        "Красный Кут", "Калининск-Саратовский", "Петровск-Саратовский",
        "Аркадак", "Романовка", "Урбах",
    ],
    "volgograd": [
        "Волгоград-1", "Волгоград-2", "Волжский", "Камышин", "Михайловка",
        "Урюпинск", "Фролово", "Котельниково", "Суровикино",
        "Калач-на-Дону", "Иловля", "Ленинск",
    ],
    "astrakhan": [
        "Астрахань-1", "Астрахань-2", "Ахтубинск", "Харабалинская",
        "Нариманов", "Верхний Баскунчак", "Аксарайская", "Каспийский",
        "Знаменск",
    ],
    "rostov": [
        "Ростов-Главный", "Таганрог-1", "Азов", "Батайск", "Новочеркасск",
        "Шахты", "Каменоломни", "Красный Сулин", "Миллерово", "Морозовск",
        "Волгодонск", "Сальск", "Белая Калитва", "Зверево", "Гуково",
        "Донецк", "Каменск-Шахтинский",
    ],
    "krasnodar": [
        "Краснодар-1", "Краснодар-2", "Анапа", "Новороссийск", "Сочи",
        "Адлер", "Хоста", "Туапсе-Пассажирская", "Горячий Ключ", "Крымск",
        "Славянск-на-Кубани", "Тимашевская", "Тихорецкая",
        "Армавир-1-Ростовский", "Армавир-2-Туапсинский", "Лабинск",
        "Курганинск", "Белореченская", "Апшеронская", "Майкоп",
        "Хадыженская", "Ейск", "Каневская", "Брюховецкая", "Кавказская",
        "Кропоткин", "Усть-Лабинск", "Динская", "Кореновск", "Выселки",
    ],
    "stavropol": [
        "Ставрополь", "Минеральные Воды", "Пятигорск", "Ессентуки",
        "Кисловодск", "Георгиевск", "Будённовск", "Светлоград", "Ипатово",
        "Невинномысск", "Зеленокумск", "Новоалександровская",
        "Изобильный", "Донское",
    ],
    "northcaucasus": [
        "Черкесск", "Усть-Джегута", "Нальчик", "Прохладный", "Майский",
        "Терек", "Владикавказ", "Беслан", "Алагир", "Моздок", "Ардон",
        "Назрань", "Малгобек", "Карабулак", "Грозный", "Гудермес", "Шали",
        "Аргун", "Хасавюрт", "Кизилюрт", "Буйнакск", "Махачкала",
        "Избербаш", "Дагестанские Огни", "Дербент", "Кизляр",
    ],
    # --- West ------------------------------------------------------------
    "smolensk": [
        "Смоленск", "Вязьма", "Рославль-1", "Сафоново", "Ярцево",
        "Гагарин", "Верхнеднепровский", "Ельня", "Починок", "Красный",
        "Сычёвка", "Новодугинская", "Рудня", "Велиж", "Кардымово",
    ],
    "kaliningrad": [
        "Калининград-Пассажирский", "Черняховск", "Гурьевск-Новое",
        "Советск", "Неман", "Краснознаменск", "Полесск", "Светлогорск-1",
        "Зеленоградск", "Пионерский Курорт", "Светлый", "Мамоново",
        "Багратионовск", "Правдинск", "Балтийск", "Янтарный", "Гвардейск",
        "Чернышевское", "Луговое", "Кутузово-Новое", "Чкаловск",
    ],
    # --- Kirov / Volga ---------------------------------------------------
    "kirov": [
        "Киров", "Киров-Котласский", "Котельнич-1", "Орлов", "Мураши",
        "Луза", "Омутнинск", "Кирс", "Белая Холуница", "Слободской",
        "Зуевка", "Фалёнки", "Уни", "Яранск", "Лебяжье", "Вятские Поляны",
    ],
    "udmurtia": [
        "Ижевск", "Воткинск", "Сарапул", "Глазов", "Можга", "Ува",
        "Камбарка", "Балезино", "Игра", "Кез", "Яр",
    ],
    "samara": [
        "Самара", "Сызрань-1", "Сызрань-2", "Новокуйбышевск", "Чапаевск",
        "Тольятти", "Жигулёвск", "Кинель", "Похвистнево", "Безенчук",
        "Отрадная", "Нефтегорск",
    ],
    "ulyanovsk": [
        "Ульяновск-Центральный", "Димитровград", "Барыш", "Инза",
        "Кузоватово", "Чердаклы", "Майна", "Новоспасское", "Сурское",
        "Вешкайма",
    ],
    # --- Urals -----------------------------------------------------------
    "perm": [
        "Пермь-2", "Пермь-1", "Кунгур", "Лысьва", "Чусовой", "Березники",
        "Соликамск", "Краснокамск", "Нытва", "Оханск", "Верещагино",
        "Кизел", "Губаха", "Добрянка", "Чернушка", "Оса", "Чайковская",
        "Яйва", "Красноуфимск", "Полазна",
    ],
    "sverdlovsk": [
        "Екатеринбург-Пассажирский", "Нижний Тагил", "Каменск-Уральский",
        "Первоуральск", "Алапаевск", "Ирбит", "Тавда", "Серов",
        "Краснотурьинск", "Карпинск", "Североуральск", "Реж",
        "Артёмовский", "Богданович", "Камышлов", "Талица",
        "Туринск-Уральский", "Верхотурье", "Кушва", "Нижняя Тура",
        "Верхняя Пышма", "Асбест", "Сухой Лог", "Полевской", "Ревда",
        "Невьянск", "Кировград", "Верхний Тагил", "Верх-Нейвинск",
        "Арамиль",
    ],
    "chelyabinsk": [
        "Челябинск-Главный", "Магнитогорск-Пассажирский", "Златоуст",
        "Миасс-1", "Копейск", "Троицк", "Сатка", "Аша", "Катав-Ивановск",
        "Усть-Катав", "Юрюзань", "Кыштым", "Верхний Уфалей",
        "Нязепетровск", "Карталы-1", "Бреды", "Пласт", "Еманжелинск",
        "Миньяр", "Симская",
    ],
    "kurgan": [
        "Курган", "Шадринск", "Шумиха", "Далматово", "Катайск",
        "Макушино", "Петухово", "Варгаши", "Юргамыш",
    ],
    "tyumen": [
        "Тюмень", "Тобольск", "Ишим", "Ялуторовск", "Заводоуковск",
        "Голышманово", "Вагай", "Винзили", "Богандинский", "Омутинское",
        "Войновка",
    ],
    "khmao": [
        "Сургут", "Нижневартовск", "Нефтеюганск", "Пыть-Ях", "Когалым",
        "Лангепас", "Мегион", "Радужный", "Нягань", "Югорск", "Советский",
        "Приобье", "Междуреченский", "Пойковский",
    ],
    "yanao": [
        "Новый Уренгой", "Ноябрьск-1", "Ноябрьск-2", "Надым",
        "Губкинский", "Муравленко", "Тарко-Сале", "Коротчаево", "Пурпе",
        "Ханымей", "Пангоды",
    ],
    "bashkortostan": [
        "Уфа", "Стерлитамак", "Салават", "Октябрьский", "Туймазы",
        "Белебей", "Белорецк", "Сибай", "Кумертау", "Мелеуз", "Дюртюли",
        "Янаул", "Нефтекамск", "Чишмы", "Раевка", "Аксаково", "Приютово",
        "Буздяк",
    ],
    "orenburg": [
        "Оренбург", "Орск", "Бузулук", "Бугуруслан", "Сорочинск",
        "Новотроицк", "Медногорск", "Гай", "Абдулино", "Кувандык",
        "Соль-Илецк", "Новосергиевка",
    ],
    # --- Siberia ---------------------------------------------------------
    "omsk": [
        "Омск-Пассажирский", "Исилькуль", "Калачинская", "Называевская",
        "Любинская", "Марьяновка", "Москаленки", "Полтавка", "Кормиловка",
        "Омск-Восточный",
    ],
    "novosibirsk": [
        "Новосибирск-Главный", "Новосибирск-Южный", "Бердск", "Искитим",
        "Черепаново", "Тогучин", "Барабинск", "Куйбышев", "Татарск",
        "Карасук", "Купино", "Чулым", "Обь", "Мошково", "Болотное",
    ],
    "tomsk": [
        "Томск-1", "Томск-2", "Северск", "Асино", "Басандайка",
        "Межениновка", "Белый Яр", "Предтеченск",
    ],
    "kemerovo": [
        "Кемерово-Пассажирский", "Новокузнецк", "Междуреченск", "Белово",
        "Ленинск-Кузнецкий", "Прокопьевск", "Киселёвск", "Юрга-1",
        "Тайга", "Мариинск", "Анжеро-Судженск", "Березовский", "Осинники",
        "Мыски", "Топки", "Промышленная",
    ],
    "altai": [
        "Барнаул", "Бийск", "Рубцовск", "Славгород", "Камень-на-Оби",
        "Алейск", "Новоалтайск", "Заринск", "Тальменка", "Ребриха",
        "Поспелиха", "Локоть", "Благовещенка", "Кулунда", "Хабары",
        "Топчиха",
    ],
    "krasnoyarsk": [
        "Красноярск-Пассажирский", "Ачинск-1", "Канск-Енисейский",
        "Абакан", "Минусинск", "Иланская", "Боготол", "Ужур", "Уяр",
        "Заозёрный", "Лесосибирск", "Дивногорск", "Черногорск",
        "Саяногорск", "Сорск", "Шира", "Злобино", "Базаиха", "Абалаково",
    ],
    "irkutsk": [
        "Иркутск-Пассажирский", "Ангарск", "Братск", "Усолье-Сибирское",
        "Черемхово", "Зима", "Саянск", "Тайшет", "Нижнеудинск", "Тулун",
        "Слюдянка-1", "Байкальск", "Железногорск-Илимский", "Усть-Кут",
        "Вихоревка", "Култук", "Залари", "Куйтун", "Китой", "Мишелёвка",
        "Слюдянка-2", "Новая Уда", "Улькан", "Янталь",
    ],
    "buryatia": [
        "Улан-Удэ", "Гусиноозёрск", "Джида", "Бабушкин", "Мысовая",
        "Северобайкальск", "Онохой",
    ],
    "chita": [
        "Чита-1", "Чита-2", "Петровский Завод", "Хилок", "Борзя",
        "Забайкальск", "Краснокаменск", "Оловянная", "Могоча", "Шилка",
        "Нерчинск", "Дарасун", "Карымская", "Адриановка", "Сретенск",
        "Чернышевск", "Куэнга", "Могзон", "Ясная", "Хадакта", "Ага",
        "Бурятская", "Укурей",
    ],
    # --- Far East --------------------------------------------------------
    "yakutia": [
        "Нерюнгри-Пассажирская", "Беркакит", "Томмот", "Алдан",
        "Нижний Бестях", "Чульман",
    ],
    "amur": [
        "Благовещенск", "Белогорск", "Свободный", "Тында", "Сковородино",
        "Шимановск", "Завитинск", "Райчихинск",
    ],
    "eao": ["Биробиджан-1", "Облучье", "Ин", "Бира"],
    "khabarovsk": [
        "Хабаровск-1", "Хабаровск-2", "Комсомольск-на-Амуре", "Амурск",
        "Советская Гавань-Сортировочная", "Ванино", "Бикин", "Вяземская",
        "Чегдомын", "Солнечный", "Переяславка", "Тумнин", "Высокогорная",
        "Пивань", "Токи",
    ],
    "primorye": [
        "Владивосток", "Уссурийск", "Находка", "Артём-Приморский-1",
        "Арсеньев", "Спасск-Дальний", "Лесозаводск", "Дальнереченск-1",
        "Партизанск", "Большой Камень", "Славянка", "Хасан",
        "Лучегорск", "Кавалерово", "Сибирцево", "Раздольное", "Кипарисово",
        "Угольная", "Варфоломеевка", "Анисимовка",
    ],
}

GROUP_ZONE = {
    "kirov": KIROV,
    "udmurtia": SAMARA,
    "samara": SAMARA,
    "ulyanovsk": ULYANOVSK,
    "saratov_line": SARATOV,
    "saratov_extra": SARATOV,
    "volgograd": VOLGOGRAD,
    "astrakhan": ASTRAKHAN,
    "kaliningrad": KALININGRAD,
    "perm": EKATERINBURG,
    "sverdlovsk": EKATERINBURG,
    "chelyabinsk": EKATERINBURG,
    "kurgan": EKATERINBURG,
    "tyumen": EKATERINBURG,
    "khmao": EKATERINBURG,
    "yanao": EKATERINBURG,
    "bashkortostan": EKATERINBURG,
    "orenburg": EKATERINBURG,
    "omsk": OMSK,
    "novosibirsk": NOVOSIBIRSK,
    "tomsk": NOVOSIBIRSK,
    "kemerovo": NOVOSIBIRSK,
    "altai": NOVOSIBIRSK,
    "krasnoyarsk": KRASNOYARSK,
    "irkutsk": IRKUTSK,
    "buryatia": IRKUTSK,
    "chita": CHITA,
    "yakutia": YAKUTSK,
    "amur": VLADIVOSTOK,
    "eao": VLADIVOSTOK,
    "khabarovsk": VLADIVOSTOK,
    "primorye": VLADIVOSTOK,
}

# ---------------------------------------------------------------------------
# Lines: (human title, approximate length in km, direction class, groups).
# A line is the concatenation of its groups in order.  Corridors are
# overlapping windows cut out of these lines.
# ---------------------------------------------------------------------------

LINES = [
    ("Москва — Тверь — Санкт-Петербург", 650, "north",
     ["msk_hub", "mo_north", "tver"]),
    ("Санкт-Петербург — Карелия — Мурманск", 1450, "north",
     ["spb", "novgorod", "karelia", "murmansk"]),
    ("Санкт-Петербург — Псков — Смоленск", 750, "west",
     ["pskov", "novgorod", "smolensk"]),
    ("Москва — Ярославль — Вологда — Архангельск", 1250, "north",
     ["yaroslavl", "kostroma", "vologda", "arkhangelsk"]),
    ("Вологда — Котлас — Коми — Воркута", 1850, "north",
     ["vologda", "komi", "kirov"]),
    ("Москва — Калуга — Брянск — Курск — Белгород", 780, "south",
     ["mo_south", "kaluga", "bryansk", "oryol", "kursk", "belgorod"]),
    ("Москва — Тула — Липецк — Воронеж — Ростов", 1100, "south",
     ["tula", "lipetsk", "voronezh", "rostov"]),
    ("Москва — Рязань — Воронеж — Краснодар — Адлер", 2000, "south",
     ["ryazan", "tambov", "voronezh", "krasnodar"]),
    ("Москва — Ртищево — Саратов", 860, "south", ["saratov_line"]),
    ("Саратов — Волгоград — Астрахань", 900, "south",
     ["volgograd", "astrakhan", "saratov_extra"]),
    ("Москва — Владимир — Нижний Новгород — Мордовия — Пенза", 900, "east",
     ["vladimir", "nizhny", "chuvash", "mari", "mordovia", "penza"]),
    ("Рязань — Казань — Ульяновск — Самара", 1100, "east",
     ["ryazan", "mordovia", "tatarstan", "ulyanovsk", "samara"]),
    ("Нижний Новгород — Киров — Удмуртия — Пермь — Екатеринбург", 1500, "east",
     ["nizhny", "kirov", "udmurtia", "perm", "sverdlovsk"]),
    ("Самара — Уфа — Челябинск — Оренбург", 1300, "east",
     ["samara", "bashkortostan", "chelyabinsk", "orenburg"]),
    ("Екатеринбург — Курган — Тюмень", 650, "east",
     ["sverdlovsk", "kurgan", "tyumen"]),
    ("Тюмень — Сургут — Новый Уренгой", 1400, "north",
     ["tyumen", "khmao", "yanao"]),
    ("Екатеринбург — Тюмень — Омск — Новосибирск — Кузбасс — Томск", 2200, "east",
     ["sverdlovsk", "tyumen", "omsk", "novosibirsk", "kemerovo", "tomsk"]),
    ("Новосибирск — Барнаул — Бийск — Рубцовск", 500, "east",
     ["novosibirsk", "altai"]),
    ("Новосибирск — Красноярск — Абакан — Иркутск", 1900, "east",
     ["novosibirsk", "krasnoyarsk", "irkutsk"]),
    ("Иркутск — Улан-Удэ — Чита", 1500, "east",
     ["irkutsk", "buryatia", "chita"]),
    ("Чита — Амур — Хабаровск", 2200, "east",
     ["chita", "amur", "eao", "khabarovsk"]),
    ("Хабаровск — Владивосток — Находка — Хасан", 900, "east",
     ["khabarovsk", "primorye"]),
    ("Тайшет — БАМ — Якутия", 2400, "east",
     ["irkutsk", "yakutia", "amur"]),
    ("Ростов — Кавказ — Махачкала", 1300, "south",
     ["rostov", "krasnodar", "stavropol", "northcaucasus"]),
    ("Краснодар — Ставрополь — Кисловодск", 600, "south",
     ["krasnodar", "stavropol"]),
    ("Москва — Владимир — Иваново — Кострома", 700, "other",
     ["msk_hub", "mo_east", "vladimir", "ivanovo", "kostroma"]),
    ("Москва — Рязань — Пенза", 650, "south",
     ["msk_hub", "mo_south", "ryazan", "penza"]),
    ("Москва — Смоленск — Калининград", 1290, "west",
     ["msk_hub", "mo_west", "smolensk", "kaliningrad"]),
    ("Калининград — Черняховск — Советск", 180, "west", ["kaliningrad"]),
    ("Челябинск — Курган — Тюмень — Екатеринбург", 900, "east",
     ["chelyabinsk", "kurgan", "tyumen", "sverdlovsk"]),
]

# Corridor windows: length and stride.  Short lines stay whole; long lines are
# cut into overlapping windows so every station is covered at least once.
WINDOW = 28
STRIDE = 12

# Curated demo: 016А Москва — Саратов, exact app times.
DEMO_NUMBER = 16
DEMO_SUFFIX = "А"
DEMO_DEPARTURE = 700
DEMO_ROUTE = "Москва — Саратов"
DEMO_ANCHORS = {
    "Рязань-1": (842, 846, False),
    "Ряжск-1": (931, 934, False),
    "Мичуринск-Воронежский": (1067, 1075, False),
    "Ртищево-1": (1279, 1284, False),
    "Вертуновка": (1358, 1360, False),
    "Аткарск": (1409, 1413, False),
    "Татищево": (1481, 1483, True),
    "Саратов-1": (1512, 1512, False),
}

# Big hubs get a longer dwell.  Ordinary stops dwell 1..4 minutes.
HUBS = set("""
Москва-Павелецкая Москва-Казанская Москва-Курская Москва-Ленинградская
Москва-Ярославская Москва-Белорусская Москва-Киевская Москва-Восточный
Санкт-Петербург-Главный Санкт-Петербург-Ладожский Санкт-Петербург-Витебский
Саратов-1 Волгоград-1 Астрахань-1 Ростов-Главный Краснодар-1 Сочи Адлер
Новороссийск Кисловодск Пятигорск Минеральные Воды Владикавказ Махачкала
Воронеж-1 Липецк Тамбов-1 Курск Орёл Белгород Брянск-Орловский Тула-1-Курская
Рязань-1 Нижний Новгород-Московский Владимир Иваново Кострома Ярославль-Главный
Тверь Псков-Пассажирский Великие Луки Мурманск Петрозаводск Архангельск
Вологда-1 Сыктывкар Ухта Печора Воркута Киров Казань-Пассажирская
Ижевск Пермь-2 Екатеринбург-Пассажирский Челябинск-Главный Уфа Самара
Оренбург Тюмень Сургут Нижневартовск Новый Уренгой Омск-Пассажирский
Новосибирск-Главный Барнаул Бийск Кемерово-Пассажирский Новокузнецк Томск-1
Красноярск-Пассажирский Абакан Иркутск-Пассажирский Братск Улан-Удэ
Чита-1 Хабаровск-1 Комсомольск-на-Амуре Владивосток Находка
""".split())

SOUTH_LETTER = "Ж"
NORTH_LETTER = "А"
CLASS_LETTERS = {
    "south": ("Ж", "А"),
    "north": ("А", "Ж"),
    "east": ("Б", "Г"),
    "west": ("В", "Д"),
}
OTHER_LETTERS = "ЕЗИКЛМНОПРСТУФХЦЧШЭЮЯ"


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

def crc(text):
    return zlib.crc32(text.encode("utf-8")) & 0xFFFFFFFF


def number_text(value):
    return "%03d" % value


def zone_of(name):
    return STATION_ZONE[name]


# The Москва — Саратов group starts in Moscow and runs through Ryazan/Tambov
# before entering Saratov oblast, so its per-station zones are explicit.
STATION_ZONE_OVERRIDES = {
    "Москва-Павелецкая": MOSCOW,
    "Домодедово": MOSCOW,
    "Барыбино": MOSCOW,
    "Михнево": MOSCOW,
    "Жилёво": MOSCOW,
    "Узуново": MOSCOW,
    "Павелец-Тульский": MOSCOW,
    "Рязань-1": MOSCOW,
    "Ряжск-1": MOSCOW,
    "Кораблино": MOSCOW,
    "Мичуринск-Воронежский": MOSCOW,
    "Никифоровка": MOSCOW,
    "Кирсанов": MOSCOW,
    "Умёт": MOSCOW,
    "Тамала": MOSCOW,
}


def build_station_zone():
    mapping = {}
    for key, names in GROUPS.items():
        zone = GROUP_ZONE.get(key, MOSCOW)
        for name in names:
            known = mapping.get(name)
            if known is not None and known != zone and name not in STATION_ZONE_OVERRIDES:
                raise SystemExit(
                    "station %s has conflicting zones %s / %s"
                    % (name, known, zone))
            mapping.setdefault(name, zone)
    mapping.update(STATION_ZONE_OVERRIDES)
    return mapping


STATION_ZONE = build_station_zone()


def line_stations(keys):
    names = []
    for key in keys:
        if key not in GROUPS:
            raise SystemExit("unknown group %s" % key)
        names.extend(GROUPS[key])
    # A station must not repeat inside one line: it would make a zero-length
    # segment and non-monotonic times.
    seen = set()
    for name in names:
        if name in seen:
            raise SystemExit("duplicate station %s in line" % name)
        seen.add(name)
    return names


def line_km(names, total_km):
    """Cumulative km with deterministic, slightly irregular segment weights."""
    weights = []
    for index in range(len(names) - 1):
        salt = crc(names[index] + "|" + names[index + 1] + "|%d" % SEED)
        weights.append(0.75 + (salt % 1000) / 1000.0 * 0.5)
    scale = total_km / sum(weights)
    kms = [0.0]
    for weight in weights:
        kms.append(kms[-1] + weight * scale)
    return kms


class Corridor:
    __slots__ = ("index", "title", "cls", "names", "kms")

    def __init__(self, index, title, cls, names, kms):
        self.index = index
        self.title = title
        self.cls = cls
        self.names = names
        self.kms = kms


def build_corridors():
    corridors = []
    for title, total_km, cls, keys in LINES:
        names = line_stations(keys)
        if len(names) < 20:
            raise SystemExit("line %s has only %d stops" % (title, len(names)))
        kms = line_km(names, total_km)
        if len(names) <= WINDOW:
            starts = [0]
        else:
            starts = list(range(0, len(names) - WINDOW + 1, STRIDE))
            if starts[-1] != len(names) - WINDOW:
                starts.append(len(names) - WINDOW)
        for start in starts:
            end = start + min(WINDOW, len(names))
            window_names = names[start:end]
            base = kms[start]
            window_kms = [km - base for km in kms[start:end]]
            corridors.append(Corridor(
                len(corridors),
                "%s — %s" % (window_names[0], window_names[-1]),
                cls,
                window_names,
                window_kms,
            ))
    return corridors


def station_dwell(name, number):
    if name in HUBS:
        return 8 + crc(name + "|%03d" % number) % 18  # 8..25
    return 1 + crc(name + "|%03d" % number) % 4  # 1..4


def platform_for(name):
    value = crc("p|" + name) % 12
    if value == 0:
        return 1
    if value == 1:
        return 2
    return 0


def train_speed(number):
    if number <= 100:
        return 78 + (number * 7) % 13
    if number <= 300:
        return 66 + (number * 5) % 14
    return 55 + (number * 3) % 15


def build_stop(name, arrival, departure, technical=False, platform=None):
    return {
        "n": name,
        "a": arrival,
        "d": departure,
        "t": technical,
        "p": platform_for(name) if platform is None else platform,
    }


def timed_stops(names, kms, number):
    """Monotonic times for every stop of a segment; last stop has 0 dwell."""
    speed = train_speed(number)
    last = len(names) - 1
    stops = []
    previous_departure = 0
    for index, name in enumerate(names):
        if index == 0:
            stops.append(build_stop(name, None, 0, platform=0))
            continue
        distance = max(0.0, kms[index] - kms[index - 1])
        travel = max(2, int(round(distance / speed * 60.0)))
        arrival = previous_departure + travel
        if index == last:
            stops.append(build_stop(name, arrival, arrival))
        else:
            dwell = station_dwell(name, number)
            departure = arrival + dwell
            stops.append(build_stop(name, arrival, departure))
            previous_departure = departure
    return stops


def curated_demo_stops(corridor):
    """016А: exact anchor times, intermediate stops interpolated between."""
    names = corridor.names
    kms = corridor.kms
    if "Москва-Павелецкая" not in names or "Саратов-1" not in names:
        raise SystemExit("demo corridor lost its endpoints")

    anchor_index = {name: i for i, name in enumerate(names) if name in DEMO_ANCHORS}
    first = 0
    last = len(names) - 1

    stops = [None] * len(names)
    stops[first] = build_stop(names[first], None, 0, platform=0)

    anchor_positions = [first] + sorted(anchor_index.values()) + [last]
    # Remove duplicates while preserving order.
    ordered = []
    for pos in anchor_positions:
        if not ordered or ordered[-1] != pos:
            ordered.append(pos)

    for left, right in zip(ordered, ordered[1:]):
        left_name = names[left]
        right_name = names[right]
        if left == first:
            left_departure = 0
        else:
            left_departure = DEMO_ANCHORS[left_name][1]
        right_arrival = DEMO_ANCHORS[right_name][0]

        middle = list(range(left + 1, right))
        dwells = []
        for pos in middle:
            official = DEMO_ANCHORS.get(names[pos])
            dwells.append(official[1] - official[0] if official else 2 + crc(names[pos]) % 3)
        travel_total = right_arrival - left_departure - sum(dwells)
        if travel_total < len(middle):
            raise SystemExit("demo gap %s..%s too short" % (left_name, right_name))
        gap_km = max(1.0, kms[right] - kms[left])
        elapsed = left_departure
        for offset, pos in enumerate(middle):
            fraction = (kms[pos] - kms[left]) / gap_km
            travelled = int(round(fraction * travel_total))
            arrival = left_departure + travelled + sum(dwells[:offset])
            arrival = max(arrival, elapsed + 1)
            departure = arrival + dwells[offset]
            official = DEMO_ANCHORS.get(names[pos])
            if official:
                arrival, departure = official[0], official[1]
                technical = official[2]
            else:
                technical = False
            stops[pos] = build_stop(names[pos], arrival, departure, technical)
            elapsed = departure

        official = DEMO_ANCHORS.get(right_name)
        if official:
            technical = official[2]
            stops[right] = build_stop(right_name, official[0], official[1], technical)
        elif right == last:
            stops[right] = build_stop(right_name, right_arrival, right_arrival)

    if any(stop is None for stop in stops):
        raise SystemExit("demo corridor left an unfilled stop")
    return stops


def line_direction_letter(cls, index, reverse):
    if cls in CLASS_LETTERS:
        forward, backward = CLASS_LETTERS[cls]
        return backward if reverse else forward
    base = OTHER_LETTERS[(index * 7 + SEED) % len(OTHER_LETTERS)]
    if reverse:
        base = OTHER_LETTERS[(OTHER_LETTERS.index(base) + 5) % len(OTHER_LETTERS)]
    return base


def departure_for(number, index):
    if number == DEMO_NUMBER:
        return DEMO_DEPARTURE
    minute = (number * 47 + index * 13 + SEED) % 1440
    return (minute // 5) * 5 % 1440


def choose_segment(corridor, number, full):
    names = corridor.names
    kms = corridor.kms
    length = len(names)
    if full or length <= 20:
        start, end = 0, length
    else:
        segment = 20 + crc("len|%03d|%d" % (number, corridor.index)) % (length - 19)
        start = crc("start|%03d|%d" % (number, corridor.index)) % (length - segment + 1)
        end = start + segment
    return names[start:end], [km - kms[start] for km in kms[start:end]]


def build_templates(corridors):
    demo_index = None
    for corridor in corridors:
        if (corridor.names[0] == "Москва-Павелецкая"
                and corridor.names[-1] == "Саратов-1"):
            demo_index = corridor.index
            break
    if demo_index is None:
        raise SystemExit("demo corridor Москва — Саратов not found")

    count = len(corridors)
    used_per_corridor = [0] * count
    templates = []

    for number in range(1, 1000):
        if number == DEMO_NUMBER:
            corridor = corridors[demo_index]
            stops = curated_demo_stops(corridor)
            templates.append({
                "n": number_text(number) + DEMO_SUFFIX,
                "r": DEMO_ROUTE,
                "d": DEMO_DEPARTURE,
                "z": zone_of(corridor.names[0]),
                "s": stops,
            })
            used_per_corridor[demo_index] += 1
            continue

        index = (number - 1) % count
        corridor = corridors[index]
        reverse = ((number * 13 + index * 7) % 2) == 1
        suffix = line_direction_letter(corridor.cls, index, reverse)
        full = used_per_corridor[index] < 2
        used_per_corridor[index] += 1

        names, kms = choose_segment(corridor, number, full)
        if reverse:
            names = list(reversed(names))
            kms = [kms[-1] - km for km in reversed(kms)]
        stops = timed_stops(names, kms, number)
        templates.append({
            "n": number_text(number) + suffix,
            "r": "%s — %s" % (names[0], names[-1]),
            "d": departure_for(number, index),
            "z": zone_of(names[0]),
            "s": stops,
        })

    # Terminal stops never depart — matches Trip/Station semantics (last station has no departure).
    for template in templates:
        template["s"][-1]["d"] = None
    return templates


# ---------------------------------------------------------------------------
# Output and validation
# ---------------------------------------------------------------------------

def write_stations(corridors):
    names = sorted({name for corridor in corridors for name in corridor.names})
    payload = [
        {"name": name, "timeZoneID": zone_of(name), "esr": None}
        for name in names
    ]
    text = json.dumps(payload, ensure_ascii=False, separators=(",", ":")) + "\n"
    with open(STATIONS_PATH, "w", encoding="utf-8") as handle:
        handle.write(text)
    return names, text


def write_schedules(templates):
    payload = {"v": SCHEMA_VERSION, "trains": templates}
    text = json.dumps(payload, ensure_ascii=False, separators=(",", ":")) + "\n"
    with open(SCHEDULES_PATH, "w", encoding="utf-8") as handle:
        handle.write(text)
    return text


def validate(station_names, templates):
    with open(STATIONS_PATH, encoding="utf-8") as handle:
        stations_raw = json.load(handle)
    with open(SCHEDULES_PATH, encoding="utf-8") as handle:
        schedules_raw = json.load(handle)
    assert schedules_raw["v"] == SCHEMA_VERSION
    assert len(schedules_raw["trains"]) == 999, "expected 999 trains"

    station_set = {entry["name"] for entry in stations_raw}
    assert station_set == set(station_names)
    numbers = [train["n"] for train in templates]
    assert len(set(numbers)) == 999, "duplicate train numbers"

    coverage = {name: 0 for name in station_set}
    for train in templates:
        stops = train["s"]
        assert 20 <= len(stops) <= 70, "%s has %d stops" % (train["n"], len(stops))
        assert 0 <= train["d"] <= 1439
        assert train["z"] in {entry["timeZoneID"] for entry in stations_raw}
        previous = 0
        for index, stop in enumerate(stops):
            assert stop["n"] in station_set, "%s: unknown %s" % (train["n"], stop["n"])
            coverage[stop["n"]] += 1
            if index == 0:
                assert stop["a"] is None and stop["d"] == 0
            else:
                assert isinstance(stop["a"], int) and stop["a"] > previous, (
                    "%s: non-monotonic arrival at %s" % (train["n"], stop["n"]))
                if index == len(stops) - 1:
                    assert stop["d"] is None, "%s: last stop must not depart" % train["n"]
                else:
                    assert isinstance(stop["d"], int) and stop["d"] >= stop["a"]
                    previous = stop["d"]
            assert stop["t"] in (True, False)
            assert stop["p"] in (0, 1, 2)

    uncovered = sorted(name for name, hits in coverage.items() if hits < 2)
    assert not uncovered, "stations in fewer than 2 templates: %s" % uncovered[:10]
    return coverage


def main():
    corridors = build_corridors()
    templates = build_templates(corridors)
    templates.sort(key=lambda train: train["n"])
    station_names, stations_text = write_stations(corridors)
    schedules_text = write_schedules(templates)
    coverage = validate(station_names, templates)

    stops = [len(train["s"]) for train in templates]
    print("stations:", len(station_names))
    print("corridors:", len(corridors), "| lines:", len(LINES))
    print("trains:", len(templates))
    print("avg stops/train: %.1f" % (sum(stops) / len(stops)))
    print("max stops:", max(stops), "| min stops:", min(stops))
    print("coverage min/max:", min(coverage.values()), max(coverage.values()))
    print("stations.json bytes:", os.path.getsize(STATIONS_PATH))
    print("schedules.json bytes:", os.path.getsize(SCHEDULES_PATH))
    print("stations md5:", hashlib.md5(stations_text.encode("utf-8")).hexdigest())
    print("schedules md5:", hashlib.md5(schedules_text.encode("utf-8")).hexdigest())
    return 0


if __name__ == "__main__":
    sys.exit(main())
