import XCTest
@testable import Core

final class ProvidersTests: XCTestCase {

    func testManualProviderReturnsTrip() async throws {
        let trip = Fx.baseTrip
        let provider = ManualProvider(trip: trip)

        let fetched = try await provider.fetchTrip(trainNumber: "016А", date: Fx.d(Fx.t0))

        XCTAssertEqual(fetched, trip)
    }

    func testRemoteProviderThrowsNotImplemented() async {
        let provider = RemoteProvider(baseURL: URL(string: "https://example.invalid/api")!)

        do {
            _ = try await provider.fetchTrip(trainNumber: "016А", date: Fx.d(Fx.t0))
            XCTFail("RemoteProvider must throw .notImplemented")
        } catch {
            XCTAssertEqual(error as? ScheduleError, .notImplemented)
        }
    }

    func testMockProviderDecodesBundledResource() async throws {
        let provider = MockProvider()

        let trip = try await provider.fetchTrip(trainNumber: "016А", date: DemoData.fixedNow)

        XCTAssertFalse(trip.trainNumber.isEmpty)
        XCTAssertFalse(trip.stations.isEmpty)
        XCTAssertNotNil(trip.firstDeparture)
        XCTAssertNotNil(trip.lastArrival)
    }
}
