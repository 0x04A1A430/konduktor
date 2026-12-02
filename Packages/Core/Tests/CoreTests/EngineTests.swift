import XCTest
@testable import Core

final class EngineTests: XCTestCase {

    // MARK: - Phase & countdown

    func testBeforeDeparture() {
        let runtime = TripEngine.evaluate(trip: Fx.baseTrip, now: Fx.d(Fx.t0 - 600), delay: nil)

        XCTAssertEqual(runtime.phase, .beforeDeparture)
        XCTAssertEqual(runtime.countdown ?? -1, 600, accuracy: 0.5)
        XCTAssertEqual(runtime.progress, 0, accuracy: 1e-9)
        XCTAssertEqual(runtime.nextEvent?.kind, .departure)
        XCTAssertEqual(runtime.nextEvent?.stationIndex, 0)
    }

    func testMidTransitCountdown() {
        let runtime = TripEngine.evaluate(trip: Fx.baseTrip, now: Fx.d(Fx.t0 + 1800), delay: nil)

        XCTAssertEqual(runtime.phase, .inTransit(from: 0))
        XCTAssertEqual(runtime.nextEvent?.kind, .arrival)
        XCTAssertEqual(runtime.nextEvent?.stationIndex, 1)
        XCTAssertEqual(runtime.nextEvent?.date, Fx.d(Fx.t0 + 3600))
        XCTAssertEqual(runtime.countdown ?? -1, 1800, accuracy: 0.5)
        XCTAssertGreaterThan(runtime.progress, 0)
        XCTAssertLessThan(runtime.progress, 1)
    }

    func testDwellPhaseNextEventIsDeparture() {
        // 2 минуты стоянки в Рязани-1.
        let runtime = TripEngine.evaluate(trip: Fx.baseTrip, now: Fx.d(Fx.t0 + 3600 + 120), delay: nil)

        XCTAssertEqual(runtime.phase, .dwelling(at: 1))
        XCTAssertEqual(runtime.nextEvent?.kind, .departure)
        XCTAssertEqual(runtime.nextEvent?.stationIndex, 1)
        XCTAssertEqual(runtime.nextEvent?.date, Fx.d(Fx.t0 + 3900))
        XCTAssertEqual(runtime.countdown ?? -1, 180, accuracy: 0.5)
    }

    func testCountdownSkipsTechnicalStation() {
        let trip = Trip(
            trainNumber: "016А",
            startDate: Fx.d(Fx.t0),
            stations: [
                Fx.station("Москва-Павелецкая", zone: "Europe/Moscow", departure: Fx.t0),
                Fx.station("Татищево", zone: "Europe/Moscow",
                           arrival: Fx.t0 + 3600, departure: Fx.t0 + 3780, technical: true),
                Fx.station("Саратов-1", zone: "Europe/Saratov", arrival: Fx.t0 + 7200),
            ]
        )

        let runtime = TripEngine.evaluate(trip: trip, now: Fx.d(Fx.t0 + 1800), delay: nil)

        XCTAssertEqual(runtime.nextEvent?.stationIndex, 2)
        XCTAssertEqual(runtime.nextEvent?.kind, .arrival)
        XCTAssertEqual(runtime.nextEvent?.date, Fx.d(Fx.t0 + 7200))
        XCTAssertEqual(runtime.countdown ?? -1, 5400, accuracy: 0.5)
    }

    // MARK: - Delay

    func testDelayShiftsOnlyEventsAfterRecordedAt() {
        // Отметка о +12 мин: после отправления из Рязани-1.
        let delay = Delay(minutes: 12, recordedAt: Fx.d(Fx.t0 + 3901))
        let shifted = TripEngine.shiftedEvents(trip: Fx.baseTrip, delay: delay)

        XCTAssertEqual(shifted.count, 3)
        XCTAssertEqual(shifted[0].index, 0)
        XCTAssertEqual(shifted[0].departure, Fx.d(Fx.t0))
        XCTAssertEqual(shifted[1].index, 1)
        XCTAssertEqual(shifted[1].arrival, Fx.d(Fx.t0 + 3600))
        XCTAssertEqual(shifted[1].departure, Fx.d(Fx.t0 + 3900))
        XCTAssertEqual(shifted[2].index, 2)
        XCTAssertEqual(shifted[2].arrival, Fx.d(Fx.t0 + 9000 + 720))

        let runtime = TripEngine.evaluate(trip: Fx.baseTrip, now: Fx.d(Fx.t0 + 4000), delay: delay)
        XCTAssertEqual(runtime.nextEvent?.stationIndex, 2)
        XCTAssertEqual(runtime.countdown ?? -1, 5720, accuracy: 0.5)
    }

    func testNegativeDelayShiftsEventsEarlier() {
        // Поезд идёт с опережением на 5 минут: сдвигается всё.
        let delay = Delay(minutes: -5, recordedAt: Fx.d(Fx.t0 - 7200))
        let shifted = TripEngine.shiftedEvents(trip: Fx.baseTrip, delay: delay)

        XCTAssertEqual(shifted[0].departure, Fx.d(Fx.t0 - 300))
        XCTAssertEqual(shifted[1].arrival, Fx.d(Fx.t0 + 3600 - 300))
        XCTAssertEqual(shifted[1].departure, Fx.d(Fx.t0 + 3900 - 300))
        XCTAssertEqual(shifted[2].arrival, Fx.d(Fx.t0 + 9000 - 300))

        let runtime = TripEngine.evaluate(trip: Fx.baseTrip, now: Fx.d(Fx.t0 - 600), delay: delay)
        XCTAssertEqual(runtime.countdown ?? -1, 300, accuracy: 0.5)
    }

    func testMonotonicOrderPreservedWhenDelayInvertsOrder() throws {
        // −90 мин применяется только к последнему событию и уводит его
        // раньше отправления из Рязани-1: порядок обязан сохраниться.
        let delay = Delay(minutes: -90, recordedAt: Fx.d(Fx.t0 + 3901))
        let shifted = TripEngine.shiftedEvents(trip: Fx.baseTrip, delay: delay)

        let ryazanDeparture = try XCTUnwrap(shifted[1].departure)
        let saratovArrival = try XCTUnwrap(shifted[2].arrival)

        XCTAssertGreaterThanOrEqual(saratovArrival, ryazanDeparture)

        for event in shifted {
            if let arrival = event.arrival, let departure = event.departure {
                XCTAssertLessThanOrEqual(arrival, departure)
            }
        }
    }

    // MARK: - Time zones & midnight

    func testMidnightCrossing() {
        let departure: TimeInterval = 1_796_331_000 // 2026-12-03 23:50 MSK
        let arrival: TimeInterval = 1_796_332_800   // 2026-12-04 00:20 MSK

        let trip = Trip(
            trainNumber: "1234",
            startDate: Fx.d(departure),
            stations: [
                Fx.station("Москва-Павелецкая", zone: "Europe/Moscow", departure: departure),
                Fx.station("Тула-1", zone: "Europe/Moscow", arrival: arrival),
            ]
        )

        let runtime = TripEngine.evaluate(trip: trip, now: Fx.d(departure + 1500), delay: nil)

        XCTAssertEqual(runtime.phase, .inTransit(from: 0))
        XCTAssertEqual(runtime.nextEvent?.date, Fx.d(arrival))
        XCTAssertEqual(runtime.countdown ?? -1, 300, accuracy: 0.5)
    }

    func testStationsInDifferentTimeZonesKeepAbsoluteOrder() throws {
        let moscow = "Europe/Moscow"
        let yekaterinburg = "Asia/Yekaterinburg"

        let departure: TimeInterval = 1_796_288_400 // 2026-12-03 12:00 MSK == 09:00Z
        let arrival: TimeInterval = 1_796_290_200   // 2026-12-03 14:30 YEKT == 09:30Z

        let trip = Trip(
            trainNumber: "0002",
            startDate: Fx.d(departure),
            stations: [
                Fx.station("Москва-Павелецкая", zone: moscow, departure: departure),
                Fx.station("Екатеринбург-Пасс.", zone: yekaterinburg, arrival: arrival),
            ]
        )

        // Зоны действительно разные: +3 и +5.
        XCTAssertEqual(trip.stations[0].timeZone.secondsFromGMT(for: Fx.d(departure)), 10_800)
        XCTAssertEqual(trip.stations[1].timeZone.secondsFromGMT(for: Fx.d(arrival)), 18_000)

        // Абсолютный порядок: прибытие позже отправления всего на 30 минут.
        let shifted = TripEngine.shiftedEvents(trip: trip, delay: nil)
        XCTAssertGreaterThan(try XCTUnwrap(shifted[1].arrival), try XCTUnwrap(shifted[0].departure))

        let runtime = TripEngine.evaluate(trip: trip, now: Fx.d(departure + 600), delay: nil)
        XCTAssertEqual(runtime.phase, .inTransit(from: 0))
        XCTAssertEqual(runtime.nextEvent?.stationIndex, 1)
        XCTAssertEqual(runtime.countdown ?? -1, 1200, accuracy: 0.5)
    }

    // MARK: - Edge cases

    func testZeroDwellDoesNotCreateDwellingPhase() {
        let trip = Trip(
            trainNumber: "016А",
            startDate: Fx.d(Fx.t0),
            stations: [
                Fx.station("Москва-Павелецкая", zone: "Europe/Moscow", departure: Fx.t0),
                Fx.station("Рязань-1", zone: "Europe/Moscow",
                           arrival: Fx.t0 + 1800, departure: Fx.t0 + 1800),
                Fx.station("Саратов-1", zone: "Europe/Saratov", arrival: Fx.t0 + 5400),
            ]
        )

        let runtime = TripEngine.evaluate(trip: trip, now: Fx.d(Fx.t0 + 1800), delay: nil)

        XCTAssertNotEqual(runtime.phase, .dwelling(at: 1))
        XCTAssertEqual(runtime.phase, .inTransit(from: 1))
        XCTAssertEqual(runtime.nextEvent?.stationIndex, 2)
    }

    func testFirstStationHasNoArrivalAndLastHasNoDeparture() {
        let runtime = TripEngine.evaluate(trip: Fx.baseTrip, now: Fx.d(Fx.t0 - 600), delay: nil)

        XCTAssertEqual(runtime.stations.count, 3)
        XCTAssertNil(runtime.stations.first?.station.arrival)
        XCTAssertNil(runtime.stations.first?.arrival)
        XCTAssertNil(runtime.stations.last?.station.departure)
        XCTAssertNil(runtime.stations.last?.departure)
    }

    func testFinishedTripHasNoNextEvent() {
        let runtime = TripEngine.evaluate(trip: Fx.baseTrip, now: Fx.d(Fx.t0 + 9000 + 60), delay: nil)

        XCTAssertEqual(runtime.phase, .finished)
        XCTAssertNil(runtime.nextEvent)
        XCTAssertNil(runtime.countdown)
        XCTAssertEqual(runtime.progress, 1, accuracy: 1e-9)
    }

    func testProgressClampedForDegenerateInterval() {
        // Единственная станция: firstDeparture == lastArrival → нулевой интервал.
        let trip = Trip(
            trainNumber: "0001",
            startDate: Fx.d(Fx.t0),
            stations: [
                Fx.station("Точка", zone: "Europe/Moscow", arrival: Fx.t0, departure: Fx.t0),
            ]
        )

        let after = TripEngine.evaluate(trip: trip, now: Fx.d(Fx.t0 + 100), delay: nil)
        XCTAssertTrue(after.progress.isFinite)
        XCTAssertEqual(after.progress, 1, accuracy: 1e-9)
        XCTAssertEqual(after.phase, .finished)

        let before = TripEngine.evaluate(trip: trip, now: Fx.d(Fx.t0 - 100), delay: nil)
        XCTAssertTrue(before.progress.isFinite)
        XCTAssertEqual(before.progress, 0, accuracy: 1e-9)
        XCTAssertTrue((0.0...1.0).contains(before.progress))
    }

    func testEventExactlyAtNowCountsAsPassed() {
        // Отправление ровно в now уже позади.
        let atDeparture = TripEngine.evaluate(trip: Fx.baseTrip, now: Fx.d(Fx.t0), delay: nil)
        XCTAssertEqual(atDeparture.phase, .inTransit(from: 0))
        XCTAssertEqual(atDeparture.nextEvent?.kind, .arrival)
        XCTAssertEqual(atDeparture.nextEvent?.stationIndex, 1)
        XCTAssertEqual(atDeparture.countdown ?? -1, 3600, accuracy: 0.5)

        // Прибытие ровно в now: поезд стоит на станции.
        let atArrival = TripEngine.evaluate(trip: Fx.baseTrip, now: Fx.d(Fx.t0 + 3600), delay: nil)
        XCTAssertEqual(atArrival.phase, .dwelling(at: 1))
        XCTAssertEqual(atArrival.nextEvent?.kind, .departure)
        XCTAssertEqual(atArrival.nextEvent?.stationIndex, 1)
        XCTAssertEqual(atArrival.countdown ?? -1, 300, accuracy: 0.5)
    }
}
