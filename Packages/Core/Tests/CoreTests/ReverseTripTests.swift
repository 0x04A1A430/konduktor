import XCTest
@testable import Core

final class ReverseTripTests: XCTestCase {

    // MARK: - Fixtures

    /// dep t0 · arr t0+1h / dep t0+1h05 (5 min dwell) · arr t0+2h30
    private var threeStops: Trip {
        Trip(
            trainNumber: "016А",
            startDate: Fx.d(Fx.t0),
            stations: [
                Station(
                    name: "Москва-Павелецкая",
                    timeZoneID: "Europe/Moscow",
                    departure: Fx.d(Fx.t0),
                    platform: .left,
                    note: "отправление",
                    isTechnical: false
                ),
                Station(
                    name: "Рязань-1",
                    timeZoneID: "Europe/Moscow",
                    arrival: Fx.d(Fx.t0 + 3600),
                    departure: Fx.d(Fx.t0 + 3900),
                    platform: .right,
                    note: "стоянка",
                    isTechnical: true
                ),
                Station(
                    name: "Саратов-1",
                    timeZoneID: "Europe/Saratov",
                    arrival: Fx.d(Fx.t0 + 9000),
                    platform: .left
                ),
            ]
        )
    }

    // MARK: - Reversal

    func testReversalWithDwellSwapsOrderAndTimes() {
        let trip = threeStops
        let reversed = TripReversal.reversed(trip)

        XCTAssertNotEqual(reversed.id, trip.id)
        XCTAssertEqual(reversed.trainNumber, "016А")
        XCTAssertEqual(
            reversed.stations.map(\.name),
            ["Саратов-1", "Рязань-1", "Москва-Павелецкая"]
        )

        // New first departure = old last arrival + default 30 min.
        let newStart = Fx.t0 + 9000 + 1800
        XCTAssertNil(reversed.stations[0].arrival)
        XCTAssertEqual(reversed.stations[0].departure, Fx.d(newStart))
        XCTAssertEqual(reversed.startDate, reversed.stations[0].departure)

        // Dwell of the middle stop is preserved, arrival before departure.
        let middle = reversed.stations[1]
        XCTAssertEqual(middle.dwellMinutes, 5)
        XCTAssertEqual(middle.arrival, Fx.d(newStart + 5100))
        XCTAssertEqual(middle.departure, Fx.d(newStart + 5400))

        // Last station arrives only, same total run time as before.
        XCTAssertNil(reversed.stations[2].departure)
        XCTAssertEqual(reversed.stations[2].arrival, Fx.d(newStart + 9000))

        // Platform sides, notes, technical flags and zones are kept.
        XCTAssertEqual(reversed.stations[0].platform, .left)
        XCTAssertEqual(reversed.stations[0].timeZoneID, "Europe/Saratov")
        XCTAssertEqual(reversed.stations[1].platform, .right)
        XCTAssertEqual(reversed.stations[1].note, "стоянка")
        XCTAssertTrue(reversed.stations[1].isTechnical)
        XCTAssertEqual(reversed.stations[2].note, "отправление")
    }

    func testMidnightCrossingKeepsAbsoluteTimes() {
        // 2026-12-03 23:40Z dep · 2026-12-04 00:20Z arr — crosses midnight.
        let departure = Fx.d(1_796_341_200)
        let arrival = departure.addingTimeInterval(40 * 60)
        let trip = Trip(
            trainNumber: "102",
            startDate: departure,
            stations: [
                Station(name: "А", timeZoneID: "Europe/Moscow", departure: departure),
                Station(name: "Б", timeZoneID: "Europe/Moscow", arrival: arrival),
            ]
        )

        let reversed = TripReversal.reversed(trip) // default 30 min turnaround
        let expectedStart = arrival.addingTimeInterval(1800)
        XCTAssertEqual(reversed.stations[0].departure, expectedStart)
        XCTAssertEqual(reversed.startDate, expectedStart)
        XCTAssertEqual(
            reversed.stations[1].arrival,
            expectedStart.addingTimeInterval(40 * 60)
        )
        // The return run starts on the 4th, the original started on the 3rd.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        XCTAssertEqual(calendar.component(.day, from: reversed.startDate), 4)
        XCTAssertEqual(calendar.component(.day, from: trip.startDate), 3)
    }

    func testZeroDwellStaysZero() {
        let trip = Trip(
            trainNumber: "047Ж",
            startDate: Fx.d(Fx.t0),
            stations: [
                Station(name: "А", timeZoneID: "Europe/Moscow", departure: Fx.d(Fx.t0)),
                Station(
                    name: "Б",
                    timeZoneID: "Europe/Moscow",
                    arrival: Fx.d(Fx.t0 + 600),
                    departure: Fx.d(Fx.t0 + 600)
                ),
                Station(name: "В", timeZoneID: "Europe/Moscow", arrival: Fx.d(Fx.t0 + 1200)),
            ]
        )

        let reversed = TripReversal.reversed(trip)
        XCTAssertEqual(reversed.stations[1].arrival, reversed.stations[1].departure)
        XCTAssertEqual(reversed.stations[1].dwellMinutes, 0)
        XCTAssertEqual(reversed.stations[0].departure, Fx.d(Fx.t0 + 1200 + 1800))
        XCTAssertEqual(reversed.stations[2].arrival, Fx.d(Fx.t0 + 1200 + 1800 + 1200))
    }

    func testSingleStationKeepsDepartureOnly() {
        let trip = Trip(
            trainNumber: "016А",
            startDate: Fx.d(Fx.t0),
            stations: [
                Station(name: "Саратов-1", timeZoneID: "Europe/Saratov", departure: Fx.d(Fx.t0)),
            ]
        )

        let reversed = TripReversal.reversed(trip)
        XCTAssertEqual(reversed.stations.count, 1)
        XCTAssertEqual(reversed.stations[0].name, "Саратов-1")
        XCTAssertNil(reversed.stations[0].arrival)
        XCTAssertEqual(reversed.stations[0].departure, Fx.d(Fx.t0 + 1800))
        XCTAssertEqual(reversed.startDate, Fx.d(Fx.t0 + 1800))

        let immediate = TripReversal.reversed(trip, turnaround: 0)
        XCTAssertEqual(immediate.stations[0].departure, Fx.d(Fx.t0))
    }

    func testDefaultTurnaroundIsThirtyMinutes() {
        let trip = threeStops
        let explicit = TripReversal.reversed(trip, turnaround: 30 * 60)
        let implicit = TripReversal.reversed(trip)
        XCTAssertEqual(explicit.stations.map(\.arrival), implicit.stations.map(\.arrival))
        XCTAssertEqual(explicit.stations.map(\.departure), implicit.stations.map(\.departure))
        XCTAssertEqual(explicit.startDate, implicit.startDate)
    }

    func testEmptyTripReversesToEmptyTrip() {
        let trip = Trip(trainNumber: "016А", startDate: Fx.d(Fx.t0), stations: [])
        let reversed = TripReversal.reversed(trip)
        XCTAssertTrue(reversed.stations.isEmpty)
        XCTAssertEqual(reversed.trainNumber, "016А")
    }

    // MARK: - isFinished

    func testIsFinishedRelativeToLastEvent() {
        let trip = threeStops
        let lastEvent = Fx.d(Fx.t0 + 9000)

        XCTAssertFalse(TripReversal.isFinished(trip, now: lastEvent.addingTimeInterval(-1), delay: nil))
        XCTAssertTrue(TripReversal.isFinished(trip, now: lastEvent, delay: nil))
        XCTAssertTrue(TripReversal.isFinished(trip, now: lastEvent.addingTimeInterval(60), delay: nil))
        XCTAssertFalse(TripReversal.isFinished(trip, now: Fx.d(Fx.t0), delay: nil))
    }

    func testIsFinishedAppliesDelay() {
        let trip = threeStops
        let delay = Delay(minutes: 60, recordedAt: Fx.d(Fx.t0))
        let lastEvent = Fx.d(Fx.t0 + 9000)

        XCTAssertFalse(TripReversal.isFinished(trip, now: lastEvent.addingTimeInterval(600), delay: delay))
        XCTAssertTrue(TripReversal.isFinished(trip, now: lastEvent.addingTimeInterval(3600), delay: delay))
    }

    func testEmptyTripIsNeverFinished() {
        let trip = Trip(trainNumber: "016А", startDate: Fx.d(Fx.t0), stations: [])
        XCTAssertFalse(TripReversal.isFinished(trip, now: Fx.d(Fx.t0 + 999_999), delay: nil))
    }
}
