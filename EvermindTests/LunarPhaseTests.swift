import XCTest
@testable import Evermind

final class LunarPhaseTests: XCTestCase {
    func testReferenceDatesForDialAndRidge() {
        // Noon UTC on dates bracketing the May–June 2026 lunation.
        let samples: [(String, String, Double)] = [
            ("2026-05-23", "First quarter", 0.50),
            ("2026-05-31", "Full moon", 1.00),
            ("2026-06-08", "Last quarter", 0.49),
            ("2026-06-15", "New moon", 0.00),
            ("2026-06-18", "Waxing crescent", 0.16)
        ]
        for (day, name, fraction) in samples {
            let phase = LunarPhase(day: day, zone: .gmt)
            XCTAssertEqual(phase.name, name, day)
            XCTAssertEqual(phase.fraction, fraction, accuracy: 0.01, day)
        }
        XCTAssertTrue(LunarPhase(day: "2026-05-23", zone: .gmt).waxing)
        XCTAssertFalse(LunarPhase(day: "2026-06-08", zone: .gmt).waxing)
    }

    func testLocalNoonMovesThePhaseButNotTheDayOfYear() throws {
        let east = try XCTUnwrap(TimeZone(secondsFromGMT: 5 * 3600))
        let west = try XCTUnwrap(TimeZone(secondsFromGMT: -7 * 3600))
        let early = LunarPhase(day: "2026-06-18", zone: east)
        let late = LunarPhase(day: "2026-06-18", zone: west)
        XCTAssertEqual(early.percent, 14)
        XCTAssertGreaterThan(late.fraction, early.fraction)
        XCTAssertEqual(early.solarTurn, late.solarTurn)
    }

    func testSolarHandAccountsForLeapYearsAndWrapsAtNewYear() {
        let leapDay = LunarPhase(day: "2024-02-29", zone: .gmt)
        XCTAssertEqual(leapDay.yearDay, 60)
        XCTAssertEqual(leapDay.yearLength, 366)
        XCTAssertEqual(leapDay.solarTurn, 59.0 / 366)
        XCTAssertEqual(LunarPhase(day: "2025-12-31", zone: .gmt).solarTurn, 364.0 / 365)
        XCTAssertEqual(LunarPhase(day: "2026-01-01", zone: .gmt).solarTurn, 0)
    }

    func testPreEpochDatesStayWithinDiskAndRing() {
        for day in ["1900-02-28", "1969-07-20", "1999-12-31", "2000-01-01"] {
            let phase = LunarPhase(day: day, zone: .gmt)
            XCTAssertTrue((0..<1).contains(phase.lunation))
            XCTAssertTrue((0...1).contains(phase.fraction))
            XCTAssertFalse(phase.name.isEmpty)
        }
    }
}
