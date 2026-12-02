import XCTest
@testable import Core

final class CodecTests: XCTestCase {

    func testTripRoundtrip() throws {
        let trip = Fx.baseTrip

        let data = try TripCodec.encode(trip)
        let decoded = try TripCodec.decode(data)

        XCTAssertEqual(decoded, trip)
        XCTAssertEqual(decoded.stations.count, trip.stations.count)
    }

    func testTripRecordsRoundtrip() throws {
        let records = [
            TripRecord(
                id: UUID(uuidString: "AAAAAAAA-1111-4111-8111-AAAAAAAAAAAA")!,
                trip: Fx.baseTrip,
                delayMinutes: 12,
                endedAt: Fx.d(Fx.t0 + 10_000)
            ),
            TripRecord(
                id: UUID(uuidString: "BBBBBBBB-2222-4222-8222-BBBBBBBBBBBB")!,
                trip: Fx.baseTrip,
                delayMinutes: -3,
                endedAt: Fx.d(Fx.t0 + 20_000)
            ),
        ]

        let data = try TripRecordsCodec.encode(records)
        let decoded = try TripRecordsCodec.decode(data)

        XCTAssertEqual(decoded.count, records.count)
        for (lhs, rhs) in zip(decoded, records) {
            XCTAssertEqual(lhs.id, rhs.id)
            XCTAssertEqual(lhs.trip, rhs.trip)
            XCTAssertEqual(lhs.delayMinutes, rhs.delayMinutes)
            XCTAssertEqual(lhs.endedAt, rhs.endedAt)
        }
    }

    func testDecodeInvalidDataThrows() {
        let garbage = Data("не поезд".utf8)

        XCTAssertThrowsError(try TripCodec.decode(garbage))
        XCTAssertThrowsError(try TripRecordsCodec.decode(garbage))
    }
}
