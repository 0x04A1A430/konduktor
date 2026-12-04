# AGENTS.md — Journey. (пассажирский вагон, iOS)

Этот файл — контракт для любого агента, который работает с репозиторием.
Читать целиком перед первой правкой. Всё, что здесь написано, проверено на практике:
на эти грабли уже наступали, и они стоили сборок.

---

## 1. Что за проект

**Journey.** — iOS-приложение (iOS 16.0+) для проводника пассажирского вагона:
расписание поезда с реальными остановками, обратный отсчёт до прибытия/отправления,
стоянки, платформы, заметки, опоздание (вручную и по GPS), обратный рейс, история,
учёт приёмки/сдачи вагона, уведомления, виджеты и Live Activity.

| Параметр | Значение |
|---|---|
| Отображаемое имя | `Journey.` (с точкой) |
| Bundle ID | `ru.journey.app` (виджет `.widget`, тесты `.tests`) |
| App Group | `group.ru.journey.app` (с префиксом команды через Info.plist) |
| Версия | `1.2`, номер сборки = `github.run_number` |
| Языки | русский (основной) + английский |
| Тема | светлая / тёмная / системная, 6 акцентов + свой цвет |
| Режим работы | офлайн по умолчанию, онлайн-поиск tutu.ru — опция |

Репозиторий публичный: macOS-раннеры GitHub Actions бесплатны.
Работа ведётся на Linux-хосте, **Xcode здесь нет** — компиляция только через CI.

---

## 2. Стек и архитектура

- SwiftUI, iOS 16.0 deployment target, портрет.
- Состояние: `ObservableObject` / `@Published` / `@EnvironmentObject`. **Никаких** `@Observable` и `@Bindable` (iOS 17).
- Локальное ядро — SPM-пакет `Packages/Core` (только Foundation, собирается на Linux).
- Карта — MapKit через `UIViewRepresentable` (`MKMapView`), без сторонних тайлов.
- Live Activity — ActivityKit, всё под `if #available(iOS 16.2, *)`; типы 16.1+.
- Уведомления — `UNUserNotificationCenter`, категории и действия, кастомные wav.
- Локация — CoreLocation, только `requestWhenInUseAuthorization`, без фона.
- Сборка проекта — XcodeGen из `project.yml`; `.xcodeproj` в репозиторий не коммитится.
- SPM-зависимостей нет.

### Структура

```
project.yml                  XcodeGen: таргеты App, Widget, AppTests; Shared/ в App и Widget
App/
  KonduktorApp.swift         @main, AppDelegate, акцент-обсервер, локаль, чистка активностей
  Screens/
    RootView.swift           TabView: Рейс / Учёт / Настройки, демо-роутинг -screen
    Trip/                    TripScreen, HeroCard, RouteCard, RouteRow, StatusChip,
                             MiniTimerPill, EmptyTripView, StationSheet, DelaySheet(+GPS),
                             RouteMapCard, RouteMapFullScreen
    NewTrip/NewTripScreen.swift   закреплённые, откуда/куда, поезд, дата, график
    History/HistoryScreen.swift   поиск, фильтры, график задержек, CSV
    Checks/ChecksScreen.swift     «Учёт»: приёмка / в пути / сдача
    Settings/                SettingsScreen, AppearanceSettingsScreen,
                             NotificationSettingsScreen, NotificationSoundsScreen
  Components/                Buttons, Chip, Fields, IconBadge, HintCard, Primitives, SegmentedBar
  Services/                  TripPersistenceStore, NotificationService, NotificationSoundCatalog,
                             LiveActivityService, LocationService, TutuScheduleService,
                             CacheMaintenance, AppIconChanger, Haptics, TimeDisplay,
                             QuickActions, AppPreferences, AppStorageKeys, ChecklistPDF, HistoryCSV
  Store/                     TripStore, PinnedRoutesStore, ChecklistStore, StationMemoryStore
  Sounds/                    arrival.wav, departure.wav, reminder.wav (генерируются скриптом)
  Resources/Localizable.xcstrings   ru+en, сейчас 478 ключей
  Assets.xcassets            AppIcon + 7 альтернативных наборов, AccentColor, LaunchBackground
Shared/
  Theme/Theme.swift          токены: цвета, типографика, отступы, радиусы, метрики
  Theme/Glass.swift          Platform.isGlass, обёртки Liquid Glass
  AppGroup.swift             резолв App Group из Info.plist с фолбэком
  Activities/TripActivityAttributes.swift   attributes + ContentState + derivedState
Widget/                      KonduktorWidget, WidgetViews, WidgetTimelineProvider, WidgetStorage
Packages/Core/Sources/Core/  модели, время, каталоги, геометрия, чек-листы, кодеки
Packages/Core/Tests/CoreTests/  157 тестов
Tools/                       генераторы и проверки (см. §8)
docs/                        overview.md, decisions.md, design-v4.md, contract.md, api.md
.github/workflows/           build.yml (macOS → IPA), core.yml (ubuntu → тесты и гейты)
```

---

## 3. Обязательные правила Swift

1. **iOS 16** — единственный deployment target. Всё новее (16.1, 16.2, 16.4, 17, 26) — только под
   `@available` / `if #available`.
2. **`Text(...).foregroundStyle(...)` — это iOS 17.** На iOS 16 у `Text` работает только
   `.foregroundColor(...)`. Модификатор `.foregroundStyle(...)` на произвольном `View` — можно.
   Уже ломали сборку на этом.
3. **Никаких статических хранимых свойств внутри generic-типов.** `enum Metrics` внутри
   `struct BarChip<Content: View>` не компилируется. Метрики выносить в файловый
   `private enum ...Metrics`.
4. **`TimelineView` внутри регионов Dynamic Island не рисуется.** Регион остаётся пустым,
   при этом пилюля занимает место. В острове — только обычные `Text`/`Image`/`ProgressBar`.
5. **`Text(timerInterval:countsDown:)` жадный по ширине.** В компакте обязательно
   `.frame(width:, alignment: .trailing)` + `minimumScaleFactor`, иначе пилюля растягивается.
6. **Не создавать `Date()` в UI.** Время берётся из `TripStore.now` / `runtime.now` / инъекции.
   В Core `Date()` запрещён вообще (детерминизм тестов).
7. **Одно `@MainActor`-состояние на экран.** Сторы — `@MainActor final class ... : ObservableObject`.
8. **Никаких сетевых вызовов из UI напрямую** — только через сервисы (`async throws`).
9. Файлы держать сбалансированными по скобкам; после правки прогонять линт-скрипты (§8).

---

## 4. Дизайн-система (не хардкодить)

Единственный источник — `Shared/Theme/Theme.swift`. В вью **нельзя** писать цвета, размеры
шрифтов, радиусы и отступы числами.

- Цвета: `Theme.Color.bg/bgSecondary/elevated/selected/surfaceSubtle/border/borderSubtle`,
  текст `textPrimary/textSecondary/textTertiary`, акцент `accent/accentSoft/accentText/onAccent`,
  статусы `ok/warning/error/info`.
- Акцент: `Theme.AccentChoice` — amber/lavender/teal/rose/blue/green/custom. Для custom всё
  семейство выводится из HEX (pressed, text, onAccent по WCAG, disabled), иконка становится серой.
- Типографика: `Theme.Typo.*`; все цифры — `.monospacedDigit()`; таймеры в фиксированных слотах.
- Геометрия: `Theme.Radius.*`, `Theme.Space.*`, `Theme.Metric.*`.
- Компоненты: `Panel`, `Rule`, `SectionLabel`, `DataPair`, `BarChip`, `SegmentedBar`,
  `PrimaryButton`/`SecondaryButton`/`GhostButton`/`QuietButton`, `Chip`, `IconBadge`, поля, `HintCard`.
- Liquid Glass — только для плавающих контролов и только через `Theme.Glass` / `Platform.isGlass`.
  Карточки, строки и поля — всегда плоские.

---

## 5. Локализация — жёсткий гейт

Любой пользовательский литерал живёт в `App/Resources/Localizable.xcstrings` с переводами ru+en.
Проверка:

```bash
python3 Tools/check_l10n.py         # l10n ok: N keys
python3 Tools/check_l10n.py --strict # то же, но падает при пропуске (используется в CI)
```

Скрипт вытаскивает строковые литералы из Swift, нормализует интерполяции в `%lld`/`%@`
и сверяет с каталогом. Одиночные символы игнорируются.
Если правишь `Localizable.xcstrings` руками — сохраняй сортировку ключей,
`ensure_ascii=False, indent=2`.

---

## 6. Данные расписаний

```
Tools/fetch_tutu.py  →  Tools/real_trains.json        (парсер tutu.ru, кеш в /tmp/tutu-cache)
Tools/merge_real.py  →  Packages/Core/Sources/Core/Resources/schedules.json
Tools/gen_coords.py  →  Packages/Core/Sources/Core/Resources/station_coords.json
Tools/fetch_rail_geometry.py → Packages/Core/Sources/Core/Resources/rail_legs.json
```

- `schedules.json` — компактная схема `{"v":1,"trains":[{"n","r","d","z","s":[...]}]}`;
  у остановок `a`/`d` — смещения в минутах, `t` — техстоянка, `p` — сторона платформы.
- `stations.json` — `{name, timeZoneID, esr}`.
- `station_coords.json` — `[lat, lon]`, 4 знака; 127 опорных точек реальные, остальные
  достроены интерполяцией и топологическим ремонтом.
- `rail_legs.json` — перегоны между соседними станциями в polyline precision 5
  (ключ `A|B`, сортировка по имени), читается `RailLegStore`.
- `bundled_geometry.json` — реальные полилинии поездов (демо), не путать с `rail_legs.json`.

Правила: генераторы детерминированы (повторный прогон даёт те же байты), данные проверяются
валидаторами внутри скриптов, `rail_legs.json` держим < 3 МБ (упрощение Дугласа–Пекера 60–90 м).

---

## 7. Время и движок (Core)

- Время хранится абсолютными `Date` + IANA `timeZoneID`; станции — `arrival`/`departure`.
- `TripEngine.evaluate(trip:now:delay:)` — чистая функция: фазы, текущая/следующая станция,
  countdown, прогресс, сдвиг задержкой (только события ≥ `Delay.recordedAt`), монотонность.
- `TripProgress.barValue(runtime)` — доля полосы: в пути растёт по текущему перегону,
  на стоянке идёт назад, на финише 1.
- `TripFormat` — ручное форматирование (`countdown`, `clock`, `shortDate`, `signedMinutes`),
  без `DateComponentsFormatter`.
- `TripClock` (не `Clock` — конфликт с Swift.Clock) для инъекции времени.
- Живые активности считают состояние сами через `TripActivityAttributes.derivedState(at:)`
  по вшитому в атрибуты расписанию: приложение в блокировке не просыпается.

---

## 8. Скрипты и гейты

```bash
python3 Tools/check_l10n.py            # локализация
python3 Tools/check_icons.py           # 8 наборов иконок: 1024², RGB, Contents.json
python3 Tools/make_sounds.py           # пересобрать wav (детерминированно)
python3 Tools/make_icon.py --check      # исторический процедурный генератор (не в CI)
python3 Tools/gen_coords.py            # координаты станций + отчёт
python3 Tools/merge_real.py            # собрать schedules.json из real_trains.json
docker run --rm -v /root/konduktor:/w -w /w swift:5.10-jammy \
  bash -lc "swift test --package-path Packages/Core"     # 157 тестов
```

---

## 9. CI и сборка IPA

- `.github/workflows/build.yml` — macOS, только `workflow_dispatch` (и PR в main).
  Шаги: выбор Xcode 26 → `brew install xcodegen` → pillow → `xcodegen generate` →
  `xcodebuild build-for-testing` → unsigned `archive` → `Payload` → `Journey.ipa` → артефакт `ipa`.
  `MARKETING_VERSION` берётся из `project.yml`, `CURRENT_PROJECT_VERSION = github.run_number`.
- `.github/workflows/core.yml` — ubuntu: `check_l10n --strict`, `check_icons`, проверка wav,
  `swift test`.
- macOS-раннеры иногда отменяют job **до первого шага**: пустой список jobs, нет лога, нет `error:`.
  Это инфраструктура — просто перезапустить, код не трогать.
- Реальная ошибка компиляции видна только в логе job: `grep -a "error:"`.

Дispatch и логи:

```bash
TOKEN=$(printf "protocol=https\nhost=github.com\n\n" | git credential fill | sed -n 's/^password=//p')
curl -X POST -H "Authorization: token $TOKEN" -H "Accept: application/vnd.github+json" \
  https://api.github.com/repos/0x04A1A430/konduktor/actions/workflows/build.yml/dispatches \
  -d '{"ref":"main"}'
```

---

## 10. Git и коммиты

- Автор и коммиттер: `xudca <204904978+0x04A1A430@users.noreply.github.com>`.
- Conventional Commits: `feat:`, `fix:`, `chore:`, `docs:`, `refactor:`; сообщение по-английски,
  коротко и по делу.
- Один коммит — одна логическая пачка (например, «алиасы темы» отдельно от «мёртвых функций»),
  чтобы откатывать точечно.
- После каждой пачки: тесты ядра, `check_l10n`, затем сборка **всех** таргетов (App + Widget + Activity).
- Force-push в `main` не делаем. `.xcodeproj` не коммитим.

---

## 11. Live Activity и Dynamic Island — отдельная зона боли

- Локскрин-баннер **всегда шириной экрана** (408 pt на 430, 371 на 393). API сузить нет.
  Визуально «карточкой» делаем так: `.activityBackgroundTint(.clear)` + внутренняя
  скруглённая подложка с отступами 12/6.
- Компакт: иконка + таймер. Развёрнутый: иконка + номер, таймер, станция, время прибытия, полоса.
- В регионах острова нельзя: `TimelineView`, жадные `Spacer`/`maxWidth`, `GeometryReader`, glass.
- Таймер в острове — `Text(timerInterval:countsDown:)` в фиксированном слоте 46 pt (компакт) / 92 pt (развёрнутый).
- Пересоздание активности (end + request) даёт «мигание» баннера: держим не чаще одного раза в 60 с,
  обычные обновления — через `update`.
- Старые активности прошлых сборок гасятся при запуске: `endActivitiesOncePerBuild()` по `CFBundleVersion`.
- Модификаторы `isDynamicIslandLimitedInWidth` в используемом SDK нет — не ссылаться.

---

## 12. Уведомления

- Шесть видов: прибытие, отправление, изменение задержки, начало рейса, конец рейса, напоминание по станции.
- Категории регистрируются в `makeCategories()`; действие одно — «Открыть рейс».
  Старые ID (`snooze5`, `delayPlus5`, `muteTrip`) остаются обработчиками ради уже доставленных уведомлений.
- Дефолты: прибытие/отправление/задержка включены, старт/финиш/напоминание выключены.
- Звук на каждый вид настраивается в «Настройки → Уведомления → Звуки уведомлений»
  (`NotificationSoundCatalog`), общий выключатель — `notif.sound`.
- Лимит запланированных событий — 12; ID `trip-<uuid>-<station>-arr|dep|rem`; diff-reconcile.
- Изменение интервалов/переключателей пересобирает очередь (`TripStore` слушает `UserDefaults`).

---

## 13. Что нельзя ломать

- Полностью офлайновый сценарий: расписание, справочники, координаты — в бандле.
- Обратный рейс ищется по реальному расписанию (047Ж → 047Й), зеркало — только фолбэк.
- Учёт вагона: 38 пунктов, 13 обязательных, минимумы количеств (огнетушители ≥2 и т.п.).
- Данные пользователя: рейс, история, закреплённые, чек-листы, память станций — версионированы
  (`schemaVersion`), битый файл уводится в `.bak`, ничего не удаляется молча.
- App Group может отсутствовать в переподписанной сборке — код обязан работать без неё
  (`AppGroup.defaults` падает в `.standard`).

---

## 14. Быстрый чек-лист правки

1. Прочитать этот файл и `docs/overview.md`.
2. Сделать правку, не выходя за токены/локализацию/API-пределы.
3. `python3 Tools/check_l10n.py` (и `--strict` при новых строках).
4. `docker run ... swift test --package-path Packages/Core`.
5. Коммит, push, dispatch `build.yml`, дождаться зелёного артефакта.
6. Если правил карту/активность — проверить на устройстве: карта, пилюля, локскрин, AOD.
