# Konduktor — internal build contract (source of truth for all code lanes)

Everyone codes against THIS file. Do not invent alternative names. If something is missing,
use the closest name here and note the gap in `docs/decisions.md` (append-only, one line per decision).

## Hard rules

- Target iOS 16.0. Anything newer must be behind `if #available(iOS 26.0, *)` (glass) or `#available(iOS 16.4, *)` (presentationBackground) or `#available(iOS 16.2, *)` (ActivityKit).
- `SWIFT_VERSION 5.0`, strict concurrency `minimal`. All UI types `@MainActor` by inheritance from SwiftUI; store is explicitly `@MainActor`.
- No `Date()` and no `Date.now` anywhere except inside `SystemClock` and demo bootstrap. Views read `store.now`.
- No hardcoded colors/sizes in views: only `Theme.Color.*`, `Theme.Space.*`, `Theme.Radius.*`, `Theme.Typo.*`.
- No `List`/`Form` without `.scrollContentBackground(.hidden)` + `.screenBackground()`.
- No emoji, no second accent color, no pure black, no white blocks.
- SF Symbols must exist in SF Symbols 4 (iOS 16). Use `Image(systemName:)` (SFSafeSymbols optional).
- Forbidden: `@Observable`, `@Bindable`, TipKit, `.sensoryFeedback`, `.fontDesign`, two-param `.onChange`,
  `.scrollPosition`, `.scrollTargetBehavior`, `.contentMargins`, `.defaultScrollAnchor`, `.containerRelativeFrame`,
  `phaseAnimator`, `keyframeAnimator`, `symbolEffect`, `Tab {}`, Charts `SectorMark`, `CLLocationUpdate.liveUpdates`,
  `CLServiceSession`, `ContentUnavailableView`, `.toolbarTitleDisplayMode`, `.visualEffect`, `.safeAreaBar` (does not exist).
- One-param `.onChange(of:perform:)` is fine (iOS 14). `.presentationBackground` only inside `#available(iOS 16.4, *)`.
- There is NO Swift toolchain on this machine: code cannot be compiled locally. Be conservative, no invented APIs.
- Files are LF. No `&&`/`||` chains in PowerShell docs (bash is used anyway).

## Theme API (already implemented in `Shared/Theme/Theme.swift`)

`enum Theme` with nested `Color`, `Space` (xs 4, s 8, m 12, l 16, xl 20, xxl 24, xxxl 32, screen 20),
`Radius` (card 20, hero 28, inner 14, button 18, chip 999), `Typo` (hero, largeTitle, title, headline, body,
subhead, footnote, caption, time).
Modifiers: `.screenBackground()`, `.cardStyle(elevated: Bool = false)`, `.sectionHeader()`.
`Theme.Color`: bgTop, bgBottom, glowAccent, glowBlue, surface, surface2, surface3, sheet, stroke, separator,
textPrimary, textSecondary, textTertiary, accent, accentSoft, onAccent, ok, okSoft, late, lateSoft.

## Glass API (`Shared/Theme/Glass.swift`)

`Platform.isGlass` (iOS 26), `Platform.isIOS16_4`.
`.glassSurface(in: some Shape = Capsule(), tint: Color? = nil, interactive: Bool = false)`.
`GlassGroup(spacing: CGFloat = 12) { content }`.
`.sheetBackground()` (call once on sheet root), `.appTabBarBackground()`, `.appNavBarBackground()`.

## Components API (owned by `App/Components/*`)

```swift
struct PrimaryButton: View { init(_ title: String, systemImage: String? = nil, isEnabled: Bool = true, action: @escaping () -> Void) }
struct SecondaryButton: View { init(_ title: String, systemImage: String? = nil, action: @escaping () -> Void) }
struct GhostButton: View { init(_ title: String, systemImage: String? = nil, action: @escaping () -> Void) }   // dashed accent 40%
struct Chip: View { enum Tone { case neutral, accent, ok, late }
    init(_ title: String, systemImage: String? = nil, tone: Tone = .neutral) }
struct IconBadge: View { init(systemName: String) }
struct LabeledField<Content: View>: View { init(_ label: String, @ViewBuilder content: () -> Content) }  // caption label above 52pt surface2 field
struct AppTextField: View { init(_ label: String, text: Binding<String>, placeholder: String = "") }
struct HintCard: View { init(title: String, message: String, systemImage: String = "sparkles", onClose: @escaping () -> Void) }
enum Haptics { static func selection(); static func impact(); static func success(); static func warning() }
extension View { func onChangeCompat<V: Equatable>(of value: V, perform: @escaping (V) -> Void) -> some View }
```
If a name differs, the SCREEN lane adapts to the component file, not the reverse (components land first).

## Core public API (`Packages/Core`, Foundation only)

`Models.swift` (exists): `PlatformSide {left,right,unknown}`, `Station` (id, name, timeZoneID, arrival: Date?,
departure: Date?, platform, note: String?, isTechnical), `Trip` (id, trainNumber, startDate, stations, routeTitle,
firstDeparture, lastArrival), `Delay` (minutes: Int, recordedAt: Date, seconds, applied(to:)),
`StationStatus {passed,current,upcoming}`, `StationRuntime` (station, arrival, departure, status, id),
`TripPhase {beforeDeparture, inTransit(from: Int), dwelling(at: Int), finished}`,
`UpcomingEvent` (kind: .arrival/.departure, stationIndex, date), `TripRuntime` (trip, now, delay, stations,
phase, nextEvent, countdown: TimeInterval?, progress: Double, currentIndex, nextIndex, previousIndex,
currentStation, nextStation).

To be implemented (lane Core-engine):
```swift
public protocol TripClock { var now: Date { get } }
public struct SystemClock: TripClock { public init() }
public struct FixedClock: TripClock { public let now: Date; public init(now: Date) }
public enum TripEngine {
    public static func evaluate(trip: Trip, now: Date, delay: Delay?) -> TripRuntime
    public static func shiftedEvents(trip: Trip, delay: Delay?) -> [ShiftedEvent]   // struct ShiftedEvent: index, arrival, departure
}
public enum TripFormat {
    public static func countdown(_ interval: TimeInterval) -> String   // "1:12:40" / "41:07"
    public static func clock(_ date: Date, in timeZone: TimeZone) -> String  // "14:32"
    public static func shortDate(_ date: Date, in timeZone: TimeZone) -> String // "3 дек"
    public static func signedMinutes(_ minutes: Int) -> String // "+12 мин" / "−3 мин" / "По графику"
}
```

To be implemented (lane Core-data):
```swift
public struct Config: Sendable { public var remoteBaseURL: URL?; public init(); public static let shared = Config() }
public protocol ScheduleProvider: Sendable { func fetchTrip(trainNumber: String, date: Date) async throws -> Trip }
public struct ManualProvider: ScheduleProvider { public let trip: Trip; public init(trip: Trip) }
public struct MockProvider: ScheduleProvider { public init(); }            // decodes bundled JSON resource
public struct RemoteProvider: ScheduleProvider { public init(baseURL: URL); } // throws ScheduleError.notImplemented
public enum ScheduleError: Error, Equatable { case notImplemented, badResponse, decoding }
public enum DemoData { public static var trip016A: Trip { get }; public static let fixedNow: Date;
                       public static var sampleHistory: [Trip] { get } }
public enum TripCodec { public static func encode(_ trip: Trip) throws -> Data; public static func decode(_ data: Data) throws -> Trip }
public struct TripRecord: Codable, Identifiable, Sendable { public var id: UUID; public var trip: Trip; public var delayMinutes: Int; public var endedAt: Date }
public enum TripRecordsCodec { public static func encode(_: [TripRecord]) throws -> Data; public static func decode(_: Data) throws -> [TripRecord] }
```
Demo trip matches spec §6: train 016А, Москва-Павелецкая → Саратов-1, timezones Europe/Moscow (+3) for all except
Саратов-1 which is Europe/Saratov (+4); 9 stations: Москва-Павелецкая, Рязань-1, Ряжск-1, Мичуринск-Воронежский,
Ртищево-1, Аткарск, Татищево (isTechnical), Саратов-1 — that is 8 names, add «Вертуновка» before Аткарск to make 9;
departures/arrivals must be contiguous in time, стоянки 2–15 мин, first station departure only, last arrival only,
Аткарск note «Стоп-кран у третьего вагона», platform .left on Ряжск-1 and .right on Ртищево-1.
`fixedNow` = 2026-12-03 12:20 MSK (so delay +12 is active and next event is Ртищево-1 arrival).

## Store API (`App/Store/TripStore.swift`, lane Store)

```swift
@MainActor final class TripStore: ObservableObject {
    @Published private(set) var trip: Trip?
    @Published private(set) var runtime: TripRuntime?
    @Published private(set) var history: [TripRecord]
    @Published private(set) var delayMinutes: Int
    @Published var isShowingNewTrip: Bool
    @Published var isShowingDelaySheet: Bool
    @Published var selectedStationID: UUID?
    @Published var now: Date

    init(clock: TripClock = SystemClock(), notifications: NotificationScheduling? = nil, persistence: TripPersistence = .onDisk)
    static func bootstrap() -> TripStore            // reads launch args: -demo -screen <name> -scrolled

    var clock: TripClock
    var currentStation: Station? { get }
    var nextStation: Station? { get }
    func startTrip(_ trip: Trip)
    func endTrip() -> TripRecord?                   // returns record for history
    func setDelay(_ minutes: Int)
    func updateStation(id: UUID, note: String? = nil, platform: PlatformSide? = nil)
    func addStation(_ station: Station)
    func removeStation(id: UUID)
    func moveStation(from: IndexSet, to: Int)
    func deleteHistory(at offsets: IndexSet)
    func refresh()                                  // recompute runtime with clock.now, publish
    func loadDemoTrip()                             // demo trip + delay +12, fixed clock
}
struct NotificationScheduling { func requestAuthorization() async -> Bool; func reschedule(trip: Trip, delay: Delay?, now: Date, leadArrival: Int, leadDeparture: Int) async; func cancelAll() }
enum TripPersistence { case none, onDisk }          // onDisk = Application Support JSON via TripCodec/TripRecordsCodec
```
Screens use `@EnvironmentObject var store: TripStore` and pass sub-views `runtime`/models; sub-views may hold
`@ObservedObject var store: TripStore` where actions are needed. Never create a second store in a view.

## Screen file ownership

- `App/Screens/RootView.swift`, `App/KonduktorApp.swift` — lane Store (tab enum, demo screen routing via `-screen <name>`, HintCard flag `@AppStorage("hint.trip.widget")`).
- `App/Screens/Trip/{TripScreen,HeroCard,RouteCard,RouteRow,StatusChip,MiniTimerPill,EmptyTripView}.swift` — lane Trip screen.
- `App/Screens/Trip/{StationSheet,DelaySheet}.swift`, `App/Screens/NewTrip/NewTripScreen.swift` — lane Sheets.
- `App/Screens/History/HistoryScreen.swift`, `App/Screens/Settings/SettingsScreen.swift` — lane History+Settings.
- `Widget/*` — lane Widgets.
- `Tools/make_icon.py`, `.github/workflows/*` — lane CI.
- Core files — lanes Core-engine / Core-data / Core-tests as above.

## CI contract (`build/CI` lane)

`.github/workflows/core.yml`: on push + PR (paths `Packages/Core/**`), ubuntu-latest, `swift test --package-path Packages/Core`, timeout 15.
`.github/workflows/build.yml`: `workflow_dispatch` ONLY (+ `pull_request` on `phase-*` branches), macos-26,
concurrency cancel-in-progress, timeout 30, steps: checkout, select newest `/Applications/Xcode_26*.app` (fail fast),
`brew install xcodegen` with `HOMEBREW_NO_AUTO_UPDATE=1`, `pip3 install pillow --break-system-packages`,
`python3 Tools/make_icon.py`, `xcodegen generate`, resolve SPM with cache action on `Packages/Core/.build` + derived data,
`swiftlint --reporter github-actions-logging || true`, `xcodebuild test -scheme App -destination 'platform=iOS Simulator,name=iPhone 17'`,
`xcodebuild archive` with `CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY=""`,
`ditto` IPA, upload artifact `ipa` retention 14. No screenshots job.
