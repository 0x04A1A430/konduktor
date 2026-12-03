import XCTest
@testable import Core

final class WagonChecklistTests: XCTestCase {

    private let tripID = UUID(uuidString: "CCCCCCCC-3333-4333-8333-CCCCCCCCCCCC")!

    private func emptyEntry() -> CheckEntry {
        CheckEntry(updatedAt: Date(timeIntervalSince1970: 1_700_000_000))
    }

    /// Заполняет значение, подходящее типу пункта.
    private func filledValue(for item: CheckItem) -> CheckValue {
        switch item.kind {
        case .toggle: return .flag(true)
        case .number: return .number(max(1, item.minimum ?? 0))
        case .text: return .text("норма")
        case .choice: return .choice(item.choices.first ?? "—")
        }
    }

    // MARK: 1

    func testTemplateHasAllSectionsAndAtLeastTwentyItems() {
        let items = ChecklistTemplate.items

        XCTAssertGreaterThanOrEqual(items.count, 20)

        let sections = Set(items.map(\.section))
        XCTAssertEqual(sections, Set(CheckSection.allCases))

        for section in CheckSection.allCases {
            XCTAssertFalse(
                items.filter { $0.section == section }.isEmpty,
                "раздел \(section.rawValue) пуст"
            )
        }
    }

    // MARK: 2

    func testTemplateIDsAreUnique() {
        let ids = ChecklistTemplate.items.map(\.id)

        XCTAssertGreaterThanOrEqual(ids.count, 20)
        XCTAssertEqual(ids.count, Set(ids).count, "id пунктов должны быть уникальны")
        for id in ids {
            XCTAssertFalse(id.isEmpty)
            XCTAssertFalse(id.contains(" "), "id не должен содержать пробелов: \(id)")
        }
    }

    // MARK: 3

    func testRequiredToggleCountsTowardProgress() {
        let item = ChecklistTemplate.items.first {
            $0.section == .acceptance && $0.kind == .toggle && $0.isRequired
        }
        let toggle = try! XCTUnwrap(item)

        var entry = emptyEntry()
        XCTAssertFalse(ChecklistProgress.isComplete(entry.values[toggle.id]))

        entry.values[toggle.id] = .flag(true)

        let progress = ChecklistProgress(entries: entry)
        XCTAssertTrue(ChecklistProgress.isComplete(entry.values[toggle.id]))
        XCTAssertEqual(progress.requiredDone, 1)
        XCTAssertEqual(
            progress.sections[.acceptance]?.requiredDone,
            1
        )
        XCTAssertGreaterThan(progress.percentage, 0)
        XCTAssertLessThan(progress.percentage, 100)
    }

    // MARK: 4

    func testNumberAndTextDoNotCompleteWithoutValue() {
        // Пункт без нормы: 0 — валидное значение.
        let number = ChecklistTemplate.items.first {
            $0.kind == .number && $0.isRequired && $0.minimum == nil
        }
        let text = ChecklistTemplate.items.first {
            $0.section == .acceptance && $0.kind == .text && $0.isRequired
        }

        let numberItem = try! XCTUnwrap(number)
        let textItem = try! XCTUnwrap(text)

        let empty = emptyEntry()
        XCTAssertFalse(ChecklistProgress.isComplete(empty.values[numberItem.id]))
        XCTAssertFalse(ChecklistProgress.isComplete(empty.values[textItem.id]))

        var blank = emptyEntry()
        blank.values[numberItem.id] = .number(0)      // 0 — валидное значение
        blank.values[textItem.id] = .text("   ")      // пустой текст — не заполнено

        XCTAssertTrue(ChecklistProgress.isComplete(blank.values[numberItem.id]))
        XCTAssertFalse(ChecklistProgress.isComplete(blank.values[textItem.id]))

        let progress = ChecklistProgress(entries: empty)
        XCTAssertEqual(progress.done, 0)
        XCTAssertEqual(progress.requiredDone, 0)
        XCTAssertLessThan(progress.percentage, 100)
    }

    // MARK: 5

    func testCodecRoundTripAndDeterminism() throws {
        var values: [String: CheckValue] = [:]
        for item in ChecklistTemplate.items.prefix(6) {
            values[item.id] = filledValue(for: item)
        }

        let wagon = CheckedWagon(
            tripID: tripID,
            trainNumber: "054Э",
            entries: CheckEntry(
                values: values,
                notes: ["acceptance.shortage": "нет"],
                updatedAt: Date(timeIntervalSince1970: 1_700_000_100)
            ),
            openSections: [.onRoute, .acceptance],
            completedAt: Date(timeIntervalSince1970: 1_700_001_000)
        )

        let data = try ChecklistCodec.encode(wagon)
        let decoded = try ChecklistCodec.decode(data)

        XCTAssertEqual(decoded, wagon)
        XCTAssertEqual(decoded.tripID, tripID)
        XCTAssertEqual(decoded.trainNumber, "054Э")
        XCTAssertEqual(decoded.openSections, [.onRoute, .acceptance])
        XCTAssertEqual(decoded.completedAt, wagon.completedAt)

        // Детерминизм: одинаковые данные — одинаковые байты,
        // `Set` сериализуется отсортированным массивом.
        let second = try ChecklistCodec.encode(wagon)
        XCTAssertEqual(data, second)
        XCTAssertEqual(
            String(decoding: data, as: UTF8.self).contains("[\"acceptance\",\"onRoute\"]"),
            true
        )
    }

    // MARK: 6

    func testProgressIsHundredPercentOnlyWhenAllRequiredFilled() {
        let requiredItems = ChecklistTemplate.items.filter(\.isRequired)
        XCTAssertGreaterThan(requiredItems.count, 0)

        var entry = emptyEntry()
        for item in requiredItems {
            entry.values[item.id] = filledValue(for: item)
        }

        let full = ChecklistProgress(entries: entry)
        XCTAssertEqual(full.requiredDone, full.required)
        XCTAssertEqual(full.required, requiredItems.count)
        XCTAssertEqual(full.percentage, 100, accuracy: 0.0001)
        XCTAssertTrue(full.isComplete)

        // Убираем один обязательный пункт — 100 % больше нет.
        entry.values[requiredItems[0].id] = nil
        let partial = ChecklistProgress(entries: entry)
        XCTAssertEqual(partial.requiredDone, full.required - 1)
        XCTAssertLessThan(partial.percentage, 100)
        XCTAssertFalse(partial.isComplete)

        // Полузаполненный переключатель не закрывает пункт.
        entry.values[requiredItems[0].id] = .flag(false)
        XCTAssertLessThan(ChecklistProgress(entries: entry).percentage, 100)
    }

    // MARK: 7

    func testNumberBelowMinimumIsNotComplete() throws {
        let item = try XCTUnwrap(
            ChecklistTemplate.items.first { $0.id == "acceptance.extinguishers" }
        )
        XCTAssertEqual(item.minimum ?? -1, 2, accuracy: 0.0001)

        var entry = emptyEntry()
        entry.values[item.id] = .number(1)

        XCTAssertFalse(ChecklistProgress.isComplete(.number(1), minimum: item.minimum))
        XCTAssertFalse(ChecklistProgress.isComplete(.number(1), item: item))
        XCTAssertEqual(ChecklistProgress(entries: entry).requiredDone, 0)
        XCTAssertFalse(ChecklistProgress(entries: entry).isComplete)
    }

    // MARK: 8

    func testNumberEqualToMinimumIsComplete() throws {
        let item = try XCTUnwrap(
            ChecklistTemplate.items.first { $0.id == "acceptance.extinguishers" }
        )

        var entry = emptyEntry()
        entry.values[item.id] = .number(item.minimum ?? 0)

        XCTAssertTrue(ChecklistProgress.isComplete(.number(2), minimum: item.minimum))
        XCTAssertTrue(ChecklistProgress.isComplete(.number(2), item: item))
        XCTAssertEqual(ChecklistProgress(entries: entry).requiredDone, 1)
    }

    // MARK: 9

    func testNumberWithoutMinimumAcceptsAnyFiniteValue() throws {
        let item = try XCTUnwrap(
            ChecklistTemplate.items.first {
                $0.kind == .number && $0.minimum == nil
            }
        )

        XCTAssertTrue(ChecklistProgress.isComplete(.number(0), item: item))
        XCTAssertTrue(ChecklistProgress.isComplete(.number(0.5), item: item))
        XCTAssertFalse(ChecklistProgress.isComplete(.number(.infinity), item: item))
        XCTAssertFalse(ChecklistProgress.isComplete(.number(.nan), item: item))
    }
}
