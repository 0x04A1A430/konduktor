import Foundation
import XCTest
@testable import Core

/// Версионирование сохранённых данных: конверт `{"schemaVersion":1,"payload":…}`,
/// чтение старых «голых» файлов и типизированный отказ от будущих версий.
final class SchemaEnvelopeTests: XCTestCase {

    // MARK: - Fixtures

    private func record() -> TripRecord {
        TripRecord(
            id: UUID(uuidString: "AAAAAAAA-1111-4111-8111-AAAAAAAAAAAA")!,
            trip: Fx.baseTrip,
            delayMinutes: 12,
            endedAt: Fx.d(Fx.t0 + 10_000)
        )
    }

    private func routes() -> [SavedRoute] {
        [
            SavedRoute(
                trainNumber: "016А",
                from: "Саратов-1",
                to: "Балаково",
                createdAt: Fx.d(Fx.t0),
                lastUsedAt: Fx.d(Fx.t0 + 3_600)
            ),
            SavedRoute(
                trainNumber: nil,
                from: "Москва-Павелецкая",
                to: "Рязань-1",
                createdAt: Fx.d(Fx.t0 + 7_200),
                lastUsedAt: Fx.d(Fx.t0 + 9_000)
            ),
        ]
    }

    private func wagon() -> CheckedWagon {
        CheckedWagon(
            tripID: UUID(uuidString: "CCCCCCCC-3333-4333-8333-CCCCCCCCCCCC")!,
            trainNumber: "054Э",
            entries: CheckEntry(
                values: [
                    "acceptance.documents": .flag(true),
                    "acceptance.extinguishers": .number(2),
                ],
                notes: ["acceptance.shortage": "нет"],
                updatedAt: Fx.d(Fx.t0 + 100)
            ),
            openSections: [.acceptance, .onRoute],
            completedAt: Fx.d(Fx.t0 + 1_000)
        )
    }

    // MARK: - Legacy payloads (формат до версионирования, без конверта)

    private func legacyTrip(_ trip: Trip = Fx.baseTrip) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(trip)
    }

    private func legacyRecords() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode([record()])
    }

    private func legacyRoutes(_ routes: [SavedRoute]? = nil) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .secondsSince1970
        return try encoder.encode(routes ?? self.routes())
    }

    private func legacyWagon(_ wagon: CheckedWagon? = nil) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(wagon ?? self.wagon())
    }

    private func jsonObject(_ data: Data) throws -> [String: Any] {
        let value = try JSONSerialization.jsonObject(with: data)
        return try XCTUnwrap(value as? [String: Any])
    }

    private func assertEnvelope(_ data: Data, file: StaticString = #filePath, line: UInt = #line) throws {
        let object = try jsonObject(data)
        XCTAssertEqual(object["schemaVersion"] as? Int, 1, file: file, line: line)
        XCTAssertNotNil(object["payload"], file: file, line: line)
        // Закрытые ключи: конверт детерминирован.
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("schemaVersion\":0"), file: file, line: line)
    }

    // MARK: - 1. Круговой обход в конверте

    func testVersionedRoundtripKeepsPayloadInsideEnvelope() throws {
        let trip = Fx.baseTrip
        let tripData = try TripCodec.encodeVersioned(trip)
        try assertEnvelope(tripData)
        XCTAssertEqual(try TripCodec.decodeVersioned(tripData), trip)

        let records = [record()]
        let recordsData = try TripRecordsCodec.encodeVersioned(records)
        try assertEnvelope(recordsData)
        let decodedRecords = try TripRecordsCodec.decodeVersioned(recordsData)
        XCTAssertEqual(decodedRecords.count, 1)
        XCTAssertEqual(decodedRecords.first?.id, records.first?.id)
        XCTAssertEqual(decodedRecords.first?.trip, records.first?.trip)
        XCTAssertEqual(decodedRecords.first?.delayMinutes, records.first?.delayMinutes)
        XCTAssertEqual(decodedRecords.first?.endedAt, records.first?.endedAt)

        let saved = routes()
        let routesData = try SavedRoutesCodec.encodeVersioned(saved)
        try assertEnvelope(routesData)
        XCTAssertEqual(try SavedRoutesCodec.decodeVersioned(routesData), saved)

        let checklist = wagon()
        let checklistData = try ChecklistCodec.encodeVersioned(checklist)
        try assertEnvelope(checklistData)
        XCTAssertEqual(try ChecklistCodec.decodeVersioned(checklistData), checklist)

        // Детерминизм: одинаковый payload — одинаковые байты.
        XCTAssertEqual(try TripCodec.encodeVersioned(trip), tripData)
        XCTAssertEqual(try ChecklistCodec.encodeVersioned(checklist), checklistData)
    }

    // MARK: - 2. Старый файл без версии читается

    func testLegacyPayloadWithoutVersionDecodes() throws {
        // `Fx.baseTrip` and `routes()` create a new UUID per call — bind once.
        let trip = Fx.baseTrip
        let saved = routes()

        let tripData = try legacyTrip(trip)
        XCTAssertNil(try jsonObject(tripData)["schemaVersion"])
        XCTAssertEqual(try TripCodec.decodeVersioned(tripData), trip)

        let recordsData = try legacyRecords()
        let decodedRecords = try TripRecordsCodec.decodeVersioned(recordsData)
        XCTAssertEqual(decodedRecords.count, 1)
        XCTAssertEqual(decodedRecords.first?.id, record().id)

        let routesData = try legacyRoutes(saved)
        XCTAssertEqual(try SavedRoutesCodec.decodeVersioned(routesData), saved)

        let checklist = wagon()
        let checklistData = try legacyWagon(checklist)
        XCTAssertEqual(try ChecklistCodec.decodeVersioned(checklistData), checklist)
    }

    // MARK: - 3. Будущая версия — типизированная ошибка

    func testFutureVersionThrowsUnsupportedVersion() {
        let future = Data(#"{"schemaVersion":99,"payload":{}}"#.utf8)

        func assertUnsupported(_ body: () throws -> Void, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertThrowsError(try body(), file: file, line: line) { error in
                XCTAssertEqual(error as? SchemaError, .unsupportedVersion(99), file: file, line: line)
            }
        }

        assertUnsupported { _ = try TripCodec.decodeVersioned(future) }
        assertUnsupported { _ = try TripRecordsCodec.decodeVersioned(future) }
        assertUnsupported { _ = try SavedRoutesCodec.decodeVersioned(future) }
        assertUnsupported { _ = try ChecklistCodec.decodeVersioned(future) }
    }

    // MARK: - 4. Битый JSON бросает и восстановим

    func testCorruptJSONThrowsAndRecovers() throws {
        let corrupt = Data("не поезд".utf8)

        XCTAssertThrowsError(try TripCodec.decodeVersioned(corrupt))
        XCTAssertThrowsError(try TripRecordsCodec.decodeVersioned(corrupt))
        XCTAssertThrowsError(try SavedRoutesCodec.decodeVersioned(corrupt))
        XCTAssertThrowsError(try ChecklistCodec.decodeVersioned(corrupt))

        // После ошибки запись с нуля снова читается: состояние не «залипло».
        let trip = Fx.baseTrip
        let fresh = try TripCodec.encodeVersioned(trip)
        XCTAssertEqual(try TripCodec.decodeVersioned(fresh), trip)
    }

    // MARK: - 5. Пересохранение старого файла даёт версию 1

    func testReencodeAfterLegacyReadProducesVersionOne() throws {
        let trip = Fx.baseTrip
        let legacy = try TripCodec.decodeVersioned(try legacyTrip(trip))
        let migrated = try TripCodec.encodeVersioned(legacy)

        let object = try jsonObject(migrated)
        XCTAssertEqual(object["schemaVersion"] as? Int, 1)
        XCTAssertEqual(try TripCodec.decodeVersioned(migrated), trip)

        let saved = routes()
        let restored = try SavedRoutesCodec.decodeVersioned(try legacyRoutes(saved))
        let migratedRoutes = try SavedRoutesCodec.encodeVersioned(restored)
        XCTAssertEqual(try jsonObject(migratedRoutes)["schemaVersion"] as? Int, 1)
        XCTAssertEqual(try SavedRoutesCodec.decodeVersioned(migratedRoutes), saved)
    }
}
