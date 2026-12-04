# Journey. — описание проекта (подробная карта для разработчика/ИИ)

Обновлено: 2026-12-04. Файл описывает **фактическое состояние репозитория** `0x04A1A430/konduktor`
(ветка `main`, коммит `6f39e51` на момент обновления).

Смежные документы: `AGENTS.md` (контракт для агента), `docs/decisions.md` (журнал решений),
`docs/design-v4.md` (дизайн-концепция), `docs/contract.md` (внутренние API), `docs/api.md` (внешние запросы).

---

## 1. Что это

**Journey.** — iOS-приложение для проводника пассажирского вагона. Заменяет бумажную мороку:
расписание поезда с реальными остановками, обратный отсчёт до прибытия/отправления, стоянки,
сторона платформы, заметки по станциям, опоздание (вручную и по GPS), обратный рейс в один тап,
история поездок, учёт приёмки/сдачи вагона, уведомления, виджеты, Live Activity и Dynamic Island.

| Параметр | Значение |
|---|---|
| Отображаемое имя | `Journey.` (с точкой), `CFBundleDisplayName` |
| Bundle ID | `ru.journey.app` · виджет `ru.journey.app.widget` · тесты `ru.journey.app.tests` |
| App Group | `group.$(AppIdentifierPrefix)ru.journey.app`, фолбэк `group.ru.journey.app` |
| Минимальная iOS | 16.0 |
| Версия | `1.2` (`MARKETING_VERSION`, бампается руками) |
| Номер сборки | `CURRENT_PROJECT_VERSION = github.run_number` (автоматически) |
| Языки | русский (основной) + английский |
| Ориентация | только портрет |
| Режим | офлайн по умолчанию; онлайн-поиск tutu.ru — опция |

Репозиторий **публичный** — стандартные раннеры GitHub Actions (включая macOS) бесплатны.

---

## 2. Стек

| Слой | Технологии |
|---|---|
| UI | SwiftUI, iOS 16.0, портрет, светлая/тёмная/системная тема |
| Состояние | `ObservableObject` / `@Published` / `@EnvironmentObject` (без `@Observable`) |
| Ядро | SPM-пакет `Packages/Core` — только Foundation, собирается и на Linux |
| Карта | MapKit (`MKMapView` через `UIViewRepresentable`), базовая карта Apple, без чужих тайлов |
| Live Activity | ActivityKit (типы 16.1+, API за `if #available(iOS 16.2, *)`), WidgetKit |
| Уведомления | `UNUserNotificationCenter`, категории и действия, кастомные `.wav` |
| Локация | CoreLocation, `requestWhenInUseAuthorization`, без фоновых обновлений |
| Сборка | XcodeGen из `project.yml`, GitHub Actions `macos-26`, unsigned IPA |
| Проверки | XCTest в Core (**157 тестов**), `check_l10n.py` (**478 ключей**), `check_icons.py`, `make_sounds.py` |

SPM-зависимостей нет. Иконки — SF Symbols 4 через `Image(systemName:)`.

---

## 3. Структура репозитория

```
project.yml                    XcodeGen: App, Widget, AppTests; Shared/ в App и Widget
App/
  KonduktorApp.swift           @main, AppDelegate (shortcuts), accent observer, locale,
                               CacheMaintenance, гашение старых Live Activity по CFBundleVersion
  Screens/
    RootView.swift             TabView: Рейс / Учёт / Настройки; демо-роутинг -screen
    Trip/                      TripScreen, HeroCard, StatusChip, RouteCard, RouteRow,
                               MiniTimerPill, EmptyTripView, StationSheet, DelaySheet(+GPS),
                               RouteMapCard, RouteMapFullScreen
    NewTrip/NewTripScreen.swift  номер поезда → откуда/куда → дата → график; закреплённые; tutu
    History/HistoryScreen.swift  поиск, фильтры, график задержек, CSV-экспорт (sheet из Настроек)
    Checks/ChecksScreen.swift    «Учёт»: приёмка / в пути / сдача, PDF-экспорт
    Settings/                  SettingsScreen (индекс), AppearanceSettingsScreen,
                               NotificationSettingsScreen, NotificationSoundsScreen
  Components/                  Buttons, Chip, Fields, IconBadge, HintCard, AppMark,
                               Primitives (Panel/Rule/SectionLabel/DataPair/BarChip), SegmentedBar
  Services/                    TripPersistenceStore, NotificationService, NotificationSoundCatalog,
                               LiveActivityService, LocationService, TutuScheduleService,
                               RouteGeometryLoader, CacheMaintenance, AppIconChanger, Haptics,
                               TimeDisplay, QuickActions, AppPreferences, AppStorageKeys,
                               ChecklistPDF, HistoryCSV
  Store/                       TripStore, PinnedRoutesStore, ChecklistStore, StationMemoryStore
  Sounds/                      arrival.wav, departure.wav, reminder.wav
  Resources/Localizable.xcstrings   478 ключей ru+en
  Assets.xcassets              AppIcon + AppIconAmber/Lavender/Teal/Rose/Blue/Green/Grey
Shared/
  AppGroup.swift               резолв App Group из Info.plist с фолбэком
  Theme/Theme.swift            цвета, типографика, отступы, радиусы, метрики, AccentChoice
  Theme/Glass.swift            Platform.isGlass и обёртки Liquid Glass
  Activities/TripActivityAttributes.swift   attributes + ContentState + derivedState
Widget/                        KonduktorWidget, WidgetViews, WidgetTimelineProvider, WidgetStorage
Packages/Core/Sources/Core/    модели, время, каталоги, геометрия, чек-листы, кодеки, провайдеры
Packages/Core/Tests/CoreTests/ 157 тестов
Tools/                         генераторы данных и проверки (см. §8)
docs/                          этот файл, decisions.md, design-v4.md, contract.md, api.md
.github/workflows/             build.yml (macOS → IPA), core.yml (ubuntu → тесты и гейты)
```

---

## 4. Данные расписаний

Всё лежит в бандле, приложение работает без сети.

| Файл | Содержимое | Размер |
|---|---|---|
| `schedules.json` | **225 поездов**, компактная схема | ~430 КБ |
| `stations.json` | **1608 станций** `{name, timeZoneID, esr}` | ~114 КБ |
| `station_coords.json` | **1631 координата** `[lat, lon]`, 4 знака | ~62 КБ |
| `rail_legs.json` | **537 перегонов** polyline precision 5 | ~190 КБ |
| `bundled_geometry.json` | демо-полилинии (legacy) | ~0.1 КБ |

### Схема `schedules.json`

```json
{"v":1,"trains":[{"n":"047Ж","r":"Балаково — Москва Павелецкая","d":856,"z":"Europe/Saratov",
  "s":[{"n":"Балаково","a":null,"d":0,"t":false,"p":0}, ...]}]}
```

- `n` — номер, `r` — маршрут, `d` — минута отправления от начала суток, `z` — IANA-пояс первого стопа.
- У остановки: `n` имя, `a` прибытие, `d` отправление (минуты от старта рейса), `t` техстоянка,
  `p` сторона платформы (0 — неизвестно, 1 — лево, 2 — право). У последней `d: null`.
- `ScheduleCatalog` читает и компактную, и длинную схему — обратная совместимость сохранена.

### Пайплайн

```
Tools/fetch_tutu.py   →  Tools/real_trains.json      парсер tutu.ru (кеш /tmp/tutu-cache)
Tools/merge_real.py   →  Resources/schedules.json    223 реальных + 2 авторских (047Б/047Д)
Tools/gen_coords.py   →  Resources/station_coords.json   интерполяция + топологический ремонт
Tools/fetch_rail_geometry.py → Resources/rail_legs.json  OSM / Overpass, перегоны
```

- `fetch_tutu.py` ходит по доскам станций (`tutu.ru/poezda/<slug>`), собирает номера и ссылки
  на маршруты, парсит таблицу остановок. HTML-парсинг хрупкий — 1.2 с задержка, кеш, ретраи.
- `merge_real.py` пишет только реальные поезда (сгенерированные 999 федеральных и 492
  региональных удалены в один коммит — они не соответствовали реальности).
- `gen_coords.py` — 127 реальных опорных точек, остальные интерполируются, затем
  топологический ремонт по соседям в расписании и разведение слишком близких точек.
  Отдельно 173 координаты уточнены по OSM `railway=station|halt`.
- `fetch_rail_geometry.py` — офлайн по кешу `Tools/rail_geometry/saratov-rail.json`
  (18 356 ways): граф, мосты через разрывы компонент ≤8 км, Dijkstra по перегонам,
  упрощение Дугласа–Пекера 60 м, запись precision 5 с ключом `A|B` (сортировка по имени).

Генераторы детерминированы: повторный прогон даёт те же байты.

---

## 5. Время и движок (Core)

- Время хранится абсолютными `Date` + IANA `timeZoneID`; у станции `arrival` / `departure`.
- `TripEngine.evaluate(trip:now:delay:)` — чистая функция: фазы, текущая/следующая станция,
  countdown, прогресс. Задержка сдвигает только события ≥ `Delay.recordedAt`, затем
  применяется монотонность.
- `TripProgress.barValue(runtime)` — доля полосы: в пути растёт по текущему перегону,
  на стоянке **идёт назад**, на финише 1. Та же логика в Live Activity.
- `TripFormat` — ручное форматирование (`countdown`, `clock`, `shortDate`, `signedMinutes`),
  без `DateComponentsFormatter`.
- `TripClock` (не `Clock` — конфликт с `Swift.Clock`) — инъекция времени; `Date()` в Core запрещён.
- Режим отображения времени — `TimeDisplay`: **Местное** (по поясу каждой станции),
  **МСК** (везде Москва), **Телефон** (по поясу устройства).
- `ReverseTripResolver` — обратный рейс по реальному расписанию: 047Ж → 047Й, затем ближайшее
  реальное отправление в пределах 7 дней; зеркалирование `TripReversal.reversed` — фолбэк.
- `StationMemory` — память станции (заметка и сторона платформы) подставляется в новый рейс,
  не перетирая уже заданные значения.

---

## 6. Экраны

### 6.1 Рейс

- Шапка: номер поезда (`title1`), маршрут, чип статуса (по графику / опаздывает / впереди),
  меню «…» (Завершить рейс, Завершить и обратно, Изменить задержку).
- Hero-карточка: подпись фазы, станция, крупный таймер (74 pt, компакт 46), «прибытие HH:mm»,
  полоса прогресса с точкой, строка «в пути · осталось станций · км».
- Блок данных: отправление (с плановым временем и задержкой) и платформа/стоянка.
- Карта (`RouteMapCard`, 240 pt) — опционально, тумблер в настройках.
- Маршрут: таблица строк 44 pt, время в колонке 44, рельс 16, км и countdown справа;
  текущая станция подсвечена, пунктир до следующей анимирован.
- Свёрнутый вид: 7 строк (3 позади, текущая, 3 впереди), кнопка «весь маршрут».
- MiniTimerPill появляется при прокрутке hero за верх экрана.
- Пустой экран: «Начать рейс», «Обратный рейс» (если есть завершённый).

### 6.2 Новый рейс

Порядок: закреплённые маршруты → **номер поезда** → откуда → куда → дата → поезда → график.
Дата — компактная строка с шторкой `DatePicker(.graphical)` и чипами «Сегодня/Завтра/Послезавтра».
Ввод номера подтягивает маршрут и время отправления из графика. Время вручную не вводится —
только по расписанию. Онлайн-ветка (tutu.ru) — опция, офлайн-график остаётся запасным.

### 6.3 Станция (sheet)

Название, дата/пояс, два столбца прибытие/отправление с зачёркнутым плановым и сдвинутым
фактическим временем, сторона платформы (сегмент), «Напомнить на этой станции», заметка,
закреплённый «Готово». Всё влезает в `.medium`.

### 6.4 Задержка (sheet)

Круглые −/+, крупное число, чипы −5/0/+5/+10/+15/+30, режимы **Вручную** / **По GPS**
(скорость, оценка, «Применить оценку», обработка разрешений).

### 6.5 История

Открывается листом из Настроек (не вкладка). Итоговая строка, поиск, фильтр
Все/С задержкой/По графику, график последних задержек, группы по месяцам, карточки рейсов,
удаление, экспорт CSV (`HistoryCSV`, UTF-8 BOM, `;`).

### 6.6 Учёт

38 пунктов по приёмке / в пути / сдаче, 13 обязательных, минимумы количеств
(огнетушители ≥2, пломбы ≥1, уборка ≥2/4 в сутки). Прогресс по обязательным, свёрнутые секции
(по умолчанию открыта первая), клавиатура закрывается кнопкой «Готово». Экспорт PDF
(`ChecklistPDF`, A4, подписи проводника и ЛНП).

### 6.7 Настройки

Индекс из двух пуш-экранов и inline-групп:

- **Внешний вид** → тема, акцент (6 пресетов + «Свой цвет» с ColorPicker и 8 быстрыми,
  для своего цвета иконка становится серой), стекло, язык (RU/EN, с перезапуском),
  крупный таймер, меньше анимаций.
- **Уведомления** → мастер, интервалы 5/10/15/30 (прибытие) и 2/5/10 (отправление), звук,
  вибрация, пять видов уведомлений, **Звуки уведомлений** (свой звук на каждое событие),
  статус разрешения + «Открыть настройки».
- **Время** → режим (Местное / МСК / Телефон), секунды, время отправления, 24 часа.
- **Рейс** → техстанции, автопрокрутка, карта, обозначения карты, подтверждение завершения, демо-рейс.
- **Онлайн-расписание** → tutu.ru (тумблер + проверка Саратов → Балаково).
- **Данные** → история рейсов, очистка истории, подсказки, очистка кэша (раз в неделю автоматически).
- **О приложении** → версия и номер сборки.

---

## 7. Карта

- `MKMapView` в `UIViewRepresentable`, `MKStandardMapConfiguration(elevationStyle: .flat,
  emphasisStyle: .muted)`, тёмное оформление. Сторонних тайлов нет — только Apple.
- Линия маршрута: `rail_legs.json` через `RailLegStore`; если перегона нет — прямая.
  `removeLoops` вырезает петли, путь входит в город к самой станции.
- Пройденное/оставшееся делится по одной `trainFraction` (проекция поезда на путь),
  маркер поезда и цветная линия двигаются вместе.
- Станции: точки 11 pt (текущая/следующая 14), техстанции ромбом 6 pt; подписи 10 pt semibold
  на подложке `bg` 45 %, над точкой, с учётом зума: далеко — только якоря, средне — с шагом 44 pt,
  близко — все видимые. Каллаут «Станция · 22:28».
- Тумблер «Обозначения карты» скрывает POI, дома и пробки Apple (названия городов и дорог
  API скрыть не даёт).
- Полноэкранная карта: интерактивная, glass-кнопки «к поезду», «весь маршрут», закрытие,
  нижняя капсула со следующей станцией.

---

## 8. Скрипты и проверки

```bash
python3 Tools/check_l10n.py             # l10n ok: N keys
python3 Tools/check_l10n.py --strict    # падает при пропуске (CI)
python3 Tools/check_icons.py            # 8 наборов: 1024², RGB, Contents.json
python3 Tools/make_sounds.py            # пересобрать wav детерминированно
python3 Tools/merge_real.py             # schedules.json из real_trains.json
python3 Tools/gen_coords.py             # station_coords.json + отчёт
python3 Tools/fetch_rail_geometry.py    # rail_legs.json + отчёт
docker run --rm -v /root/konduktor:/w -w /w swift:5.10-jammy \
  bash -lc "swift test --package-path Packages/Core"      # 157 тестов
```

`Tools/rail_geometry/saratov-rail.json` — кеш OSM-экстракта (не в git).
`Tools/fetch_rail_geometry_overpass_spike.py` — прототип, оставлен как справка.

---

## 9. Дизайн-система

Единственный источник — `Shared/Theme/Theme.swift`; во вью нет числовых цветов/размеров.

- **Цвета**: `bg` #F5F4F7 / #141518, `bgSecondary`, `elevated`, `selected`, `surfaceSubtle`,
  `border`, `borderSubtle`, текст `textPrimary/textSecondary/textTertiary`,
  акцент `accent/accentSoft/accentText/onAccent`, статусы `ok/warning/error/info`.
- **Акцент** — `Theme.AccentChoice`: amber / lavender / teal / rose / blue / green / custom.
  Для custom всё семейство (pressed, text, onAccent по WCAG, disabled) выводится из HEX,
  иконка переключается на серую (`AppIconGrey`). Пресеты меняют иконку через
  `setAlternateIconName` (`AppIconChanger`).
- **Типографика**: `Theme.Typo.*`, все цифры `.monospacedDigit()`, таймеры в фиксированных слотах.
- **Геометрия**: `Theme.Radius.*`, `Theme.Space.*`, `Theme.Metric.*`.
- **Компоненты**: `Panel`, `Rule`, `SectionLabel`, `DataPair`, `BarChip`, `SegmentedBar`,
  `PrimaryButton`/`SecondaryButton`/`GhostButton`/`QuietButton`, `Chip`, `IconBadge`,
  поля ввода, `HintCard`, `AppMark`.
- **Liquid Glass** — только для плавающих контролов, через `Theme.Glass` / `Platform.isGlass`
  (iOS 26 + тумблер в настройках). Карточки, строки, поля — всегда плоские.

---

## 10. Виджеты и Live Activity

- Виджеты (`Widget/`): маленький, средний и три аксессуара экрана блокировки; данные из App Group,
  без неё — плейсхолдер «Откройте приложение».
- Live Activity (`LiveActivityService` + `TripActivityAttributes`):
  - Локскрин **всегда шириной экрана** — сузить нельзя; визуально «карточка» за счёт
    `.activityBackgroundTint(.clear)` и внутренней подложки (liquid glass на iOS 26).
  - Строки: поезд и чип задержки; станция, км, время прибытия; таймер и подпись «до прибытия /
    до отправления / до конца рейса»; полоса 3 pt.
  - В Always-On (1 Гц) — грубые минуты («20 мин»), при активном экране — обычный отсчёт.
  - Dynamic Island: компакт — иконка + таймер (46 pt слот), развёрнутый — номер, таймер
    (92 pt), станция, время прибытия, полоса; minimal — иконка.
  - В регионах острова **нельзя** `TimelineView`, жадные `Spacer`/`maxWidth`, `GeometryReader`, glass.
  - Пересоздание активности (end + request) даёт мигание — не чаще раза в 60 с; обычные
    обновления через `update`, не чаще 300 с при неизменном событии.
  - Активности прошлых сборок гасятся при запуске по `CFBundleVersion`.
- Акцент передаётся внутри `ContentState` (`accentHex`/`onAccentHex`), потому что App Group
  в переподписанной сборке может отсутствовать.

---

## 11. Уведомления

- Шесть видов: прибытие, отправление, изменение задержки, начало рейса, конец рейса,
  напоминание по станции.
- Категория и действие одно — «Открыть рейс»; старые ID (`snooze5`, `delayPlus5`, `muteTrip`)
  остаются обработчиками ради уже доставленных уведомлений.
- Дефолты: прибытие/отправление/задержка включены; старт/финиш/напоминание выключены.
- Звук на каждый вид — в «Настройки → Уведомления → Звуки уведомлений» (`NotificationSoundCatalog`),
  сами файлы генерирует `Tools/make_sounds.py`.
- Лимит запланированных событий — 12, ID `trip-<uuid>-<station>-arr|dep|rem`, diff-reconcile.
- Изменение интервалов и переключателей пересобирает очередь (`TripStore` слушает `UserDefaults`).

---

## 12. Сохранение данных

- `TripPersistenceStore` — текущий рейс и история в Application Support.
- `PinnedRoutesStore` — закреплённые маршруты (до 20), UserDefaults.
- `ChecklistStore` — учёт по рейсу, `checklists.json`.
- `StationMemoryStore` — память станций, `station-memory.json`.
- Все форматы в конверте `{"payload":…,"schemaVersion":1}`; легаси читается, битый или
  будущий файл уводится в `.bak`, приложение стартует пустым и ничего не удаляет.
- `CacheMaintenance` — автоочистка кэшей раз в неделю (URLCache, геометрия, временные файлы).

---

## 13. CI и сборка IPA

- `.github/workflows/build.yml` — macOS, только `workflow_dispatch` и PR в `main`.
  Шаги: выбор Xcode 26 → `brew install xcodegen` → pillow → звуки → `xcodegen generate` →
  SPM-кэш → `xcodebuild build-for-testing`/`test` → unsigned `archive` → `Payload` →
  **`Journey.ipa`** → артефакт `ipa`.
- `.github/workflows/core.yml` — ubuntu: `check_l10n --strict`, `check_icons`, проверка wav,
  `swift test`.
- macOS-раннеры иногда отменяют job **до первого шага** (пустой список jobs, нет лога) —
  это инфраструктура, надо просто перезапустить.
- Реальная ошибка компиляции видна только в логе job: `grep -a "error:"`.

Dispatch:

```bash
TOKEN=$(printf "protocol=https\nhost=github.com\n\n" | git credential fill | sed -n 's/^password=//p')
curl -X POST -H "Authorization: token $TOKEN" -H "Accept: application/vnd.github+json" \
  https://api.github.com/repos/0x04A1A430/konduktor/actions/workflows/build.yml/dispatches \
  -d '{"ref":"main"}'
```

---

## 14. Демо-режим

Аргументы запуска: `-demo`, `-screen <trip|history|checks|settings|newtrip>`, `-scrolled`.
Время фиксировано инъекцией `TripClock`, `Date()` в UI нет. Демо-рейс 016А Москва → Саратов.
Демо включается и из «Настройки → Рейс → Открыть демо-рейс».

---

## 15. Известные ограничения

1. **App Group в переподписанной сборке.** Бесплатный профиль App Groups не выдаёт, AltStore
   группу не создаёт. Код не падает: `AppGroup.defaults` уходит в `.standard`, виджеты и
   Live Activity теряют общие данные, пока plist и entitlement не совпадут.
2. **Полнота рельсов.** 537 перегонов из 1273 пар; далеко на восток/север сети нет — там
   рисуется прямая. Полная страна — гигабайты OSM.
3. **Координаты малых станций** частично восстановлены интерполяцией и топологией —
   на карте возможна погрешность в несколько километров.
4. **Нет дней курсирования.** Поезд выбирается по номеру и дате, но «ходит ли он в эту дату»
   не проверяется.
5. **Онлайн-парсер tutu.ru хрупкий** — верстка меняется; офлайн-график всегда запасной.
6. **Live Activity нельзя сузить**, локскрин всегда на всю ширину.
7. **Названия городов и дорог на карте Apple** скрыть нельзя — только POI, дома и пробки.

---

## 16. Что нельзя ломать

- Полностью офлайновый сценарий: расписание, справочники, координаты — в бандле.
- Обратный рейс ищется по реальному расписанию, зеркало — только фолбэк.
- Учёт: 38 пунктов, 13 обязательных, минимумы количеств.
- Данные пользователя версионированы, битый файл уходит в `.bak`, ничего не удаляется молча.
- Все пользовательские строки — в каталоге с переводами ru+en, гейт `check_l10n.py --strict`.
- iOS 16 — единственный target; всё новее только под `@available`.
