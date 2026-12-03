import XCTest
@testable import Core
import Foundation

/// Stops must display their arrival in the station's own zone while the
/// absolute dates keep the template's minute offsets from the first departure.
///
/// Data is the real tutu.ru set: 047Й runs Москва-Павелецкая → Балаково in the
/// template zone Europe/Moscow but calls at Саратов-1, which lives in
/// Europe/Saratov.
final class TripBuilderZoneTests: XCTestCase {

    private var moscow: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Moscow")!
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }

    private func day(_ year: Int = 2026, _ month: Int = 12, _ day: Int = 3) throws -> Date {
        try XCTUnwrap(
            moscow.date(from: DateComponents(year: year, month: month, day: day, hour: 0, minute: 0))
        )
    }

    /// 047Й carries one template zone (Europe/Moscow) but calls at Саратов-1
    /// (Europe/Saratov), so the built trip must not inherit the template zone.
    func testSaratovStopUsesStationZone() throws {
        let template = try XCTUnwrap(ScheduleCatalog.template(for: "047Й"))
        let trip = TripBuilder.makeTrip(template: template, departureDay: try day())

        let index = try XCTUnwrap(template.stops.firstIndex { $0.name == "Саратов-1" })
        let saratov = try XCTUnwrap(trip.stations[index])
        XCTAssertEqual(saratov.name, "Саратов-1")
        XCTAssertEqual(saratov.timeZoneID, "Europe/Saratov")

        // The template itself stays template-level: schema unchanged.
        XCTAssertEqual(template.stops[index].timeZoneID, "Europe/Moscow")

        // Moscow stops keep their own zone.
        let moscowStop = try XCTUnwrap(trip.stations.first)
        XCTAssertEqual(moscowStop.timeZoneID, "Europe/Moscow")
        XCTAssertEqual(trip.stations.last?.timeZoneID, "Europe/Saratov")
    }

    /// Zone correction must not shift any absolute date: every arrival is
    /// still first departure + template offset in minutes.
    func testArrivalOffsetsStayTemplateOffsets() throws {
        let template = try XCTUnwrap(ScheduleCatalog.template(for: "047Й"))
        let trip = TripBuilder.makeTrip(template: template, departureDay: try day())

        let firstDeparture = try XCTUnwrap(trip.stations.first?.departure)
        let index = try XCTUnwrap(template.stops.firstIndex { $0.name == "Саратов-1" })
        let saratov = try XCTUnwrap(trip.stations[index])
        let offset = try XCTUnwrap(template.stops[index].arrivalOffset)
        let arrival = try XCTUnwrap(saratov.arrival)

        XCTAssertEqual(
            arrival.timeIntervalSince(firstDeparture),
            Double(offset) * 60,
            accuracy: 0.5
        )

        // Wall clock in the station's own zone: the template leaves Москва at
        // 14:05 Moscow time (15:05 Saratov) and the stop is 928 minutes later,
        // 06:33 next day in Saratov (05:33 if the template zone leaked through).
        var saratovCalendar = Calendar(identifier: .gregorian)
        saratovCalendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Saratov"))
        let clock = saratovCalendar.dateComponents([.hour, .minute], from: arrival)
        XCTAssertEqual(clock.hour, 6)
        XCTAssertEqual(clock.minute, 33)
    }

    /// A route whose every stop resolves to the template's own zone needs no
    /// correction, so all stops keep it.
    func testSingleZoneRouteKeepsItsZone() throws {
        let template = try XCTUnwrap(
            ScheduleCatalog.all.first { template in
                let zones = Set(template.stops.compactMap {
                    ScheduleCatalog.timeZoneID(forStop: $0.name)
                })
                return zones.count == 1 && zones.contains(template.stops[0].timeZoneID)
                    && template.stops.count > 1
            }
        )

        let trip = TripBuilder.makeTrip(template: template, departureDay: try day())
        XCTAssertEqual(trip.stations.count, template.stops.count)
        let expected = try XCTUnwrap(trip.stations.first?.timeZoneID)
        for station in trip.stations {
            XCTAssertEqual(station.timeZoneID, expected, station.name)
        }
    }
}
