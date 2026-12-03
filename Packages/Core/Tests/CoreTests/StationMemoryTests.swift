import XCTest
@testable import Core

final class StationMemoryTests: XCTestCase {

    // MARK: - Codec

    func testCodecRoundtrip() throws {
        let entries = [
            StationMemoryEntry(
                name: "Саратов-1",
                note: "Выход к Волге",
                platform: .right,
                updatedAt: Fx.d(Fx.t0)
            ),
            StationMemoryEntry(
                name: "Рязань-1",
                note: nil,
                platform: nil,
                updatedAt: Fx.d(Fx.t0 + 60)
            ),
        ]

        let data = try StationMemoryCodec.encode(entries)
        let text = String(decoding: data, as: UTF8.self)

        XCTAssertTrue(text.contains("\"schemaVersion\":1"))
        XCTAssertTrue(text.contains("\"note\":\"Выход к Волге\""))
        // Sorted keys keep the file deterministic.
        XCTAssertTrue(text.hasPrefix("{\"schemaVersion\":1,\"stations\":["))

        let decoded = try StationMemoryCodec.decode(data)
        XCTAssertEqual(decoded.count, 2)
        // Sorted by folded name: «Рязань-1» before «Саратов-1».
        XCTAssertEqual(decoded.map(\.name), ["Рязань-1", "Саратов-1"])

        let saratov = try XCTUnwrap(decoded.first { $0.name == "Саратов-1" })
        XCTAssertEqual(saratov.note, "Выход к Волге")
        XCTAssertEqual(saratov.platform, .right)
        XCTAssertEqual(saratov.updatedAt, Fx.d(Fx.t0))

        let ryazan = try XCTUnwrap(decoded.first { $0.name == "Рязань-1" })
        XCTAssertNil(ryazan.note)
        XCTAssertNil(ryazan.platform)
    }

    // MARK: - Merging

    func testApplyFillsEmptyNoteAndUnknownPlatform() {
        let trip = Fx.baseTrip
        let memory = [
            StationMemoryEntry(name: "Саратов-1", note: "Выход к городу", platform: .right, updatedAt: Fx.d(Fx.t0)),
            StationMemoryEntry(name: "Рязань-1", platform: .left, updatedAt: Fx.d(Fx.t0 + 60)),
        ]

        let merged = StationMemoryMerging.apply(memory: memory, to: trip)

        let saratov = merged.stations[2]
        XCTAssertEqual(saratov.note, "Выход к городу")
        XCTAssertEqual(saratov.platform, .right)

        let ryazan = merged.stations[1]
        XCTAssertNil(ryazan.note)
        XCTAssertEqual(ryazan.platform, .left)

        // Stations without memory and every other field stay as they were.
        XCTAssertNil(merged.stations[0].note)
        XCTAssertEqual(merged.stations[0].platform, .unknown)
        XCTAssertEqual(merged.trainNumber, trip.trainNumber)
        XCTAssertEqual(merged.id, trip.id)
        XCTAssertEqual(merged.stations.map(\.id), trip.stations.map(\.id))
        XCTAssertEqual(merged.stations.map(\.name), trip.stations.map(\.name))
        XCTAssertEqual(merged.stations.map(\.arrival), trip.stations.map(\.arrival))
    }

    func testApplyKeepsTripValues() {
        var trip = Fx.baseTrip
        trip.stations[1].note = "Своя заметка"
        trip.stations[1].platform = .left
        trip.stations[2].platform = .right

        let memory = [
            StationMemoryEntry(name: "Рязань-1", note: "Из памяти", platform: .right, updatedAt: Fx.d(Fx.t0)),
            StationMemoryEntry(name: "Саратов-1", note: "   ", platform: .left, updatedAt: Fx.d(Fx.t0 + 60)),
            StationMemoryEntry(name: "Москва-Павелецкая", platform: .unknown, updatedAt: Fx.d(Fx.t0 + 120)),
        ]

        let merged = StationMemoryMerging.apply(memory: memory, to: trip)

        // A written note and a chosen side are never overwritten.
        XCTAssertEqual(merged.stations[1].note, "Своя заметка")
        XCTAssertEqual(merged.stations[1].platform, .left)
        XCTAssertEqual(merged.stations[2].platform, .right)
        // A blank note and an `.unknown` side are ignored, not invented.
        XCTAssertNil(merged.stations[2].note)
        XCTAssertEqual(merged.stations[0].platform, .unknown)
    }

    func testApplyLatestDuplicateWinsAndFoldsNames() {
        var trip = Fx.baseTrip
        trip.stations[2].platform = .unknown

        let memory = [
            StationMemoryEntry(name: " саратов-1 ", note: "Старая", platform: .left, updatedAt: Fx.d(Fx.t0)),
            StationMemoryEntry(name: "САРАТОВ-1", note: "Новая", platform: .right, updatedAt: Fx.d(Fx.t0 + 120)),
        ]

        let merged = StationMemoryMerging.apply(memory: memory, to: trip)

        XCTAssertEqual(merged.stations[2].note, "Новая")
        XCTAssertEqual(merged.stations[2].platform, .right)
        // Unknown names change nothing.
        XCTAssertNil(merged.stations[1].note)
        XCTAssertEqual(merged.stations[1].platform, .unknown)

        // Empty memory is a no-op; empty station names never match.
        XCTAssertEqual(StationMemoryMerging.apply(memory: [], to: trip), trip)
        XCTAssertEqual(StationMemoryMerging.key(for: "  Саратов-1 "), StationMemoryMerging.key(for: "саратов-1"))
    }
}
