import XCTest
import Foundation
@testable import Core

/// Настоящий обратный поезд из каталога: 047Ж → 047Й, а зеркало рейса —
/// только запасной вариант, когда обратного поезда в графике нет.
final class ReverseTripCatalogTests: XCTestCase {

    private var moscow: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Moscow")!
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }

    private var saratov: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Saratov")!
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }

    private func date(_ calendar: Calendar, _ hour: Int, _ minute: Int, day: Int = 2) throws -> Date {
        try XCTUnwrap(
            calendar.date(
                from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute)
            )
        )
    }

    /// Полный рейс 047Ж Балаково → Москва-Павелецкая.
    private func trip047Ж() throws -> Trip {
        let template = try XCTUnwrap(ScheduleCatalog.template(for: "047Ж"))
        return TripBuilder.makeTrip(
            template: template,
            departure: try date(saratov, 14, 16)
        )
    }

    // MARK: - Real reverse train

    func testReverseTemplateOf047ЖIs047Й() throws {
        let trip = try trip047Ж()
        let reverse = try XCTUnwrap(
            ReverseTripResolver.reverseTemplate(of: trip, in: ScheduleCatalog.all)
        )

        XCTAssertEqual(reverse.trainNumber, "047Й")
        // Концы маршрута — ровно наоборот.
        XCTAssertEqual(reverse.stops.first?.name, trip.stations.last?.name)
        XCTAssertEqual(reverse.stops.last?.name, trip.stations.first?.name)
        XCTAssertNotEqual(reverse.trainNumber, trip.trainNumber)
    }

    func testReverseTrip047ЖStartsAs047ЙAfterNow() throws {
        let trip = try trip047Ж()
        // 16:00 МСК 3 декабря: 047Й на сегодня (14:05) уже ушёл.
        let after = try date(moscow, 16, 0, day: 3)

        let reverse = try XCTUnwrap(
            ReverseTripResolver.reverseTrip(
                of: trip,
                after: after,
                templates: ScheduleCatalog.all,
                timeZone: TimeZone(identifier: "Europe/Moscow")!
            )
        )

        XCTAssertEqual(reverse.trainNumber, "047Й")
        XCTAssertEqual(reverse.stations.first?.name, trip.stations.last?.name)
        XCTAssertEqual(reverse.stations.last?.name, trip.stations.first?.name)

        let departure = try XCTUnwrap(reverse.firstDeparture)
        XCTAssertGreaterThan(departure, after)
        // Ближайший день после 16:00 — завтрашние 14:05 по Москве.
        let parts = moscow.dateComponents([.day, .hour, .minute], from: departure)
        XCTAssertEqual(parts.day, 4)
        XCTAssertEqual(parts.hour, 14)
        XCTAssertEqual(parts.minute, 5)
    }

    func testReverseTripDepartsTodayWhenStillAhead() throws {
        let trip = try trip047Ж()
        // 10:00 МСК: сегодняшние 14:05 ещё впереди.
        let after = try date(moscow, 10, 0, day: 3)

        let reverse = try XCTUnwrap(
            ReverseTripResolver.reverseTrip(
                of: trip,
                after: after,
                templates: ScheduleCatalog.all,
                timeZone: TimeZone(identifier: "Europe/Moscow")!
            )
        )
        XCTAssertEqual(reverse.trainNumber, "047Й")

        let departure = try XCTUnwrap(reverse.firstDeparture)
        let parts = moscow.dateComponents([.day, .hour, .minute], from: departure)
        XCTAssertEqual(parts.day, 3)
        XCTAssertEqual(parts.hour, 14)
        XCTAssertEqual(parts.minute, 5)
    }

    func testExactReversedPair047БAnd047Д() throws {
        let template = try XCTUnwrap(ScheduleCatalog.template(for: "047Б"))
        let trip = TripBuilder.makeTrip(
            template: template,
            departure: try date(saratov, 6, 40)
        )

        let reverse = try XCTUnwrap(
            ReverseTripResolver.reverseTemplate(of: trip, in: ScheduleCatalog.all)
        )
        XCTAssertEqual(reverse.trainNumber, "047Д")
        XCTAssertEqual(reverse.stops.count, trip.stations.count)
        XCTAssertEqual(reverse.stops.first?.name, trip.stations.last?.name)
        XCTAssertEqual(reverse.stops.last?.name, trip.stations.first?.name)
    }

    // MARK: - Preference and fallback

    func testSameDigitsWinOverAnyReversedTemplate() throws {
        let trip = try trip047Ж()
        // Ранее отправление, но чужой номер: предпочитается 047Й.
        let early = ScheduleTemplate(
            trainNumber: "999Я",
            routeName: "Тест",
            departureMinutes: 600,
            stops: trip.stations.reversed().map {
                ScheduleStop(
                    name: $0.name,
                    timeZoneID: $0.timeZoneID,
                    arrivalOffset: nil,
                    departureOffset: nil
                )
            }
        )

        let reverse = try XCTUnwrap(
            ReverseTripResolver.reverseTemplate(of: trip, in: [early] + ScheduleCatalog.all)
        )
        XCTAssertEqual(reverse.trainNumber, "047Й")

        let reverseTrip = try XCTUnwrap(
            ReverseTripResolver.reverseTrip(
                of: trip,
                after: try date(moscow, 10, 0, day: 3),
                templates: [early] + ScheduleCatalog.all,
                timeZone: TimeZone(identifier: "Europe/Moscow")!
            )
        )
        XCTAssertEqual(reverseTrip.trainNumber, "047Й")
    }

    func testAnyReversedTemplateIsUsedWhenDigitsDiffer() {
        let trip = Trip(
            trainNumber: "016А",
            startDate: Fx.d(Fx.t0),
            stations: [
                Station(name: "Москва-Павелецкая", timeZoneID: "Europe/Moscow", departure: Fx.d(Fx.t0)),
                Station(
                    name: "Рязань-1",
                    timeZoneID: "Europe/Moscow",
                    arrival: Fx.d(Fx.t0 + 3600)
                ),
            ]
        )
        let template = ScheduleTemplate(
            trainNumber: "900Х",
            routeName: "Рязань-1 — Москва-Павелецкая",
            departureMinutes: 480,
            stops: [
                ScheduleStop(name: "Рязань-1", timeZoneID: "Europe/Moscow", departureOffset: 0),
                ScheduleStop(name: "Москва-Павелецкая", timeZoneID: "Europe/Moscow", arrivalOffset: 240),
            ]
        )

        XCTAssertEqual(
            ReverseTripResolver.reverseTemplate(of: trip, in: [template])?.trainNumber,
            "900Х"
        )
    }

    func testNoReverseTemplateReturnsNil() throws {
        let trip = Trip(
            trainNumber: "016А",
            startDate: Fx.d(Fx.t0),
            stations: [
                Station(name: "Станция-А", timeZoneID: "Europe/Moscow", departure: Fx.d(Fx.t0)),
                Station(name: "Станция-Б", timeZoneID: "Europe/Moscow", arrival: Fx.d(Fx.t0 + 3600)),
            ]
        )

        XCTAssertNil(ReverseTripResolver.reverseTemplate(of: trip, in: ScheduleCatalog.all))
        XCTAssertNil(
            ReverseTripResolver.reverseTrip(
                of: trip,
                after: Fx.d(Fx.t0),
                templates: ScheduleCatalog.all,
                timeZone: TimeZone(identifier: "Europe/Moscow")!
            )
        )
    }

    func testMirroredReversalStillWorksAsFallback() {
        let trip = Fx.baseTrip
        let reversed = TripReversal.reversed(trip)

        // Зеркало: станции наоборот, отправление = последнее событие + 30 мин.
        XCTAssertEqual(
            reversed.stations.map(\.name),
            ["Саратов-1", "Рязань-1", "Москва-Павелецкая"]
        )
        XCTAssertEqual(reversed.firstDeparture, Fx.d(Fx.t0 + 9000 + 1800))
        XCTAssertEqual(reversed.trainNumber, trip.trainNumber)
    }
}
