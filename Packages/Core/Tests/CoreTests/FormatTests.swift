import XCTest
@testable import Core

final class FormatTests: XCTestCase {

    func testCountdownWithHours() {
        XCTAssertEqual(TripFormat.countdown(4360), "1:12:40")
        XCTAssertEqual(TripFormat.countdown(4330), "1:12:10")
        XCTAssertEqual(TripFormat.countdown(3600), "1:00:00")
        XCTAssertEqual(TripFormat.countdown(3661), "1:01:01")
    }

    func testCountdownMinutesAndSeconds() {
        XCTAssertEqual(TripFormat.countdown(2467), "41:07")
        XCTAssertEqual(TripFormat.countdown(59), "0:59")
        XCTAssertEqual(TripFormat.countdown(60), "1:00")
    }

    func testCountdownZeroAndNegative() {
        XCTAssertEqual(TripFormat.countdown(0), "0:00")
        XCTAssertEqual(TripFormat.countdown(-5), "0:00")
        XCTAssertEqual(TripFormat.countdown(-4330), "0:00")
    }

    func testSignedMinutes() {
        XCTAssertEqual(TripFormat.signedMinutes(12), "+12 мин")
        XCTAssertEqual(TripFormat.signedMinutes(-3), "−3 мин") // U+2212, не дефис
        XCTAssertEqual(TripFormat.signedMinutes(0), "По графику")
    }

    func testClockAndShortDateInRussian() {
        let moscow = TimeZone(identifier: "Europe/Moscow")!

        // 2026-12-03 11:32Z == 14:32 MSK
        let december = Fx.d(1_796_297_520)
        XCTAssertEqual(TripFormat.clock(december, in: moscow), "14:32")
        XCTAssertEqual(TripFormat.shortDate(december, in: moscow), "3 дек")

        // 2027-01-15 09:00Z == 12:00 MSK
        let january = Fx.d(1_800_003_600)
        XCTAssertEqual(TripFormat.shortDate(january, in: moscow), "15 янв")
    }
}
