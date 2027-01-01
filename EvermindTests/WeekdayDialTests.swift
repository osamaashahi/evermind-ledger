import XCTest
@testable import Evermind

final class WeekdayDialTests: XCTestCase {
    private let step = WeekdayDial.step
    private let today = "2024-03-01"

    func testLiveCivilDaysAndNoDoubleStepOnRelease() {
        var dial = WeekdayDial()
        dial.begin(selected: today, today: today)
        XCTAssertNil(dial.scrub(translation: -step + 1, today: today))
        XCTAssertEqual(dial.scrub(translation: -step, today: today), "2024-02-29")
        XCTAssertNil(dial.scrub(translation: -step - 1, today: today))
        XCTAssertEqual(dial.scrub(translation: -step * 4, today: today), "2024-02-26")
        XCTAssertNil(dial.scrub(translation: -step * 4, today: today))
        XCTAssertEqual(dial.scrub(translation: -step * 3, today: today), "2024-02-27")
    }

    func testSelectionStaysAtEdgeWhenTheWeekRollsAndNextGestureStartsFresh() {
        var dial = WeekdayDial()
        dial.begin(selected: today, today: today)
        XCTAssertEqual(dial.scrub(translation: -step * 6, today: today), "2024-02-24")
        XCTAssertEqual(dial.days(selected: "2024-02-24", today: today).first, "2024-02-24")
        XCTAssertEqual(dial.scrub(translation: -step * 7, today: today), "2024-02-23")
        let earlier = dial.days(selected: "2024-02-23", today: today)
        XCTAssertEqual(earlier.count, 7)
        XCTAssertEqual(earlier.first, "2024-02-23")
        XCTAssertEqual(earlier.last, "2024-02-29")
        dial.begin(selected: "2024-02-23", today: today)
        XCTAssertEqual(dial.scrub(translation: step, today: today), "2024-02-24")
        XCTAssertEqual(dial.days(selected: "2024-02-24", today: today), earlier)
        XCTAssertEqual(dial.days(selected: today, today: today).last, today)
    }

    func testTodayStopsTicksAndNoExcessTravelBeforeReversing() {
        var dial = WeekdayDial()
        dial.begin(selected: "2024-02-28", today: today)
        XCTAssertEqual(dial.scrub(translation: step * 9, today: today), today)
        XCTAssertNil(dial.scrub(translation: step * 10, today: today))
        XCTAssertEqual(dial.scrub(translation: step * 9, today: today), "2024-02-29")
        XCTAssertEqual(dial.scrub(translation: step * 10, today: today), today)
    }

    func testCalendarAndLandscapeSelectionResetTheDialAcrossYears() {
        var dial = WeekdayDial()
        dial.begin(selected: today, today: today)
        XCTAssertEqual(dial.scrub(translation: -step, today: today), "2024-02-29")
        XCTAssertEqual(dial.days(selected: "2024-01-01", today: today).last, "2024-01-01")
        dial.begin(selected: "2024-01-01", today: today)
        XCTAssertEqual(dial.scrub(translation: -step, today: today), "2023-12-31")
        XCTAssertEqual(dial.scrub(translation: step, today: today), "2024-01-02")
        XCTAssertEqual(dial.days(selected: "2024-01-02", today: today).last, "2024-01-02")
    }
}
