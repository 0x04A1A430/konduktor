# Journey. — описание проекта (подробная карта для разработчика/ИИ)

Обновлено: 2026-12-04. Файл описывает **фактическое состояние репозитория** `0x04A1A430/konduktor`
(ветка `main`, коммит `947d38c` на момент обновления).

---

## 1. Что это

**Journey.** — iOS-приложение (iOS 16.0+) для проводника пассажирского вагона. Помогает вести рейс:
расписание поезда с реальными остановками, обратный отсчёт до прибытия/отправления, стоянки,
платформы, заметки по станциям, опоздание поезда (вручную и по GPS), обратный рейс, история поездок,
учёт приёмки/сдачи вагона, уведомления, виджеты и Live Activity в Dynamic Island.

- Отображаемое имя: **Journey.** (с точкой), `CFBundleDisplayName`.
- Bundle ID: `ru.konduktor.app`; тесты `ru.konduktor.app.tests`; виджет `ru.konduktor.app.widget`.
- App Group: `group.ru.konduktor.app` (в самоподписанной сборке entitlement отсутствует — см. §15).
- Версия: `1.1`, номер сборки = `github.run_number`.
- Языки: русский (основной) и английский; тема светлая/тёмная/системная; акцент — 6 пресетов + свой цвет.
- Приложение **полностью офлайновое** по умолчанию: расписание, справочники и координаты лежат в бандле.
  Онлайн-поиск — опция (tutu.ru), офлайн-график остаётся запасным.

---

## 2. Стек

| Слой | Технологии |
|---|---|
| UI | SwiftUI, iOS 16.0 deployment target, портрет, тёмная и светлая темы |
| Состояние | `ObservableObject` / `@Published` / `@EnvironmentObject` (без @Observable) |
| Локальное ядро | SPM-пакет `Packages/Core` (Foundation only, собирается и на Linux) |
| Карта | MapKit (`MKMapView` через `UIViewRepresentable`), базовая карта Apple в тёмном оформлении |
| Live Activity | ActivityKit (16.1+, API за `if #available(iOS 16.2, *)`), WidgetKit |
| Уведомления | `UNUserNotificationCenter`, категории/действия, кастомные звуки |
| Локация | CoreLocation, `requestWhenInUseAuthorization`, без фоновых обновлений |
| Сборка | XcodeGen (`project.yml`), GitHub Actions (`macos-26`), unsigned IPA |
| Проверки | XCTest в Core (122 теста), `Tools/check_l10n.py`, `make_icon.py --check`, `make_sounds.py`, статический аудит API |

SPM-зависимостей нет (SFSafeSymbols и Pow были удалены). Иконки — SF Symbols 4 через `Image(systemName:)`.

---

## 3. Структура репозитория

```
project.yml                     XcodeGen: App, Widget, AppTests; Shared/ в обоих таргетах
App/
  KonduktorApp.swift            @main, AppDelegate (quick actions), .id(accent identity), locale, среда
  Screens/
    RootView.swift              TabView: Рейс / Учёт / Настройки, демо-роутинг -screen
    Trip/                       TripScreen, HeroCard, RouteCard, RouteRow, StatusChip, MiniTimerPill,
                                EmptyTripView, StationSheet, DelaySheet(+GPS), RouteMapCard, RouteMapFullScreen
    NewTrip/NewTripScreen.swift выбор рейса: закреплённые, откуда/куда, поезд, дата, расписание
    History/HistoryScreen.swift история с поиском, фильтрами и графиком задержек
    Checks/ChecksScreen.swift   «Учёт»: приёмка / в пути / сдача вагона
    Settings/                   SettingsScreen (индекс), AppearanceSettingsScreen, NotificationSettingsScreen
  Components/                   Buttons, Chip, Fields, IconBadge, HintCard, Primitives (Panel/Rule/…), SegmentedBar
  Services/                     TripPersistenceStore, NotificationService, LiveActivityService, LocationService,
                                TutuScheduleService, CacheMaintenance, AppIconChanger, Haptics, TimeDisplay,
                                QuickActions, AppPreferences, AppStorageKeys
  Store/                        TripStore, PinnedRoutesStore, ChecklistStore
  Sounds/                       arrival.wav, departure.wav, reminder.wav (генерируются Tools/make_sounds.py)
  Resources/Localizable.xcstrings 443 ключа ru+en
  Assets.xcassets               AppIcon (+ AppIconAmber/Lavender/Teal/Rose/Blue/Green/Grey), AccentColor, LaunchBackground
Shared/
  Theme/Theme.swift             дизайн-система: цвета (adaptive), типографика, отступы, радиусы, Glass
  Theme/Glass.swift             Platform.isGlass и обёртки Liquid Glass
  Activities/TripActivityAttributes.swift  ContentState Live Activity (общий для App и Widget)
Widget/                         KonduktorWidget, WidgetViews, WidgetTimelineProvider, WidgetStorage
Packages/Core/                  модели, время, расписания, геометрия, чек-листы, кодеки, провайдеры
Tools/                          make_icon.py, make_sounds.py, gen_coords.py, merge_real.py,
                                fetch_tutu.py, gen_schedules.py, check_l10n.py, tutu_report.md
docs/                           overview.md (этот файл), decisions.md, design-v4.md, contract.md, api.md
.github/workflows/              build.yml (macOS, IPA), core.yml (ubuntu, swift test)
```

---

## 4. Данные расписаний

### 4.1 Источник истины

- `Packages/Core/Sources/Core/Resources/schedules.json` — **225 реальных поездов** (tutu.ru), компактная схема:
  ```json
  {"v":1,"trains":[{"n":"047Ж","r":"Балаково — Москва-Павелецкая","d":856,"z":"Europe/Saratov",
    "s":[{"n":"Балаково","a":null,"d":0,"t":false,"p":0},
         {"n":"Вольск-2","a":54,"d":59,"t":false,"p":0}, …]}]}
  ```
  `d` — минуты от 00:00 первого отправления; у остановок `a`/`d` — смещения в минутах (null на концах),
  `t` — техстоянка, `p` — сторона платформы (0 неизвестно, 1 лево, 2 право).
- `stations.json` — **1608 станций** `{name, timeZoneID, esr}` (IANA-пояса, `esr` пока null).
- `station_coords.json` — **1631 координата** `[lat, lon]` (4 знака), с 127 «опорными» реальными точками.
- `real_trains.json` — сырой результат парсера tutu (223 шаблона), из него собирается `schedules.json`.
- `bundled_geometry.json` — реальные полилинии для отдельных поездов (сейчас только демо-ключ 016А).

### 4.2 Пайплайн данных

```
Tools/fetch_tutu.py   → real_trains.json          (парсит доски станций и страницы маршрутов tutu)
Tools/merge_real.py   → schedules.json            (223 + авторские 047Б/047Д, дедуп, сортировка, валидация)
Tools/gen_coords.py   → station_coords.json       (реальные ANCHORS + интерполяция + топологический ремонт)
```

- `fetch_tutu.py`: stdlib, кеш `/tmp/tutu-cache`, задержка 1.2 с, разбор `timetable-row` и `view_d.php?np=<hash>`.
- `merge_real.py`: пишет только реальные данные, синхронизирует `stations.json` (новые имена + пояс по соседу).
- `gen_coords.py`: 127 опорных координат не двигаются; для остальных — интерполяция по порядку остановок,
  затем топологический ремонт (выбросы >60 км или «оба плеча >120 км» заменяются точкой на хорде),
  подавление «игл» и разведение совпадающих точек. Отчёт печатает худшие плечи и скорость.
- `gen_schedules.py` остаётся в репозитории как генератор синтетики для демо/тестов, но **в бандл не идёт**.

### 4.3 Поиск по расписанию

`ScheduleCatalog` (Core) — ленивый декодер + индекс:
- `suggestTrains(_:in:limit:)` — по номеру (цифры/буква), по маршруту и по названиям остановок;
- `trains(from:to:limit:)` / `trains(from:limit:)` — по индексу станций, порядок остановок учитывается;
- `template(for:)`, `match(trainNumber:from:to:)`, `preload()` (прогрев в фоне).
`StationCatalog.suggest` — подсказки станций по частичному вводу (свёртка регистра/диакритики).

---

## 5. Ядро (Packages/Core)

| Файл | Содержимое |
|---|---|
| `Models.swift` | `Station`, `Trip`, `Delay`, `Coordinate`, `TripRuntime`, `StationRuntime`, `TripPhase`, `UpcomingEvent` |
| `Engine.swift` | `TripEngine.evaluate(trip:now:delay:)` — фазы, текущая/следующая станция, countdown, прогресс, сдвиг задержкой (только события ≥ `recordedAt`), монотонность |
| `Clock.swift` | `TripClock`, `SystemClock`, `FixedClock` (демо) |
| `TripFormat.swift` | `countdown`, `clock`, `shortDate`, `signedMinutes` (ручное форматирование, без DateComponentsFormatter) |
| `Providers.swift` | `ScheduleProvider`, `ManualProvider`, `MockProvider`, `RemoteProvider` (заготовка) |
| `DemoData.swift` | демо-рейс 016А, `sampleHistory`, фиксированное «сейчас» |
| `TripCodec.swift` | JSON-кодеки рейса и истории (`ISO8601`, `sortedKeys`) |
| `ScheduleCatalog.swift` | индекс и поиск расписаний (см. §4.3) |
| `StationCatalog.swift` | справочник станций |
| `ReverseTrip.swift` | `TripReversal.reversed(_:turnaround:)` — обратный рейс с сохранением стоянок/длительностей |
| `SavedRoutes.swift` | закреплённые маршруты: `SavedRoute`, `SavedRoutesCodec`, `SavedRoutesMatcher` |
| `RouteGeometry.swift` | проекция, расстояние (haversine), интерполяция, `sanitize` (ремонт выбросов), `simplify` (DP) |
| `RouteGeometryProvider.swift` | `RoutePath`, `PolylineCodec` (precision 5), Straight/Bundled/Remote-провайдеры, кеш |
| `TutuTimetable.swift` | онлайн-клиент tutu.ru (доска станции + страница маршрута, кеши 30 мин / 24 ч) |
| `LocationEstimator.swift` | `SpeedSample`, `DelayEstimator.estimate(...)` (EMA, deadband, клампы) |
| `WagonChecklist.swift` | модель учёта вагона: 38 пунктов, 3 раздела, `ChecklistProgress`, `ChecklistCodec` |

Время везде — **абсолютные `Date`** + IANA `timeZoneID`; никакой логики «сейчас» внутри ядра, только
переданный `now`. UI не создаёт `Date()` — берёт `store.now` или переданное значение.

---

## 6. Состояние и хранение

- `TripStore` (`@MainActor ObservableObject`): текущий рейс, `runtime`, задержка, история, `now`, флаги
  презентаций (`isShowingNewTrip`, `isShowingDelaySheet`, `selectedStationID`), `lastFinishedTrip`,
  `canStartReverseTrip`, `startReverseTrip`, `startTrip`, `endTrip`, `setDelay`, `updateStation`,
  `addStation/removeStation/moveStation`, `deleteHistory`, `loadDemoTrip`, `refresh`.
  Демо-режим: аргументы `-demo`, `-screen <name>`, `-scrolled`.
- `PinnedRoutesStore`: закреплённые маршруты (до 20, `touch` поднимает наверх), JSON в UserDefaults.
- `ChecklistStore`: один `CheckedWagon` на текущий рейс, `Application Support/checklists.json`.
- `TripPersistenceStore`: Application Support (+ App Group, когда есть entitlement): `current-trip.json`,
  `history.json`, `delay.json`.
- `CacheMaintenance`: раз в 7 дней чистит `URLCache`, `Caches/RouteGeometry`, старые временные файлы;
  дата последней очистки — в UserDefaults; пользовательские данные не трогает.
- `LiveActivityService`/`LiveActivityBridge`: старт/обновление/завершение активности, перекраска при смене
  акцента, троттлинг 30 с.

---

## 7. Экраны

### 7.1 Рейс (`TripScreen`)
- Шапка: «Поезд 016А», маршрут + диапазон дат («3 — 4 дек»), `StatusChip` (по графику / опаздывает / впереди),
  меню «⋯» → «Завершить рейс», «Завершить и обратно», «Изменить задержку».
- Hero (`HeroCard`): подпись фазы, станция, крупный таймер (64 / 40 pt) **акцентным цветом**,
  «прибытие 14:32 · сегодня/завтра/4 дек», линия прогресса с точкой, соседние станции, строка
  «в пути · осталось станций · км».
- Карта (`RouteMapCard`): Apple MapKit в тёмном оформлении, линия маршрута, станции, метка поезда по
  времени между станциями; «схема» — когда геометрия упрощена/есть выбросы; тап → полноэкранная карта
  (стеклянные кнопки: закрыть, «к поезду», «весь маршрут»).
- Блок данных: «Отправление» (план/факт/задержка) и «Платформа» (лево/право/—, стоянка).
- Маршрут: таблица с рельсом, узлами (пройдено/текущая/будущие/техстанция), временами, стоянкой
  **акцентным цветом**, км, стрелкой платформы, разделителями дней («4 ДЕКАБРЯ»).
- Тап по станции → `StationSheet`; долгое нажатие → заметка / сторона платформы.
- `MiniTimerPill` появляется при прокрутке hero за верх.
- Пустое состояние: «Нет активного рейса», «Начать рейс», «Обратный рейс» (если доступен).

### 7.2 Новый рейс (`NewTripScreen`)
Закреплённые маршруты (если черновик пуст) → Откуда → Куда → Поезд → Дата (только дата) →
предпросмотр расписания (таблица с временами, стоянками, платформами, км) → «Начать рейс».
Время не вводится вручную: берётся из шаблона. Подсказки появляются с первого символа, списки
прокручиваются, «Куда» при пустом запросе показывает достижимые конечные.
При включённом онлайн-режиме блок «Поезда · tutu» тянет реальные рейсы (loading / ошибки / «Повторить» /
офлайн-фолбэк).

### 7.3 Станция (`StationSheet`)
Название + «4 декабря, пт · время местное UTC+4 · Саратов», времена прибытия/отправления (план зачёркнут,
факт с задержкой), сторона платформы (сегмент), тумблер «Напомнить на этой станции», заметка (без примера,
64 pt), закреплённая кнопка «Готово». Влезает в `.medium`.

### 7.4 Задержка (`DelaySheet`)
Круглые −/+, крупное число, быстрые чипы, сегмент «Вручную / По GPS». GPS: разрешение, живая скорость,
оценка по оставшемуся расстоянию или по скорости, «Применить оценку»; без фона, без падений.

### 7.5 История
Поиск по номеру/станциям, фильтр «Все / С задержкой / По графику», сводка, график задержек,
месячные группы, свайп/контекст «Удалить», пустое состояние.

### 7.6 Учёт (`ChecksScreen`)
Прогресс-карточка и три раскрывающихся раздела: **Приёмка**, **В пути**, **Сдача** (38 пунктов,
13 обязательных). Типы: тумблер, число со степпером, текст, выбор. Кнопки «Завершить приёмку» и
«Сдать вагон» (закрывают учёт, сохраняют запись в рейсе). Без рейса — пустое состояние.

### 7.7 Настройки
Индекс: → «Внешний вид» (тема, акцент 6 + свой цвет, стекло, язык, крупный таймер, меньше анимаций),
→ «Уведомления» (мастер, интервалы, пять видов, звук/вибрация, статус доступа).
Инлайн: «Время» (МСК / Местное / Авто + секунды/время отправления/24 ч), «Рейс» (техстанции,
автопрокрутка, карта, подтверждение, демо-рейс), «Онлайн-расписание» (tutu + проверка), «Данные»
(история, очистка, подсказки, кэш), «О приложении» (версия/сборка).

---

## 8. Карта: как считается

1. `RouteGeometryLoader` (single-flight) грузит `RoutePath`: Remote → Bundled → Straight.
2. `RouteMapComposer` строит координаты станций, ремонтирует выбросы (`sanitize`), сглаживает «иглы»
   (отклонение от хорды >25 км и >35 % длины хорды), отбрасывает точки, далёкие от линии (>25 км),
   считает доли станций по длине пути.
3. Метка поезда: `t = (now − отправление текущей) / (прибытие следующей − отправление текущей)`,
   координата — интерполяция по реальной полилинии между долями станций (никогда по прямой через весь маршрут).
4. Камера: текущий перегон, целиком — только если станций <3 или неизвестна текущая.
5. Никаких сторонних тайлов: по требованию пользователя базовая карта — **Apple**, тёмная, POI выключены.

---

## 9. Виджеты и Live Activity

- App Group `group.ru.konduktor.app`, файлы `current-trip.json` + `delay.json`.
- Small / Medium / 3 аксессуара экрана блокировки; данные — `WidgetStorage`, таймлайн по границам событий
  и каждые 15 минут.
- Live Activity (16.1+, API 16.2+): 
  - Lock Screen: строка 1 — номер поезда + чип задержки; строка 2 — станция · км · время прибытия;
    строка 3 — **таймер**, затем подпись «ДО ПРИБЫТИЯ / ДО ОТПРАВЛЕНИЯ / ДО КОНЦА РЕЙСА»;
    строка 4 — полоса 3 pt. После события (+60 с) таймер заменяется на «—» серым, подпись
    «ОБНОВИТЕ ПРИЛОЖЕНИЕ», станция гаснет.
  - Прогресс: в пути растёт по текущему перегону, на стоянке **стекает к нулю** (серая), финиш — полная серая.
    Доли считаются во вьюхе по `segmentStart/segmentEnd`, чтобы полоса двигалась без обновлений.
  - Dynamic Island: compact — иконка + номер слева, таймер справа без пустых полей; expanded — одна строка
    (номер, таймер 26, подпись) + полоса снизу; minimal — иконка.
  - Акцент передаётся в `ContentState.accentHex` (не зависит от App Group).

---

## 10. Уведомления

- Типы: прибытие, отправление, изменение задержки, начало рейса, конец рейса, напоминание по станции.
- Категории и действие «Открыть рейс»; «Завершить»/«Отложить» удалены как навязчивые.
- Уровень `.active` (timeSensitive убран), relevance 0.7/0.6/0.5/0.4/0.2/0.2.
- Дефолты: прибытие/отправление/задержка — вкл; старт/финиш/напоминание — выкл.
- Задержка уведомляет только при изменении ≥5 мин; лимит 90 с на рейс для «мгновенных»; максимум 12
  запланированных событий; ID `trip-<uuid>-<station>-arr|dep|rem`, diff-reconcile без removeAll.
- Звуки: `arrival.wav` (880→1320 Гц), `departure.wav` (1320→880), `reminder.wav` (990+4950) —
  генерируются `Tools/make_sounds.py`, уважают тумблер «Звук».

---

## 11. Дизайн-система

`Shared/Theme/Theme.swift` — единственный источник токенов (всё адаптивное, light/dark):

- Цвета: `bg/bgSecondary/elevated/selected/surfaceSubtle/border/borderSubtle`, текст
  `textPrimary/Secondary/Tertiary`, акцент `accent/accentSoft/accentText/onAccent/accentPressed`, статусы
  `ok/warning/error/info`. M3-алиасы (`primary`, `primaryContainer`, `surfaceContainer*`, `outline*`) сохранены.
- Акцент: `Theme.AccentChoice` — amber, lavender, teal, rose, blue, green, **custom** (hex в `display.accentCustom`).
  Для custom всё семейство выводится из базового цвета (pressed −12 %, текст 70/30 к белому/чёрному,
  onAccent по WCAG, disabled 40 %), иконка автоматически меняется на серую (`AppIconGrey`).
- Типографика: hero 54/64, h1 26, h2 20, h3 16, body 14, data 13 mono, caption 10/11, все цифры
  `monospacedDigit()`; таймеры в фиксированных слотах, чтобы не дёргались.
- Геометрия: радиусы card 16, hero 22, inner 12, button 14, chip 8, sheet 20; отступы screen 14, card 12,
  block 10, gap 8; высоты button 44, field 44, row 48.
- Компоненты: `Panel`, `Rule`, `SectionLabel`, `DataPair`, `BarChip`, `SegmentedBar`, кнопки
  filled/tonal/outlined/text, `Chip`, `IconBadge`, поля, `HintCard`.
- Liquid Glass: только для плавающих контролов на iOS 16.4+/26 (`Theme.Glass`, `Platform.isGlass`,
  тумблер «Стекло»); карточки, строки и поля — всегда плоские.

---

## 12. Локализация

`App/Resources/Localizable.xcstrings` — **443 ключа** ru+en. Правило: любой новый литерал в `Text("…")`
добавляется в каталог, иначе падает гейт `python3 Tools/check_l10n.py` (он вытаскивает кириллические
литералы из Swift, нормализует интерполяции в `%lld`/`%@`). Виджет-таргет компилирует тот же каталог.
Смена языка: настройка «Язык» пишет `AppleLanguages`, применяется после перезапуска (плюс locale для дат).

---

## 13. Тесты и проверки

- `Packages/Core/Tests/CoreTests` — **122 теста**: движок времени (14), форматирование (5), кодеки (3),
  провайдеры (3), каталог (32), геометрия (27), обратный рейс (9), закреплённые маршруты (8),
  зоны станций (3), онлайн tutu (8), чек-листы (6), поиск нового рейса (4).
- Запуск локально: `docker run --rm -v /root/konduktor:/w -w /w swift:5.10-jammy bash -lc "swift test --package-path Packages/Core"`.
- `python3 Tools/check_l10n.py` — гейт локализации.
- `Tools/make_icon.py --check` — размеры/режим/наборы иконок; `Tools/make_sounds.py` — детерминированные wav.
- Статический аудит API: запрещены @Observable/@Bindable, `.sensoryFeedback`, `symbolEffect`,
  `phaseAnimator`, `Tab {}`, `safeAreaBar` и т.п.; всё новее iOS 16 — только под `#available`.
  Известная ловушка: **статические хранимые свойства внутри generic-типов запрещены** (уже дважды
  ловили на `BarChip` и `SegmentedBar`) — метрики выносятся в файловый enum.

---

## 14. CI и сборка

`.github/workflows/build.yml` — macOS (`macos-26`), только `workflow_dispatch`/PR в main:
1. выбор Xcode 26, `brew install xcodegen`, `pip install pillow`, `swiftlint` (не блокирует);
2. `python3 Tools/make_icon.py`, `python3 Tools/make_sounds.py`, `xcodegen generate`;
3. `MARKETING_VERSION` из проекта, `CURRENT_PROJECT_VERSION = github.run_number`;
4. `xcodebuild build-for-testing` (симулятор без запуска рантайма) и `xcodebuild archive`
   с `CODE_SIGNING_ALLOWED=NO CODE_SIGN_REQUIRED=NO`;
5. `Payload/Konduktor.app` → `ditto` → `Journey.ipa`, артефакт `ipa` (14 дней).

`.github/workflows/core.yml` — ubuntu, на push/PR (пути `Packages/Core/**`, `Tools/**`,
локализация, иконки, звуки): `python3 Tools/check_l10n.py`, `python3 Tools/make_icon.py --check`,
перегенерация звуков с побайтовой сверкой `App/Sounds/*.wav`, затем
`swift build`/`swift test --package-path Packages/Core`.

Репозиторий **публичный**, поэтому macOS-раннеры бесплатны; очередь на них иногда длинная,
и GitHub пару раз отменял job без шагов (не ошибка кода — просто перезапуск).

Ссылка на последнюю зелёную сборку: run `47193310808`, артефакт `15769066447` (сборка 5c7c5de);
после неё идут правки раунда 20 (`947d38c`).

---

## 15. Известные ограничения

1. **App Group недоступна в самоподписанной сборке** (нет entitlement при re-sign): виджеты на домашнем
   экране не видят данные рейса и остаются на дефолтном акценте; Live Activity и остров работают, потому
   что акцент и данные идут в `ContentState`.
2. **Иконка в уведомлениях** обновляется не сразу — iOS кеширует её по bundle id; помогает переустановка.
3. Полного покрытия «все поезда РФ» нет: 225 реальных маршрутов с остановками, собранных по станциям
   Саратовской области и соседям; для остальных — онлайн-поиск tutu и/o фолбэк на офлайн.
4. Геометрия маршрута: реальные полилинии есть только для отдельных поездов; остальное — прямые между
   станциями с ремонтом выбросов, поэтому линия «схематичная» (бейдж «схема»). Координаты 127 опорных
   станций реальные, остальные — интерполированы и могут быть неточны.
5. Часовые пояса: у остановок в `schedules.json` нет своего пояса, он берётся из справочника станций;
   для новых станций пояс выводится по соседям (может ошибаться на границах поясов).
6. GPS-оценка опоздания зависит от сигнала и не работает в фоне (by design).

---

## 16. Как продолжить

```bash
# тесты ядра
docker run --rm -v /root/konduktor:/w -w /w swift:5.10-jammy bash -lc "swift test --package-path Packages/Core"

# локализация
python3 Tools/check_l10n.py

# иконки и звуки
python3 Tools/make_icon.py && python3 Tools/make_sounds.py

# данные: обновить расписания из tutu + координаты
python3 Tools/fetch_tutu.py --stations Tools/stations.txt --out Packages/Core/Sources/Core/Resources/real_trains.json
python3 Tools/merge_real.py
python3 Tools/gen_coords.py

# сборка IPA (macOS, GitHub Actions)
curl -X POST -H "Authorization: token $TOKEN" \
  https://api.github.com/repos/0x04A1A430/konduktor/actions/workflows/build.yml/dispatches \
  -d '{"ref":"main"}'
```

Правила, которые нельзя нарушать: iOS 16 APIs (новее — под `#available`), никаких `Date()` в UI
(только `store.now`), все цвета/размеры — из `Theme`, все строки — в каталоге и зелёный `check_l10n.py`,
статические свойства — не внутри generic-типов, App Group id — `group.ru.konduktor.app`.
