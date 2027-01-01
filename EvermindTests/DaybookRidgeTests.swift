import XCTest
@testable import Evermind

final class DaybookRidgeTests: XCTestCase {
    private let usd = LedgerCurrency(code: "USD", scale: 2)
    private let jpy = LedgerCurrency(code: "JPY", scale: 0)

    private func purchase(_ day: String, _ amount: Int64, in currency: LedgerCurrency? = nil) -> Purchase {
        Purchase(id: UUID(), lineID: UUID(), revision: 1, item: "Tea",
                 amountMinor: amount, currency: currency ?? usd, paidDay: day)
    }

    private func ridge(_ period: DaybookPeriod, _ selection: String, today: String = "2026-06-18",
                       firstWeekday: Int = 2, purchases: [Purchase] = [], pending: [PurchaseDraft] = []) -> DaybookRidge {
        let index = Daybook(LedgerSnapshot(currency: usd, purchases: purchases, pending: pending))
        let window = period.window(in: index, selected: selection, firstWeekday: firstWeekday)
        return DaybookRidge(period: period, index: index, window: window, selected: selection,
                            today: today, firstWeekday: firstWeekday)
    }

    func testDailyCentersHistoricalDatesAndStopsAtToday() {
        let old = ridge(.daily, "2024-03-01")
        XCTAssertEqual(old.points.map(\.key), ["2024-02-27", "2024-02-28", "2024-02-29", "2024-03-01",
                                              "2024-03-02", "2024-03-03", "2024-03-04"])
        XCTAssertEqual(old.active, 3)
        let recent = ridge(.daily, "2026-06-17")
        XCTAssertEqual(recent.active, 5)
        XCTAssertEqual(recent.points.first?.key, "2026-06-12")
        XCTAssertEqual(recent.points.last?.key, "2026-06-18")
        XCTAssertEqual(recent.points.map(\.selection), recent.points.map(\.day))
        XCTAssertEqual(recent.fractions, Array(repeating: 0, count: 7))
    }

    func testWeeklyUsesFourFullRangesAndCapsOnlyTheFocalDay() {
        let weeks = ridge(.weekly, "2026-06-18", purchases: [
            purchase("2026-05-24", 900), purchase("2026-05-25", 50), purchase("2026-05-31", 150),
            purchase("2026-06-01", 50), purchase("2026-06-18", 100)
        ])
        XCTAssertEqual(weeks.points.map(\.key), ["2026-05-25", "2026-06-01", "2026-06-08", "2026-06-15"])
        XCTAssertEqual(weeks.points.map(\.end), ["2026-05-31", "2026-06-07", "2026-06-14", "2026-06-21"])
        XCTAssertEqual(weeks.points.map(\.selection), ["2026-05-28", "2026-06-04", "2026-06-11", "2026-06-18"])
        XCTAssertEqual(weeks.points.map(\.day), ["2026-05-31", "2026-06-07", "2026-06-14", "2026-06-18"])
        XCTAssertEqual(weeks.fractions, [1, 0.25, 0, 0.5])
        XCTAssertEqual(weeks.active, 3)
    }

    func testWeeklyPreservesFirstWeekdayAcrossYearsAndClampsNavigation() {
        let weeks = ridge(.weekly, "2026-01-01", today: "2026-01-05", firstWeekday: 1)
        XCTAssertEqual(weeks.active, 2)
        XCTAssertEqual(weeks.points[2].key, "2025-12-28")
        XCTAssertEqual(weeks.points[2].end, "2026-01-03")
        XCTAssertEqual(weeks.points.last?.selection, "2026-01-05")
        XCTAssertEqual(weeks.points.last?.day, "2026-01-05")
    }

    func testMonthlySeparatesZeroPendingAndUnelapsedDays() {
        let draft = PurchaseDraft(id: UUID(), item: "Eggs", amount: "400", format: AmountFormat(), paidDay: "2024-02-02")
        let month = ridge(.monthly, "2024-02-03", today: "2024-02-04",
                          purchases: [purchase("2024-02-01", 125), purchase("2024-02-03", 250)], pending: [draft])
        XCTAssertEqual(month.active, 2)
        XCTAssertEqual(month.points.count, 29)
        XCTAssertEqual(month.points[1].group.pending, 1)
        XCTAssertEqual(Array(month.fractions.prefix(5)), [0.5, 0, 1, 0, nil])
        XCTAssertTrue(month.points.last?.future == true)
        XCTAssertEqual(month.points.last?.day, "2024-02-04")
    }

    func testYearlyUsesMonthEndsAndPreservesSelectedDayOnDrillDown() {
        let year = ridge(.yearly, "2024-02-13", today: "2024-03-05",
                         purchases: [purchase("2024-02-01", 150), purchase("2024-02-29", 250), purchase("2024-03-05", 200)])
        XCTAssertEqual(year.points.count, 12)
        XCTAssertEqual(year.active, 1)
        XCTAssertEqual(year.points[1].selection, "2024-02-13")
        XCTAssertEqual(year.points[1].day, "2024-02-29")
        XCTAssertEqual(year.points[2].day, "2024-03-05")
        XCTAssertEqual(year.points[2].selection, "2024-03-05")
        XCTAssertEqual(year.points.last?.end, "2024-12-31")
        XCTAssertEqual(Array(year.fractions.prefix(4)), [0, 1, 0.5, nil])
    }

    func testMixedAndOverflowingAmountsKeepDataButSuppressComparisons() {
        let day = "2026-06-18"
        for rows in [[purchase(day, 100), purchase("2026-06-17", 300, in: jpy)],
                     [purchase(day, 100), purchase(day, 300, in: jpy)],
                     [purchase(day, .max), purchase(day, 1)],
                     [purchase(day, .max), purchase("2026-06-17", 1)]] {
            let month = ridge(.monthly, day, purchases: rows)
            XCTAssertFalse(month.comparable)
            XCTAssertEqual(month.points.flatMap(\.group.entries).count, 2)
            XCTAssertEqual(month.fractions[17], 0)
            XCTAssertNil(month.fractions[18])
        }
    }
}
