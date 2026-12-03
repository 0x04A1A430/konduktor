import XCTest
@testable import Core
import Foundation

/// Stops must display their arrival in the station's own zone while the
/// absolute dates keep the template's minute offsets from the first departure.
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

    /// Саратов-1 sits in Europe/Saratov (UTC+4) while the template `z` is
    /// Europe/Moscow, so the built trip must not inherit the template zone.
    func testSaratovStopUsesStationZone() throws {
        let template = try XCTUnwrap(ScheduleCatalog.template(for: "016А"))
        let trip = TripBuilder.makeTrip(template: template, departureDay: try day())

        let saratov = try XCTUnwrap(trip.stations.last)
        XCTAssertEqual(saratov.name, "Саратов-1")
        XCTAssertEqual(saratov.timeZoneID, "Europe/Saratov")

        // The template itself stays template-level: schema unchanged.
        XCTAssertEqual(template.stops.last?.timeZoneID, "Europe/Moscow")

        // Moscow stops keep their own zone, hour=60min apart from Saratov's 4.
        let moscowStop = try XCTUnwrap(trip.stations.first)
        XCTAssertEqual(moscowStop.timeZoneID, "Europe/Moscow")
    }

    /// Zone correction must not shift any absolute date: every arrival is
    /// still first departure + template offset in minutes.
    func testArrivalOffsetsStayTemplateOffsets() throws {
        let template = try XCTUnwrap(ScheduleCatalog.template(for: "016А"))
        let trip = TripBuilder.makeTrip(template: template, departureDay: try day())

        let firstDeparture = try XCTUnwrap(trip.stations.first?.departure)
        let saratov = try XCTUnwrap(trip.stations.last)
        let offset = try XCTUnwrap(template.stops.last?.arrivalOffset)
        let arrival = try XCTUnwrap(saratov.arrival)

        XCTAssertEqual(
            arrival.timeIntervalSince(firstDeparture),
            Double(offset) * 60,
            accuracy: 0.5
        )

        // Wall clock in the station's own zone: 11:40 Moscow + 1512 min is
        // 13:52 next day in Saratov (12:52 if the template zone leaked through).
        var saratovCalendar = Calendar(identifier: .gregorian)
        saratovCalendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Saratov"))
        let clock = saratovCalendar.dateComponents([.hour, .minute], from: arrival)
        XCTAssertEqual(clock.hour, 13)
        XCTAssertEqual(clock.minute, 52)
    }

    /// A route that never leaves the Moscow zone keeps Europe/Moscow on every
    /// stop and needs no correction.
    func testMoscowOnlyRouteKeepsMoscowZone() throws {
        let template = try XCTUnwrap(ScheduleCatalog.template(for: "001Ж"))
        XCTAssertTrue(template.stops.allSatisfy { $0.timeZoneID == "Europe/Moscow" })

        let trip = TripBuilder.makeTrip(template: template, departureDay: try day())
        XCTAssertEqual(trip.stations.count, template.stops.count)
        for station in trip.stations {
            XCTAssertEqual(station.timeZoneID, "Europe/Moscow", station.name)
        }
    }
}
