import Foundation
import XCTest
@testable import Core

/// Дни курсирования: `dy` (человеческая строка) и `dm` (`MMDD`-числа) в
/// шаблоне расписания плюс проверка «ходит ли поезд в этот день».
///
/// Отсутствие данных — это «неизвестно» (`nil`/пустой набор), а не «не ходит»:
/// старые `schedules.json` без `dy`/`dm` должны декодироваться как раньше.
final class RunningDaysTests: XCTestCase {

    private func decode(_ object: String) throws -> ScheduleTemplate {
        let data = Data("[\(object)]".utf8)
        return try XCTUnwrap(try ScheduleCatalog.decodeTemplates(from: data).first)
    }

    // MARK: - Decoding

    func testTemplateWithDaysDecodes() throws {
        let template = try decode("""
        {"n":"047Ж","r":"Балаково — Москва","d":0,"z":"Europe/Saratov",
         "dy":"28, 30 мая, 1 июня","dm":[528,530,601],"dw":[4,7],
         "s":[{"n":"Балаково","d":0}]}
        """)

        XCTAssertEqual(template.daysText, "28, 30 мая, 1 июня")
        XCTAssertEqual(template.runningDays, [528, 530, 601])
        XCTAssertEqual(template.weekdays, [4, 7])
    }

    func testTemplateWithoutDaysStaysBackwardCompatible() throws {
        let template = try decode("""
        {"n":"016А","r":"Саратов — Москва","d":0,"z":"Europe/Saratov",
         "s":[{"n":"Саратов-1","d":0}]}
        """)

        XCTAssertNil(template.daysText)
        XCTAssertTrue(template.runningDays.isEmpty)
        XCTAssertTrue(template.weekdays.isEmpty)
    }

    func testEncodeRoundTripKeepsDays() throws {
        let original = try decode("""
        {"n":"047Ж","r":"Балаково — Москва","d":0,"z":"Europe/Saratov",
         "dy":"28, 30 мая","dm":[528,530],"dw":[4,7],
         "s":[{"n":"Балаково","d":0}]}
        """)

        let data = Data("[".utf8) + (try JSONEncoder().encode(original)) + Data("]".utf8)
        let restored = try XCTUnwrap(try ScheduleCatalog.decodeTemplates(from: data).first)
        XCTAssertEqual(restored, original)
        XCTAssertEqual(restored.daysText, "28, 30 мая")
        XCTAssertEqual(restored.runningDays, [528, 530])
        XCTAssertEqual(restored.weekdays, [4, 7])
    }

    // MARK: - runsOn

    private func template(
        days: Set<Int> = [],
        weekdays: Set<Int> = []
    ) -> ScheduleTemplate {
        let hasAny = !days.isEmpty || !weekdays.isEmpty
        return ScheduleTemplate(
            trainNumber: "047Ж",
            routeName: "Балаково — Москва",
            stops: [ScheduleStop(name: "Балаково", timeZoneID: "Europe/Saratov", departureOffset: 0)],
            daysText: hasAny ? "28, 30 мая; чт, вс" : nil,
            runningDays: days,
            weekdays: weekdays
        )
    }

    func testRunsOnTrueAndFalse() {
        let subject = template(days: [528, 530])
        XCTAssertEqual(ScheduleCatalog.runsOn(subject, month: 5, day: 28), true)
        XCTAssertEqual(ScheduleCatalog.runsOn(subject, month: 5, day: 30), true)
        XCTAssertEqual(ScheduleCatalog.runsOn(subject, month: 5, day: 29), false)
        XCTAssertEqual(ScheduleCatalog.runsOn(subject, month: 6, day: 1), false)
    }

    func testRunsOnWeekdayOnly() {
        let subject = template(weekdays: [4, 7])
        XCTAssertEqual(ScheduleCatalog.runsOn(subject, weekday: 4, month: 5, day: 28), true)
        XCTAssertEqual(ScheduleCatalog.runsOn(subject, weekday: 7, month: 6, day: 1), true)
        XCTAssertEqual(ScheduleCatalog.runsOn(subject, weekday: 1, month: 5, day: 28), false)
        XCTAssertNil(ScheduleCatalog.runsOn(subject, weekday: 0, month: 5, day: 28))
        XCTAssertNil(ScheduleCatalog.runsOn(subject, weekday: 8, month: 5, day: 28))
    }

    func testRunsOnCombinesDatesAndWeekdays() {
        let subject = template(days: [528], weekdays: [4])
        // Explicit date.
        XCTAssertEqual(ScheduleCatalog.runsOn(subject, weekday: 1, month: 5, day: 28), true)
        // Recurring Thursday outside the explicit list.
        XCTAssertEqual(ScheduleCatalog.runsOn(subject, weekday: 4, month: 6, day: 4), true)
        // Neither the date nor the weekday.
        XCTAssertEqual(ScheduleCatalog.runsOn(subject, weekday: 1, month: 6, day: 4), false)
    }

    func testRunsOnNilWithoutDaysData() {
        let subject = template()
        XCTAssertNil(ScheduleCatalog.runsOn(subject, month: 5, day: 28))
        XCTAssertNil(ScheduleCatalog.runsOn(subject, weekday: 4, month: 5, day: 28))
        XCTAssertNil(ScheduleCatalog.runsOn(subject, month: 13, day: 1))
        XCTAssertNil(ScheduleCatalog.runsOn(subject, month: 5, day: 32))
    }

    /// Unknown train number → unknown answer, not `false`.
    func testRunsOnNilForUnknownNumber() {
        XCTAssertNil(ScheduleCatalog.runsOn("999999", month: 5, day: 28))
        XCTAssertNil(ScheduleCatalog.runsOn("999999", weekday: 4, month: 5, day: 28))
    }
}
