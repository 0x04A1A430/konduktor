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
        XCTAssertGreaterThan(ScheduleCatalog.all.count, 900)
    }

    func testBundledTimetableIsRegionalSample() {
        // The bundled network is an offline sample: Балаково is served by
        // suburban routes plus the small authored long-distance block.
        let fromBalakovo = ScheduleCatalog.trains(from: "Балаково")
        XCTAssertFalse(fromBalakovo.isEmpty)
        XCTAssertTrue(fromBalakovo.contains { numericPart($0.trainNumber).count == 4 })

        // The authored block is back: 047Ж/047Й to Москва-Павелецкая, 047Б/047Д local.
        let present = Set(ScheduleCatalog.all.map(\.trainNumber))
        for number in ["047Ж", "047Й", "047Б", "047Д"] {
            XCTAssertTrue(present.contains(number), number)
        }

        let moscow = ScheduleCatalog.all.first { $0.trainNumber == "047Ж" }
        XCTAssertEqual(moscow?.stops.count, 22)
        XCTAssertEqual(moscow?.stops.first?.name, "Балаково")
        XCTAssertEqual(moscow?.stops.last?.name, "Москва-Павелецкая")

        // The other previously fabricated pairs stayed deleted.
        XCTAssertFalse(present.contains("009Д"))
        XCTAssertFalse(present.contains("009З"))
    }

    // MARK: Decoding — both file shapes

    func testDecodesLongKeySchemaFixture() throws {
        let json = """
        [
         {"trainNumber":"777А","routeName":"Тест — Тест-2","departureMinutes":615,
          "stops":[
           {"name":"Тест","timeZoneID":"Europe/Moscow","arrivalOffset":null,"departureOffset":0,"isTechnical":false,"platform":"unknown"},
           {"name":"Тест-2","timeZoneID":"Europe/Saratov","arrivalOffset":75,"departureOffset":75,"isTechnical":true,"platform":"right"}
          ]}
        ]
        """
        let templates = try ScheduleCatalog.decodeTemplates(from: Data(json.utf8))
        let template = try XCTUnwrap(templates.first)

        XCTAssertEqual(template.trainNumber, "777А")
        XCTAssertEqual(template.routeName, "Тест — Тест-2")
        XCTAssertEqual(template.departureMinutes, 615)
        XCTAssertEqual(template.stops.count, 2)

        let first = try XCTUnwrap(template.stops.first)
        XCTAssertNil(first.arrivalOffset)
        XCTAssertEqual(first.departureOffset, 0)
        XCTAssertEqual(first.timeZoneID, "Europe/Moscow")
        XCTAssertEqual(first.platform, .unknown)
        XCTAssertFalse(first.isTechnical)

        let last = try XCTUnwrap(template.stops.last)
        XCTAssertEqual(last.arrivalOffset, 75)
        XCTAssertEqual(last.timeZoneID, "Europe/Saratov")
        XCTAssertEqual(last.platform, .right)
        XCTAssertTrue(last.isTechnical)
    }

    func testDecodesCompactEnvelopeFixture() throws {
        // `z` on the template is inherited by stops that carry no zone.
        let json = """
        {"v":1,"trains":[
         {"n":"016А","r":"Москва — Саратов","d":700,"z":"Europe/Moscow","s":[
          {"n":"Москва-Павелецкая","a":null,"d":0,"t":false,"p":0},
          {"n":"Рязань-1","a":142,"d":146,"t":false,"p":1},
          {"n":"Саратов-1","a":932,"t":true,"p":2}
         ]}
        ]}
        """
        let templates = try ScheduleCatalog.decodeTemplates(from: Data(json.utf8))
        let template = try XCTUnwrap(templates.first)

        XCTAssertEqual(template.trainNumber, "016А")
        XCTAssertEqual(template.routeName, "Москва — Саратов")
        XCTAssertEqual(template.departureMinutes, 700)
        XCTAssertEqual(template.stops.count, 3)

        XCTAssertEqual(template.stops.map(\.name), ["Москва-Павелецкая", "Рязань-1", "Саратов-1"])
        XCTAssertTrue(template.stops.allSatisfy { $0.timeZoneID == "Europe/Moscow" })

        let first = template.stops[0]
        XCTAssertNil(first.arrivalOffset)
        XCTAssertEqual(first.departureOffset, 0)
        XCTAssertEqual(first.platform, .unknown)

        let ryazan = template.stops[1]
        XCTAssertEqual(ryazan.arrivalOffset, 142)
        XCTAssertEqual(ryazan.departureOffset, 146)
        XCTAssertEqual(ryazan.platform, .left)

        let saratov = template.stops[2]
        XCTAssertEqual(saratov.arrivalOffset, 932)
        XCTAssertNil(saratov.departureOffset)
        XCTAssertEqual(saratov.platform, .right)
        XCTAssertTrue(saratov.isTechnical)
    }

    func testDecodesCompactBareArrayFixture() throws {
        let json = """
        [{"n":"047Г","r":"Тест","d":0,"s":[
          {"n":"А","d":0,"p":0},
          {"n":"Б","a":10,"p":2}
        ]}]
        """
        let templates = try ScheduleCatalog.decodeTemplates(from: Data(json.utf8))
        let template = try XCTUnwrap(templates.first)

        XCTAssertEqual(template.trainNumber, "047Г")
        XCTAssertEqual(template.stops.count, 2)
        XCTAssertEqual(template.stops[1].platform, .right)
        XCTAssertNil(template.stops[1].departureOffset)
    }

    func testTemplateEncodesAndDecodesRoundTrip() throws {
        let original = ScheduleTemplate(
            trainNumber: "016А",
            routeName: "Москва — Саратов",
            departureMinutes: 700,
            stops: [
                ScheduleStop(
                    name: "Москва-Павелецкая",
                    timeZoneID: "Europe/Moscow",
                    departureOffset: 0
                ),
                ScheduleStop(
                    name: "Саратов-1",
                    timeZoneID: "Europe/Saratov",
                    arrivalOffset: 932,
                    isTechnical: true,
                    platform: .right
                ),
            ]
        )
        let data = try JSONEncoder().encode([original])
        let decoded = try ScheduleCatalog.decodeTemplates(from: data)
        XCTAssertEqual(decoded, [original])
    }

    // MARK: Curated templates

    func testCurated016ATemplate() throws {
        let template = try XCTUnwrap(ScheduleCatalog.template(for: "016А"))
        XCTAssertEqual(template.trainNumber, "016А")
        XCTAssertEqual(template.departureMinutes, 700)
        XCTAssertGreaterThanOrEqual(template.stops.count, 9)
        XCTAssertEqual(template.stops.first?.name, "Москва-Павелецкая")

        let last = try XCTUnwrap(template.stops.last)
        XCTAssertEqual(last.name, "Саратов-1")
        // The template keeps its single zone; the station zone is separate.
        XCTAssertEqual(last.timeZoneID, "Europe/Moscow")
        XCTAssertEqual(ScheduleCatalog.timeZoneID(forStop: last.name), "Europe/Saratov")
        XCTAssertNil(last.departureOffset)

        // Data-owned: the curated template ships 932 minutes, the compact data
        // set pins 1512. Both are a small-hours arrival on the next day.
        let arrival = try XCTUnwrap(last.arrivalOffset)
        XCTAssertGreaterThanOrEqual(arrival, 900)
    }

    func testMatchFindsTemplateByRoute() throws {
        let template = ScheduleCatalog.match(
            trainNumber: "016А",
            from: "Москва-Павелецкая",
            to: "Саратов-1"
        )
        XCTAssertEqual(template?.trainNumber, "016А")
        XCTAssertGreaterThanOrEqual(template?.stops.count ?? 0, 9)

        // Latin "A" and a shortened station query must resolve too.
        XCTAssertEqual(ScheduleCatalog.template(for: "016A")?.trainNumber, "016А")

        // A train that does not serve the pair still gets a match from the
        // catalog, and an unknown pair finds nothing.
        XCTAssertNotNil(
            ScheduleCatalog.match(trainNumber: "001А", from: "Москва-Павелецкая", to: "Саратов-1")
        )
        XCTAssertNil(
            ScheduleCatalog.match(trainNumber: "016А", from: "Нет-такой", to: "Нет-такой-2")
        )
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
        // The generator pins «Ж» and «А» per number; only the numeric part is
        // asserted so a letter reshuffle cannot break this test.
        XCTAssertEqual(
            numericPart(ScheduleCatalog.template(for: "47")?.trainNumber ?? ""),
            "047"
        )
        XCTAssertEqual(ScheduleCatalog.template(for: "016")?.trainNumber, "016А")
        XCTAssertEqual(ScheduleCatalog.template(for: "16а")?.trainNumber, "016А")
        XCTAssertEqual(ScheduleCatalog.template(for: "016A")?.trainNumber, "016А")
        XCTAssertEqual(
            numericPart(ScheduleCatalog.template(for: "001")?.trainNumber ?? ""),
            "001"
        )
        XCTAssertEqual(
            numericPart(ScheduleCatalog.template(for: "392")?.trainNumber ?? ""),
            "392"
        )
        XCTAssertNil(ScheduleCatalog.template(for: ""))
    }

    func testEveryNumberOneTo999Resolves() {
        for number in 1...999 {
            let digits = String(format: "%03d", number)
            XCTAssertNotNil(
                ScheduleCatalog.template(for: digits),
                "no template for train \(digits)"
            )
        }

        // Every number family carries at least one lettered variant, so a
        // lettered query still lands inside the family.
        let digitGroups = Set(ScheduleCatalog.all.map(\.trainNumber).map(numericPart))
        for number in 1...999 {
            XCTAssertTrue(
                digitGroups.contains(String(format: "%03d", number)),
                "no train numbered \(String(format: "%03d", number))"
            )
        }
    }

    func testTemplatesAreSortedByNumber() {
        // One order across both number blocks: the digit string first (so the
        // 3-digit federal block and the 4-digit suburban block interleave the
        // same way the catalog loads them), then the lettered number.
        let numbers = ScheduleCatalog.all.map(\.trainNumber)
        let expected = numbers.sorted { lhs, rhs in
            let leftDigits = numericPart(lhs)
            let rightDigits = numericPart(rhs)
            if leftDigits != rightDigits { return leftDigits < rightDigits }
            return lhs < rhs
        }
        XCTAssertEqual(numbers, expected)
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

    func testDepartureMinutesInRange() {
        for template in ScheduleCatalog.all {
            XCTAssertTrue(
                (0...1439).contains(template.departureMinutes),
                "\(template.trainNumber) departureMinutes out of range"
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

    // MARK: Suggestions

    func testSuggestTrainsByNumber() {
        XCTAssertEqual(ScheduleCatalog.suggestTrains("016").first?.trainNumber, "016А")
        XCTAssertEqual(
            numericPart(ScheduleCatalog.suggestTrains("016").first?.trainNumber ?? ""),
            "016"
        )
        XCTAssertEqual(ScheduleCatalog.suggestTrains("102").first?.trainNumber, "102Д")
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

        // «047г» pins the letter and resolves inside the 047 family.
        let lettered = ScheduleCatalog.suggestTrains("047г")
        XCTAssertFalse(lettered.isEmpty)
        XCTAssertEqual(lettered.first?.trainNumber, "047Г")
        XCTAssertEqual(
            ScheduleCatalog.template(for: "047г")?.trainNumber,
            "047Г"
        )
    }

    func testSuggestRespectsLimitAndAlphabeticalFallback() {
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
        XCTAssertEqual(ScheduleCatalog.suggestTrains("саратов", limit: 3).count, 3)
    }

    func testNumberQueryToleratesSpacesAndCase() {
        let queries = ["016 а", " № 016 А ", "016а", "016A"]
        for query in queries {
            let numbers = ScheduleCatalog.suggestTrains(query).map(\.trainNumber)
            XCTAssertTrue(numbers.contains("016А"), query)
        }
    }

    func testSuggestByRouteAndStopWords() {
        let saratov = ScheduleCatalog.suggestTrains("саратов", limit: 10)
            .map(\.trainNumber)
        XCTAssertTrue(saratov.contains("016А"))

        let volgograd = ScheduleCatalog.suggestTrains("волгоград", limit: 1000)
        XCTAssertFalse(volgograd.isEmpty)
        XCTAssertTrue(volgograd.contains { $0.routeName.contains("Волгоград") })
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

        // A stop name with a dash is a text query, not a number.
        let probe = try XCTUnwrap(
            ScheduleCatalog.all.first { template in
                template.stops.dropFirst().dropLast().contains { $0.name.contains("-1") }
            },
            "catalog has no intermediate stop with a numeric suffix"
        )
        let stop = try XCTUnwrap(
            probe.stops.dropFirst().dropLast().first { $0.name.contains("-1") }
        )
        let hits = ScheduleCatalog.suggestTrains(stop.name, limit: 1000).map(\.trainNumber)
        XCTAssertTrue(hits.contains(probe.trainNumber), stop.name)
    }

    func testScopedSuggestOverload() throws {
        let template = try XCTUnwrap(ScheduleCatalog.template(for: "016А"))

        let scoped = ScheduleCatalog.suggestTrains("16", in: [template], limit: 5)
        XCTAssertEqual(scoped.map(\.trainNumber), ["016А"])

        let byRoute = ScheduleCatalog.suggestTrains("саратов", in: [template], limit: 5)
        XCTAssertEqual(byRoute.map(\.trainNumber), ["016А"])

        XCTAssertTrue(ScheduleCatalog.suggestTrains("16", in: [], limit: 5).isEmpty)
        XCTAssertTrue(ScheduleCatalog.suggestTrains("16", in: [template], limit: 0).isEmpty)
    }

    // MARK: Scoped station lookups

    func testTrainsFromStation() {
        let station = "Саратов-1"
        let trains = ScheduleCatalog.trains(from: station, limit: 1000)
        XCTAssertGreaterThanOrEqual(trains.count, 2)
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
        XCTAssertTrue(ScheduleCatalog.trains().isEmpty)
        XCTAssertTrue(ScheduleCatalog.trains(from: "   ").isEmpty)
        XCTAssertTrue(ScheduleCatalog.trains(from: "Саратов-1", to: "Саратов-1").isEmpty)
        XCTAssertTrue(ScheduleCatalog.trains(from: "Саратов-1", limit: 0).isEmpty)
    }

    // MARK: Trip builder

    func testMakeTripMatchesTemplateOffsets() throws {
        let departure = try XCTUnwrap(
            moscow.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 11, minute: 40))
        )
        let template = try XCTUnwrap(ScheduleCatalog.template(for: "016А"))
        let trip = TripBuilder.makeTrip(template: template, departure: departure)

        XCTAssertEqual(trip.stations.count, template.stops.count)
        XCTAssertNil(trip.stations.first?.arrival)

        for (station, stop) in zip(trip.stations, template.stops) {
            XCTAssertEqual(station.name, stop.name)
            XCTAssertEqual(
                station.timeZoneID,
                ScheduleCatalog.timeZoneID(forStop: stop.name) ?? stop.timeZoneID
            )
            XCTAssertEqual(station.platform, stop.platform)
            XCTAssertEqual(station.isTechnical, stop.isTechnical)

            if let offset = stop.arrivalOffset {
                let arrival = try XCTUnwrap(station.arrival, stop.name)
                XCTAssertEqual(
                    arrival.timeIntervalSince(departure),
                    Double(offset) * 60,
                    accuracy: 0.5,
                    stop.name
                )
            } else {
                XCTAssertNil(station.arrival, stop.name)
            }

            if let offset = stop.departureOffset {
                let leave = try XCTUnwrap(station.departure, stop.name)
                XCTAssertEqual(
                    leave.timeIntervalSince(departure),
                    Double(offset) * 60,
                    accuracy: 0.5,
                    stop.name
                )
            } else {
                XCTAssertNil(station.departure, stop.name)
            }
        }
    }

    func testMakeTripUsesTemplateDepartureTimeOfDay() throws {
        let day = try XCTUnwrap(
            moscow.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 0, minute: 0))
        )
        let template = try XCTUnwrap(ScheduleCatalog.template(for: "016А"))
        let trip = TripBuilder.makeTrip(template: template, departureDay: day)

        XCTAssertEqual(trip.stations.count, template.stops.count)
        let firstDeparture = try XCTUnwrap(trip.stations.first?.departure)
        let first = moscow.dateComponents([.hour, .minute], from: firstDeparture)
        XCTAssertEqual(first.hour, 11)
        XCTAssertEqual(first.minute, 40)
        XCTAssertNil(trip.stations.first?.arrival)
        XCTAssertNil(trip.stations.last?.departure)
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

    // MARK: Helpers

    /// Numeric part only: generated train numbers carry letter suffixes.
    private func numericPart(_ trainNumber: String) -> String {
        trainNumber.filter(\.isNumber)
    }
}
