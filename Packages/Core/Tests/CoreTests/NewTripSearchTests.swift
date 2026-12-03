import XCTest
@testable import Core

/// Потоки поиска экрана «Новый рейс»: номер поезда цифрами, пара станций
/// и подсказка станции по первым буквам.
///
/// Значения берутся из поставляемого каталога, а не из выдуманных пар:
/// каталог перегенерируется, и тест должен проверять поиск, а не конкретный
/// поезд.
final class NewTripSearchTests: XCTestCase {

    // MARK: Номер поезда цифрами

    func testSuggestTrainsByDigitsFindsNumberFamily() {
        let hits = ScheduleCatalog.suggestTrains("047", limit: 8)
        XCTAssertFalse(hits.isEmpty, "«047» должен находить поезда семейства 047")

        let numbers = hits.map(\.trainNumber)
        XCTAssertTrue(
            numbers.first?.hasPrefix("047") == true,
            "Семейство 047 идёт первым: \(numbers)"
        )
        XCTAssertTrue(
            numbers.contains { $0.hasPrefix("047") && $0.count == 4 },
            "Буквенный суффикс не отсекается: \(numbers)"
        )
    }

    func testDigitsOnlyQuerySurvivesNormalisation() {
        // «47» — то же, что «047»: номер нормализуется до трёх цифр.
        let short = ScheduleCatalog.suggestTrains("47", limit: 8).map(\.trainNumber)
        XCTAssertFalse(short.isEmpty)
        XCTAssertTrue(short.first?.hasPrefix("047") == true, "\(short)")
    }

    // MARK: Пара станций

    func testTrainsFromBalakovoToReachableDestination() throws {
        let from = "Балаково"
        let departing = ScheduleCatalog.trains(from: from)
        XCTAssertFalse(departing.isEmpty, "Из Балаково должны ходить поезда")

        let template = try XCTUnwrap(
            departing.first { $0.stops.count > 1 && $0.stops.last?.name != from }
        )
        let destination = try XCTUnwrap(template.stops.last?.name)

        let direct = ScheduleCatalog.trains(from: from, to: destination, limit: 30)
        XCTAssertFalse(
            direct.isEmpty,
            "Пара \(from) → \(destination) должна находиться"
        )
        XCTAssertTrue(
            direct.contains { $0.trainNumber == template.trainNumber },
            "Поезд \(template.trainNumber) обслуживает эту пару"
        )
    }

    // MARK: Станция по первым буквам

    func testStationSuggestFindsBalakovo() {
        let names = StationCatalog.suggest("Бала", limit: 8).map(\.name)
        XCTAssertTrue(names.contains("Балаково"), "\(names)")
    }
}
