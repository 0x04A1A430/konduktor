import XCTest
@testable import Core

final class NotificationPlannerTests: XCTestCase {

    private let t0 = Date(timeIntervalSince1970: 1_700_000_000)

    /// 25 остановок, у каждой прибытие и отправление (стоянка 5 минут).
    /// Итого 50 событий — типичный длинный маршрут.
    private func longRouteCandidates(stops: Int = 25) -> [NotificationCandidate] {
        var items: [NotificationCandidate] = []
        let uuid = "trip-00000000-0000-0000-0000-000000000001"
        for index in 0..<stops {
            let arrival = t0.addingTimeInterval(Double(index) * 30 * 60)
            let departure = arrival.addingTimeInterval(5 * 60)
            items.append(
                NotificationCandidate(id: "\(uuid)-\(index)-arr", fireDate: arrival)
            )
            items.append(
                NotificationCandidate(id: "\(uuid)-\(index)-dep", fireDate: departure)
            )
        }
        return items
    }

    // MARK: First batch

    func testFirstBatchIsTwelveNearestFutureEvents() {
        let candidates = longRouteCandidates()
        let now = t0.addingTimeInterval(-3600)

        let plan = NotificationPlanner.plan(candidates: candidates, now: now, cap: 12)

        XCTAssertEqual(plan.events.count, 12)
        XCTAssertFalse(plan.isComplete)
        // 50 событий, 12 в батче — первое, что сработает, и есть точка добора.
        XCTAssertEqual(plan.refreshAt, candidates[0].fireDate)

        let expected = candidates
            .sorted { $0.fireDate == $1.fireDate ? $0.id < $1.id : $0.fireDate < $1.fireDate }
            .prefix(12)
            .map(\.id)
        XCTAssertEqual(plan.events.map(\.id), Array(expected))
        XCTAssertEqual(plan.events.map(\.fireDate), plan.events.map(\.fireDate).sorted())
    }

    func testPastEventsAreDroppedFromBatch() {
        let candidates = longRouteCandidates()
        // Прошли 20 событий: первая остановка + 10 пар.
        let now = candidates[19].fireDate.addingTimeInterval(60)

        let plan = NotificationPlanner.plan(candidates: candidates, now: now, cap: 12)

        XCTAssertEqual(plan.events.count, 12)
        XCTAssertEqual(plan.events.first?.id, candidates[20].id)
        XCTAssertFalse(plan.events.contains { $0.fireDate <= now })
    }

    // MARK: Refill

    func testAdvancingPastFirstSixRefillsToCap() {
        let candidates = longRouteCandidates()
        let first = NotificationPlanner.plan(
            candidates: candidates,
            now: t0.addingTimeInterval(-3600),
            cap: 12
        )
        XCTAssertEqual(first.events.count, 12)

        // Время ушло за первые шесть баннеров батча.
        let now = first.events[5].fireDate.addingTimeInterval(60)
        let next = NotificationPlanner.plan(candidates: candidates, now: now, cap: 12)

        XCTAssertEqual(next.events.count, 12)
        XCTAssertFalse(next.isComplete)
        // Окно сдвинулось: начинается с седьмого события и заканчивается 18-м.
        XCTAssertEqual(next.events.first?.id, candidates[6].id)
        XCTAssertEqual(next.events.last?.id, candidates[17].id)
        XCTAssertEqual(next.refreshAt, candidates[6].fireDate)
        XCTAssertEqual(next.events.map(\.fireDate), next.events.map(\.fireDate).sorted())
        // Шесть уже отданных событий в новый батч не попадают.
        XCTAssertTrue(next.events.allSatisfy { $0.fireDate > now })
    }

    func testRefillStaysIdempotentAtTheSameMoment() {
        let candidates = longRouteCandidates()
        let now = t0.addingTimeInterval(-600)

        let first = NotificationPlanner.plan(candidates: candidates, now: now, cap: 12)
        let second = NotificationPlanner.plan(candidates: candidates, now: now, cap: 12)

        XCTAssertEqual(first, second)
        XCTAssertEqual(first.events.map(\.id), second.events.map(\.id))
    }

    // MARK: Completion

    func testFinishedTripProducesEmptyPlan() {
        let candidates = longRouteCandidates()
        let now = t0.addingTimeInterval(25 * 30 * 60 + 3600)

        let plan = NotificationPlanner.plan(candidates: candidates, now: now, cap: 12)

        XCTAssertTrue(plan.events.isEmpty)
        XCTAssertTrue(plan.isComplete)
        XCTAssertNil(plan.refreshAt)
        XCTAssertEqual(plan, .empty)
    }

    func testShortTripFitsOneBatchAndNeverRefreshes() {
        let candidates = longRouteCandidates(stops: 3) // 6 событий
        let now = t0.addingTimeInterval(-3600)

        let plan = NotificationPlanner.plan(candidates: candidates, now: now, cap: 12)

        XCTAssertEqual(plan.events.count, 6)
        XCTAssertTrue(plan.isComplete)
        XCTAssertNil(plan.refreshAt)
    }

    // MARK: Edge cases

    func testEventsInsideMinimumLeadAreNotScheduled() {
        let candidates = [
            NotificationCandidate(id: "b", fireDate: t0.addingTimeInterval(600)),
            NotificationCandidate(id: "a", fireDate: t0.addingTimeInterval(0.5)),
        ]

        let plan = NotificationPlanner.plan(
            candidates: candidates,
            now: t0,
            cap: 12,
            minimumLead: 1
        )

        XCTAssertEqual(plan.events.map(\.id), ["b"])
    }

    func testEqualFireDatesBreakTiesByID() {
        let candidates = [
            NotificationCandidate(id: "trip-x-2-arr", fireDate: t0),
            NotificationCandidate(id: "trip-x-1-arr", fireDate: t0),
        ]

        let plan = NotificationPlanner.plan(
            candidates: candidates,
            now: t0.addingTimeInterval(-60),
            cap: 12
        )

        XCTAssertEqual(plan.events.map(\.id), ["trip-x-1-arr", "trip-x-2-arr"])
    }

    func testRepeatedPlanDropsDuplicatesAndClockSkew() {
        let candidates = longRouteCandidates()
        let duplicated = candidates + candidates

        let plan = NotificationPlanner.plan(
            candidates: duplicated,
            now: t0.addingTimeInterval(-3600),
            cap: 12
        )

        XCTAssertEqual(plan.events.map(\.id), Array(plan.events.map(\.id).prefix(12)))
        XCTAssertEqual(Set(plan.events.map(\.id)).count, plan.events.count)
        XCTAssertEqual(
            NotificationPlanner.remaining(
                candidates: duplicated,
                plan: plan,
                now: t0.addingTimeInterval(-3600)
            ),
            38
        )
    }
}
