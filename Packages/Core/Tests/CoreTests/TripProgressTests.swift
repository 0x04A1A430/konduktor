import XCTest
@testable import Core

final class TripProgressTests: XCTestCase {

    private func trip(departure: Date, arrival: Date, nextArrival: Date) -> Trip {
        let a = Station(name: "A", timeZoneID: "Europe/Moscow",
                        arrival: nil, departure: departure)
        let b = Station(name: "B", timeZoneID: "Europe/Moscow",
                        arrival: arrival, departure: arrival)
        let c = Station(name: "C", timeZoneID: "Europe/Moscow",
                        arrival: nextArrival, departure: nil)
        return Trip(trainNumber: "047Ж", startDate: departure, stations: [a, b, c])
    }

    func testInTransitHalf() {
        let t0 = Date(timeIntervalSince1970: 0)
        let journey = trip(departure: t0,
                           arrival: t0.addingTimeInterval(3600),
                           nextArrival: t0.addingTimeInterval(7200))
        let runtime = TripEngine.evaluate(trip: journey,
                                          now: t0.addingTimeInterval(1800),
                                          delay: nil)
        XCTAssertEqual(TripProgress.barValue(runtime), 0.5, accuracy: 0.02)
    }

    func testFinishedIsFull() {
        let t0 = Date(timeIntervalSince1970: 0)
        let journey = trip(departure: t0,
                           arrival: t0.addingTimeInterval(3600),
                           nextArrival: t0.addingTimeInterval(7200))
        let runtime = TripEngine.evaluate(trip: journey,
                                          now: t0.addingTimeInterval(9000),
                                          delay: nil)
        XCTAssertEqual(TripProgress.barValue(runtime), 1, accuracy: 0.001)
    }
}
