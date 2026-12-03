import XCTest
@testable import Core
import Foundation

/// Рейс по сегменту шаблона: поезд не обязан начинаться на выбранной станции —
/// достаточно, чтобы он останавливался и там, и там, в нужном порядке.
///
/// Данные — реальный набор tutu.ru: 047Ж идёт Балаково → Москва-Павелецкая и
/// проходит Саратов-1 (индекс 4) и Ртищево-1 (индекс 7).
final class SegmentTripTests: XCTestCase {

    private var saratov: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Saratov")!
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }

    private func day(_ year: Int = 2026, _ month: Int = 12, _ day: Int = 5) throws -> Date {
        try XCTUnwrap(
            saratov.date(from: DateComponents(year: year, month: month, day: day, hour: 0, minute: 0))
        )
    }

    // MARK: Сегмент внутри маршрута

    func testBalakovoMoscowTrainServesSaratovToRtishchevo() throws {
        let from = "Саратов-1"
        let to = "Ртищево-1"

        let trains = ScheduleCatalog.trains(from: from, to: to, limit: 30)
        XCTAssertTrue(
            trains.contains { $0.trainNumber == "047Ж" },
            "047Ж проходит Саратов-1 → Ртищево-1: \(trains.map(\.trainNumber))"
        )

        let template = try XCTUnwrap(ScheduleCatalog.template(for: "047Ж"))
        let trip = try XCTUnwrap(
            TripBuilder.makeTrip(template: template, from: from, to: to, departureDay: try day())
        )

        XCTAssertEqual(trip.trainNumber, "047Ж")
        XCTAssertEqual(trip.stations.first?.name, from)
        XCTAssertEqual(trip.stations.last?.name, to)

        // Первая станция — только отправление, последняя — только прибытие.
        XCTAssertEqual(trip.stations.first?.arrival, nil)
        XCTAssertEqual(trip.stations.last?.departure, nil)

        // Время отправления то же, что в полном шаблоне: срез не сдвигает даты.
        let full = TripBuilder.makeTrip(template: template, departureDay: try day())
        let start = try XCTUnwrap(template.stops.firstIndex { $0.name == from })
        let end = try XCTUnwrap(template.stops.firstIndex { $0.name == to })
        let fullDeparture = try XCTUnwrap(full.stations[start].departure)
        XCTAssertEqual(trip.stations.first?.departure, fullDeparture)
        XCTAssertEqual(trip.startDate, fullDeparture)
        XCTAssertEqual(
            trip.stations.last?.arrival,
            try XCTUnwrap(full.stations[end].arrival)
        )

        // Промежуточные остановки сохранены, вместе с флагами и платформами.
        let expected = Array(template.stops[start...end])
        XCTAssertEqual(trip.stations.map(\.name), expected.map(\.name))
        XCTAssertEqual(trip.stations.map(\.isTechnical), expected.map(\.isTechnical))
        XCTAssertEqual(trip.stations.map(\.platform), expected.map(\.platform))
        XCTAssertEqual(trip.stations.count, end - start + 1)
    }

    // MARK: Обратный порядок

    func testReversedPairReturnsNil() throws {
        let template = try XCTUnwrap(ScheduleCatalog.template(for: "047Ж"))
        XCTAssertNil(
            TripBuilder.makeTrip(
                template: template,
                from: "Ртищево-1",
                to: "Саратов-1",
                departureDay: try day()
            )
        )
    }

    // MARK: Неизвестная станция

    func testUnknownStationReturnsNil() throws {
        let template = try XCTUnwrap(ScheduleCatalog.template(for: "047Ж"))
        XCTAssertNil(
            TripBuilder.makeTrip(
                template: template,
                from: "Нет-такой-станции",
                to: "Ртищево-1",
                departureDay: try day()
            )
        )
        XCTAssertNil(
            TripBuilder.makeTrip(
                template: template,
                from: "Саратов-1",
                to: "Нет-такой-станции",
                departureDay: try day()
            )
        )
        XCTAssertNil(
            TripBuilder.makeTrip(
                template: template,
                from: "Саратов-1",
                to: "Саратов-1",
                departureDay: try day()
            )
        )
    }
}
