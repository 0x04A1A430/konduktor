# Journey.

Внутреннее iOS-приложение для проводника пассажирского вагона: показывает текущий рейс, отсчёт до
ближайшего события (прибытие на станцию или отправление), отставание поезда и маршрут целиком.
Работает без сети — расписание хранится на устройстве, экран обновляется по локальным часам.

- iOS 16.0 и новее, только портретная ориентация.
- Тёмная тема всегда (`UIUserInterfaceStyle: Dark`), без светлой.
- Интерфейс на русском, английские переводы лежат в строковом каталоге.
- Отображаемое имя на домашнем экране — «Journey.» (`CFBundleDisplayName`); продукт, модуль и
  bundle id остались `Konduktor` / `ru.konduktor.app` ради подписи и CI.

## Архитектура

- `Packages/Core` — чистый Swift, только Foundation: модели, `TripEngine` (фазы рейса, статусы станций,
  сдвиг событий отставанием), форматирование времени. Собирается и тестируется на Linux через
  `swift test --package-path Packages/Core`.
- `App` — SwiftUI: `TripStore` (`ObservableObject`, `@MainActor`) как единственный источник состояния,
  экраны читают `store.now`, а не `Date()`.
- `Widget` — WidgetKit-расширение с тем же Core; данные идут через App Group
  `group.com.example.konduktor`.
- Общие стили и компоненты — `Shared/Theme` (`Theme.Color/Space/Radius/Typo`, стекло для iOS 26) и
  `App/Components`.

Контракт API и правила имён: `docs/contract.md`. Решения там, где спецификация молчит: `docs/decisions.md`.
Формат серверного расписания (пока заглушка): `docs/api.md`.

## Сборка

Проект генерируется из `project.yml` через XcodeGen, `.xcodeproj` в репозиторий не коммитится.

```
brew install xcodegen
xcodegen generate
open Konduktor.xcodeproj
```

CI — GitHub Actions на macOS-раннере (`.github/workflows/build.yml`, запуск вручную через
`workflow_dispatch`): выбирает Xcode 26, ставит XcodeGen, собирает тесты на симуляторе, затем
`xcodebuild archive` без подписи и складывает неподписанный IPA в артефакт `ipa` (хранится 14 дней).
Отдельный workflow `core.yml` гоняет `swift test` для `Packages/Core` на Ubuntu.

## Установка IPA

1. Скачать артефакт `ipa` из завершённого запуска Actions и распаковать архив с `.ipa`.
2. Установить [Sideloadly](https://sideloadly.io) на ПК или Mac, подключить iPhone по кабелю.
3. Перетащить `.ipa` в Sideloadly, указать Apple ID (бесплатный сертификат) и нажать Start.
4. На iPhone: «Настройки → Основные → VPN и управление устройством» — доверять профилю разработчика.
5. Бесплатная подпись живёт 7 дней; по истечении повторить установку, данные приложения сохраняются.

## Демо-режим

Приложение умеет стартовать с фиктивным рейсом 016А и зафиксированными часами — удобно для проверки вёрстки
и скриншотов. Аргументы запуска передаются в схеме Xcode (Product → Scheme → Edit Scheme → Arguments):

```
-demo
-demo -screen trip
-demo -screen history
```

`-screen` открывает нужную вкладку при старте, `-demo` поднимает демо-рейс с отставанием +12 минут.
