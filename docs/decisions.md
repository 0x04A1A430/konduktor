# Decisions

Решения, принятые там, где спецификация молчит.

## Репозиторий и окружение

- Репозиторий публичный (`0x04A1A430/konduktor`): macOS-раннеры в публичном репозитории не расходуют платные минуты.
- Часовой пояс сборки не важен: все даты в Core — абсолютные `Date`, зоны станций хранятся как IANA-идентификаторы.
- Скриншот-джобы из CI убраны: IPA проверяется вручную на устройстве.

## Архитектура

- `Packages/Core` — Foundation-only, собирается и тестируется на Linux (`swift test`).
- Протокол текущего времени называется `TripClock`, а не `Clock` (конфликт с `Swift.Clock`).
- Отставание хранится как `Delay(minutes:recordedAt:)` и сдвигает только события начиная с `recordedAt`.
- `TripStore` — `ObservableObject` + `@MainActor`, доступ через `@EnvironmentObject`.
- Хранилище: Codable JSON в App Group контейнере; никакого SwiftData.

## Платформа

- Deployment target 16.0 у App/Widget/Core; весь код iOS 17+/26+ живёт только в обёртках `Theme/Glass.swift` и под `#available`.
- `.safeAreaBar(edge:)` не используется (такого API нет) — вместо него `.safeAreaInset(edge:)`.
- `widgetRenderingMode` и `widgetAccentable()` доступны с 16.0, гейт не нужен.
- iOS 16.4-симулятор на Xcode 26 не запускается; проверка старых версий — только сборкой с `IPHONEOS_DEPLOYMENT_TARGET 16.0`.

## Локализация

- Исходный язык — русский (`sourceLanguage: "ru"`): ключи каталога совпадают с русским текстом в коде.
- Английские переводы хранятся в том же String Catalog (`localizations.en`), отдельных `.strings` нет.
- Все литералы — ключи каталога, без `NSLocalizedString`: SwiftUI `Text` локализуется автоматически.

## Зависимости
- SFSafeSymbols и Pow удалены из project.yml: в коде нет ни одного обращения, лишние SPM-резолвы в CI дороже, чем польза. Все символы — `Image(systemName:)` с именами из SF Symbols 4.
- `Theme/Effects.swift` не создаётся: анимации собраны на нативных spring/easeInOut (≤0.35 с).
