import XCTest
@testable import Core
import Foundation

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
        XCTAssertGreaterThan(ScheduleCatalog.all.count, 400)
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

    // MARK: Tolerant number lookup

    func testNormalizeTrainNumber() {
        XCTAssertEqual(ScheduleCatalog.normalizeTrainNumber("47"), "047")
        XCTAssertEqual(ScheduleCatalog.normalizeTrainNumber("016"), "016")
        XCTAssertEqual(ScheduleCatalog.normalizeTrainNumber("16а"), "016А")
        XCTAssertEqual(ScheduleCatalog.normalizeTrainNumber("016 а"), "016А")
        XCTAssertEqual(ScheduleCatalog.normalizeTrainNumber("№ 102 "), "102")
        XCTAssertEqual(ScheduleCatalog.normalizeTrainNumber("7"), "007")
        XCTAssertEqual(ScheduleCatalog.normalizeTrainNumber("поезд 47"), "047")
        XCTAssertEqual(ScheduleCatalog.normalizeTrainNumber("   "), "")
    }

    func testTemplateLookupIsTolerant() {
        // Regenerated data may resolve «47» to a letter variant such as 047Ж,
        // so only the numeric part is stable here.
        XCTAssertEqual(
            numericPart(ScheduleCatalog.template(for: "47")?.trainNumber ?? ""),
            "047"
        )
        XCTAssertEqual(ScheduleCatalog.template(for: "016")?.trainNumber, "016А")
        XCTAssertEqual(ScheduleCatalog.template(for: "16а")?.trainNumber, "016А")
        XCTAssertEqual(ScheduleCatalog.template(for: "016A")?.trainNumber, "016А")
        XCTAssertEqual(ScheduleCatalog.template(for: "001")?.trainNumber, "001А")
        XCTAssertEqual(ScheduleCatalog.template(for: "392")?.trainNumber, "392")
        XCTAssertNil(ScheduleCatalog.template(for: ""))
    }

    func testEveryNumberOneTo899Resolves() {
        for number in 1...899 {
            let request = String(format: "%03d", number)
            XCTAssertNotNil(
                ScheduleCatalog.template(for: request),
                "no template for train \(request)"
            )
        }
    }

    func testEveryTemplateStopExistsInStationCatalog() {
        let known = Set(StationCatalog.all.map(\.name))
        for template in ScheduleCatalog.all {
            for stop in template.stops {
                XCTAssertTrue(
                    known.contains(stop.name),
                    "\(template.trainNumber): unknown stop \(stop.name)"
                )
            }
        }
    }

    func testTemplatesAreSortedByNumber() {
        let numbers = ScheduleCatalog.all.map(\.trainNumber)
        XCTAssertEqual(numbers, numbers.sorted())
    }

    func testTemplateOffsetsAreMonotonic() {
        for template in ScheduleCatalog.all {
            let stops = template.stops
            XCTAssertGreaterThanOrEqual(stops.count, 2, template.trainNumber)
            guard stops.count >= 2 else { continue }

            XCTAssertNil(stops[0].arrivalOffset, template.trainNumber)
            XCTAssertEqual(stops[0].departureOffset, 0, template.trainNumber)
            XCTAssertNotNil(stops[stops.count - 1].arrivalOffset, template.trainNumber)
            XCTAssertNil(stops[stops.count - 1].departureOffset, template.trainNumber)

            var previous = 0
            for (index, stop) in stops.enumerated() {
                guard index > 0 else { continue }
                let arrival = stop.arrivalOffset ?? stop.departureOffset ?? -1
                XCTAssertGreaterThan(arrival, previous, "\(template.trainNumber) stop \(index)")

                if index < stops.count - 1 {
                    let departure = stop.departureOffset ?? arrival
                    XCTAssertGreaterThanOrEqual(departure, arrival, "\(template.trainNumber) \(index)")
                    previous = departure
                } else {
                    previous = arrival
                }
            }
        }
    }

    func testSuggestFindsTemplatesByRouteWords() {
        let saratov = ScheduleCatalog.suggestTrains("саратов", limit: 10)
            .map(\.trainNumber)
        XCTAssertTrue(saratov.contains("016А"))

        let volgograd = ScheduleCatalog.suggestTrains("волгоград", limit: 100)
            .map(\.trainNumber)
        XCTAssertTrue(volgograd.contains("392"))

        XCTAssertEqual(ScheduleCatalog.suggestTrains("102").first?.trainNumber, "102")
        XCTAssertEqual(
            numericPart(ScheduleCatalog.suggestTrains("47").first?.trainNumber ?? ""),
            "047"
        )
    }

    // MARK: Letter-aware lookup

    /// Digits and letters of `trainNumber`, e.g. ("047", "Ж").
    private func numberParts(_ trainNumber: String) -> (digits: String, letter: String) {
        (trainNumber.filter(\.isNumber), trainNumber.filter(\.isLetter))
    }

    /// Numeric part only: generated train numbers carry letter suffixes.
    private func numericPart(_ trainNumber: String) -> String {
        trainNumber.filter(\.isNumber)
    }

    /// A train whose number ends in a letter, picked at runtime because the
    /// catalog is regenerated with new letter suffixes.
    private func letteredSample() throws -> ScheduleTemplate {
        try XCTUnwrap(
            ScheduleCatalog.all.first { $0.trainNumber.contains(where: { $0.isLetter }) },
            "catalog has no letter-suffixed train numbers"
        )
    }

    func testLetterQueryFindsTheLetteredTrain() throws {
        let sample = try letteredSample()
        let parts = numberParts(sample.trainNumber)
        XCTAssertFalse(parts.digits.isEmpty)
        XCTAssertFalse(parts.letter.isEmpty)

        // «047ж» and «47ж» both reach 047Ж.
        let padded = ScheduleCatalog.suggestTrains(parts.digits + parts.letter.lowercased())
        XCTAssertTrue(padded.map(\.trainNumber).contains(sample.trainNumber))
        XCTAssertEqual(
            ScheduleCatalog.normalizeTrainNumber(padded.first?.trainNumber ?? ""),
            ScheduleCatalog.normalizeTrainNumber(sample.trainNumber)
        )

        let compact = String(parts.digits.drop(while: { $0 == "0" }))
        XCTAssertTrue(
            ScheduleCatalog.suggestTrains(compact + parts.letter.lowercased())
                .map(\.trainNumber)
                .contains(sample.trainNumber)
        )

        // Uppercase and mixed case behave the same.
        XCTAssertTrue(
            ScheduleCatalog.suggestTrains(parts.digits + parts.letter.uppercased())
                .map(\.trainNumber)
                .contains(sample.trainNumber)
        )
    }

    func testLetterlessQueryKeepsLetterVariants() throws {
        let sample = try letteredSample()
        let parts = numberParts(sample.trainNumber)

        // «47» must not exclude «047Ж».
        let byDigits = ScheduleCatalog.suggestTrains(parts.digits)
        XCTAssertTrue(byDigits.map(\.trainNumber).contains(sample.trainNumber))
        XCTAssertEqual(numericPart(byDigits.first?.trainNumber ?? ""), parts.digits)

        // A short prefix still yields several candidates, not a single hit.
        let compact = String(parts.digits.drop(while: { $0 == "0" }))
        let prefix = String(compact.prefix(2))
        let byPrefix = ScheduleCatalog.suggestTrains(prefix, limit: 6)
        XCTAssertGreaterThanOrEqual(byPrefix.count, 2)
        XCTAssertTrue(byPrefix.map(\.trainNumber).contains(sample.trainNumber))
        XCTAssertLessThanOrEqual(byPrefix.count, 6)
    }

    func testLetterMismatchFallsBackToDigits() throws {
        let sample = try letteredSample()
        let parts = numberParts(sample.trainNumber)

        let siblings = ScheduleCatalog.all.filter {
            numericPart($0.trainNumber) == parts.digits
        }
        let used = Set(siblings.map { numberParts($0.trainNumber).letter })
        let unused = try XCTUnwrap(
            ["Я", "Ю", "Ъ", "Ы", "Э"].first { !used.contains($0) },
            "every probe letter is already in use for \(parts.digits)"
        )

        // A letter the family does not carry must still fall back to the digits.
        let hits = ScheduleCatalog.suggestTrains(parts.digits + unused.lowercased())
        XCTAssertFalse(hits.isEmpty)
        XCTAssertEqual(numericPart(hits.first?.trainNumber ?? ""), parts.digits)
    }

    func testShortNumberReturnsMoreThanOneTrain() {
        // The user-visible complaint: «47» used to yield a single row.
        let hits = ScheduleCatalog.suggestTrains("47")
        XCTAssertGreaterThan(hits.count, 1)
        XCTAssertTrue(hits.first?.trainNumber.hasPrefix("047") == true)
        XCTAssertLessThanOrEqual(hits.count, 6)
        XCTAssertEqual(
            Array(ScheduleCatalog.suggestTrains("47", limit: 3).map(\.trainNumber)),
            Array(hits.prefix(3).map(\.trainNumber))
        )
    }

    func testNumberQueryToleratesSpacesAndCase() throws {
        let sample = try letteredSample()
        let parts = numberParts(sample.trainNumber)
        let compact = String(parts.digits.drop(while: { $0 == "0" }))

        let queries = [
            compact + " " + parts.letter.lowercased(),
            " № " + compact + " " + parts.letter.uppercased(),
            compact + parts.letter.uppercased(),
        ]
        for query in queries {
            let numbers = ScheduleCatalog.suggestTrains(query).map(\.trainNumber)
            XCTAssertTrue(numbers.contains(sample.trainNumber), query)
        }
    }

    func testSuggestFindsTrainsByStopName() throws {
        let station = "Саратов-1"
        let serving = ScheduleCatalog.trains(from: station, limit: 1000)
        XCTAssertFalse(serving.isEmpty, "no template stops at \(station)")

        // A city query reaches every train calling there, whether or not the
        // route title names the city.
        let cityHits = Set(ScheduleCatalog.suggestTrains("саратов", limit: 1000).map(\.trainNumber))
        for template in serving {
            XCTAssertTrue(cityHits.contains(template.trainNumber), template.trainNumber)
        }

        // And a train whose route title never names a stop it makes can only
        // be found through the joined stop names.
        var probe: (station: String, template: ScheduleTemplate)?
        probeSearch: for template in ScheduleCatalog.all {
            for stop in template.stops.dropFirst().dropLast() {
                let city = stop.name.split(separator: "-").first.map(String.init) ?? stop.name
                guard !template.routeName.lowercased().contains(city.lowercased()) else { continue }
                probe = (stop.name, template)
                break probeSearch
            }
        }

        let found = try XCTUnwrap(probe, "every route title names all of its stops")
        let hits = ScheduleCatalog.suggestTrains(found.station, limit: 1000).map(\.trainNumber)
        XCTAssertTrue(hits.contains(found.template.trainNumber))
    }

    func testTrainsFromStation() {
        let station = "Саратов-1"
        let trains = ScheduleCatalog.trains(from: station, limit: 1000)
        XCTAssertFalse(trains.isEmpty)
        XCTAssertLessThanOrEqual(ScheduleCatalog.trains(from: station).count, 30)

        for template in trains {
            let names = template.stops.map(\.name)
            guard let index = names.firstIndex(of: station) else {
                return XCTFail("\(template.trainNumber) does not stop at \(station)")
            }
            XCTAssertLessThan(
                index,
                names.count - 1,
                "\(template.trainNumber) terminates at \(station)"
            )
        }

        var previous: (minutes: Int, number: String)?
        for template in trains {
            let key = (minutes: template.departureMinutes, number: template.trainNumber)
            if let previous = previous {
                XCTAssertTrue(
                    previous.minutes < key.minutes
                        || (previous.minutes == key.minutes && previous.number <= key.number),
                    "\(key.number) out of departure order"
                )
            }
            previous = key
        }

        // Case-insensitive, and the same trains in the same order.
        let lower = ScheduleCatalog.trains(from: "саратов-1", limit: 1000).map(\.trainNumber)
        XCTAssertEqual(lower, trains.map(\.trainNumber))
    }

    func testTrainsFromToKeepsOrder() throws {
        let sample = try XCTUnwrap(ScheduleCatalog.all.first { $0.stops.count >= 3 })
        let from = sample.stops[0].name
        let to = sample.stops[2].name

        let trains = ScheduleCatalog.trains(from: from, to: to, limit: 1000)
        XCTAssertTrue(trains.map(\.trainNumber).contains(sample.trainNumber))

        for template in trains {
            let names = template.stops.map(\.name)
            let start = try XCTUnwrap(names.firstIndex(of: from), template.trainNumber)
            let end = try XCTUnwrap(names.firstIndex(of: to), template.trainNumber)
            XCTAssertLessThan(start, end, "\(template.trainNumber) calls at \(to) before \(from)")
        }

        // The reversed pair must not surface the same run.
        XCTAssertFalse(
            ScheduleCatalog.trains(from: to, to: from, limit: 1000)
                .map(\.trainNumber)
                .contains(sample.trainNumber)
        )
    }

    func testEmptySearchFallsBackAlphabetically() {
        let expected = ScheduleCatalog.all.map(\.trainNumber).sorted()
        XCTAssertEqual(
            ScheduleCatalog.suggestTrains("", limit: 5).map(\.trainNumber),
            Array(expected.prefix(5))
        )
        XCTAssertEqual(
            ScheduleCatalog.suggestTrains("   ", limit: 5).map(\.trainNumber),
            Array(expected.prefix(5))
        )
        XCTAssertEqual(ScheduleCatalog.suggestTrains("").count, 6)
        XCTAssertTrue(ScheduleCatalog.suggestTrains("  ", limit: 0).isEmpty)
        XCTAssertTrue(ScheduleCatalog.trains().isEmpty)
        XCTAssertTrue(ScheduleCatalog.trains(from: "   ").isEmpty)
        XCTAssertTrue(ScheduleCatalog.trains(from: "Саратов-1", to: "Саратов-1").isEmpty)
    }

    // MARK: Departure time of day

    func testCuratedDepartureMinutes() {
        XCTAssertEqual(ScheduleCatalog.template(for: "016А")?.departureMinutes, 700)
        XCTAssertEqual(ScheduleCatalog.template(for: "001А")?.departureMinutes, 1410)
        XCTAssertEqual(ScheduleCatalog.template(for: "102")?.departureMinutes, 1120)

        for template in ScheduleCatalog.all {
            XCTAssertTrue(
                (0...1439).contains(template.departureMinutes),
                "\(template.trainNumber) departureMinutes out of range"
            )
        }
    }

    func testMakeTripUsesTemplateDepartureTimeOfDay() throws {
        let day = try XCTUnwrap(
            moscow.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 0, minute: 0))
        )
        let template = try XCTUnwrap(ScheduleCatalog.template(for: "016А"))
        let trip = TripBuilder.makeTrip(template: template, departureDay: day)

        XCTAssertEqual(trip.stations.count, 9)
        let firstDeparture = try XCTUnwrap(trip.stations[0].departure)
        let first = moscow.dateComponents([.hour, .minute], from: firstDeparture)
        XCTAssertEqual(first.hour, 11)
        XCTAssertEqual(first.minute, 40)
        XCTAssertNil(trip.stations[0].arrival)

        let rtishchevo = try XCTUnwrap(trip.stations[4].arrival)
        let rtishchevoTime = moscow.dateComponents([.hour, .minute], from: rtishchevo)
        XCTAssertEqual(rtishchevoTime.hour, 21)
        XCTAssertEqual(rtishchevoTime.minute, 19)
        XCTAssertNil(trip.stations[8].departure)
    }
}
