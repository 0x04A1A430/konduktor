import XCTest
@testable import Core

final class CatalogTests: XCTestCase {

    private var moscow: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Moscow")!
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }

    // MARK: Station catalog

    func testSuggestFindsMoscowStationCaseInsensitively() {
        let lower = StationCatalog.suggest("мос").map(\.name)
        XCTAssertTrue(lower.contains("Москва-Павелецкая"))

        let upper = StationCatalog.suggest("МОС").map(\.name)
        XCTAssertTrue(upper.contains("Москва-Павелецкая"))
    }

    func testSuggestFindsRyazanByPrefix() {
        let names = StationCatalog.suggest("ряз").map(\.name)
        XCTAssertTrue(names.contains("Рязань-1"))
        XCTAssertEqual(names.first, "Рязань-1")
    }

    func testSuggestRespectsLimitAndAlphabeticalDefault() {
        let empty = StationCatalog.suggest("", limit: 3)
        XCTAssertEqual(empty.count, 3)
        XCTAssertEqual(empty.map(\.name), StationCatalog.all.prefix(3).map(\.name))

        XCTAssertEqual(StationCatalog.suggest("м", limit: 2).count, 2)
        XCTAssertTrue(StationCatalog.suggest("м", limit: 0).isEmpty)
    }

    func testExactLookupIsCaseInsensitive() {
        let entry = StationCatalog.exact("Саратов-1")
        XCTAssertEqual(entry?.name, "Саратов-1")
        XCTAssertEqual(entry?.timeZoneID, "Europe/Saratov")
        XCTAssertEqual(StationCatalog.exact("САРАТОВ-1"), entry)
        XCTAssertNil(StationCatalog.exact("Нет-такого-города"))
    }

    func testCatalogIsLargeEnough() {
        XCTAssertGreaterThanOrEqual(StationCatalog.all.count, 250)
        XCTAssertEqual(ScheduleCatalog.all.count, 8)
    }

    // MARK: Schedule catalog

    func testSuggestTrainsByNumber() {
        let trains = ScheduleCatalog.suggestTrains("016")
        XCTAssertEqual(trains.first?.trainNumber, "016А")
    }

    func testMatchFindsTemplateByRoute() {
        let template = ScheduleCatalog.match(
            trainNumber: "016А",
            from: "Москва-Павелецкая",
            to: "Саратов-1"
        )
        XCTAssertEqual(template?.trainNumber, "016А")
        XCTAssertEqual(template?.stops.count, 9)

        // Latin "A" and a shortened station query must resolve too.
        XCTAssertEqual(ScheduleCatalog.template(for: "016A")?.trainNumber, "016А")
    }

    func testMakeTripReproducesDemoTimeline() throws {
        let departure = try XCTUnwrap(
            moscow.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 11, minute: 40))
        )
        let template = try XCTUnwrap(ScheduleCatalog.template(for: "016А"))
        let trip = TripBuilder.makeTrip(template: template, departure: departure)

        XCTAssertEqual(trip.stations.count, 9)
        guard trip.stations.count == 9 else { return }

        let firstDeparture = try XCTUnwrap(trip.stations[0].departure)
        XCTAssertEqual(firstDeparture, departure)
        XCTAssertNil(trip.stations[0].arrival)

        let first = moscow.dateComponents([.hour, .minute], from: firstDeparture)
        XCTAssertEqual(first.hour, 11)
        XCTAssertEqual(first.minute, 40)

        let rtishchevo = try XCTUnwrap(trip.stations[4].arrival)
        let rtishchevoTime = moscow.dateComponents([.hour, .minute], from: rtishchevo)
        XCTAssertEqual(rtishchevoTime.hour, 21)
        XCTAssertEqual(rtishchevoTime.minute, 19)

        let lastArrival = try XCTUnwrap(trip.stations[8].arrival)
        let lastTime = moscow.dateComponents([.hour, .minute], from: lastArrival)
        XCTAssertEqual(lastTime.hour, 3)
        XCTAssertEqual(lastTime.minute, 12)
        XCTAssertNil(trip.stations[8].departure)

        let dayGap = moscow.dateComponents(
            [.day],
            from: moscow.startOfDay(for: departure),
            to: moscow.startOfDay(for: lastArrival)
        ).day
        XCTAssertEqual(dayGap, 1)

        XCTAssertTrue(trip.stations[7].isTechnical)
        XCTAssertEqual(trip.stations[2].platform, .left)
        XCTAssertEqual(trip.stations[4].platform, .right)
        XCTAssertEqual(trip.stations[8].timeZoneID, "Europe/Saratov")
    }

    func testManualTripIsTwoStationsFourHoursApart() throws {
        let departure = try XCTUnwrap(
            moscow.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 11, minute: 40))
        )
        let fromZone = try XCTUnwrap(TimeZone(identifier: "Europe/Moscow"))
        let toZone = try XCTUnwrap(TimeZone(identifier: "Europe/Saratov"))

        let trip = TripBuilder.manualTrip(
            trainNumber: "016А",
            departure: departure,
            from: "Москва-Павелецкая",
            to: "Саратов-1",
            fromZone: fromZone,
            toZone: toZone
        )

        XCTAssertEqual(trip.stations.count, 2)
        XCTAssertTrue(trip.stations[0].timeZoneID == "Europe/Moscow")
        XCTAssertTrue(trip.stations[1].timeZoneID == "Europe/Saratov")

        let dep = try XCTUnwrap(trip.stations[0].departure)
        let arr = try XCTUnwrap(trip.stations[1].arrival)
        XCTAssertEqual(arr.timeIntervalSince(dep), 4 * 60 * 60, accuracy: 0.5)
        XCTAssertNil(trip.stations[0].arrival)
        XCTAssertNil(trip.stations[1].departure)
    }
}
