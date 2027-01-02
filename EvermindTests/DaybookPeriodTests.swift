import XCTest
@testable import Evermind

final class DaybookPeriodTests: XCTestCase {
    private let empty = Daybook(LedgerSnapshot(currency: nil, purchases: [], pending: []))

    func testSundialScrubPreviewsRelativeStepsAndFollowsTheArc() {
        let panel = CGRect(x: 20, y: 100, width: 350, height: 220)
        var scrub = SundialScrub(.weekly)
        let dial = CGPoint(x: 280, y: 180)
        XCTAssertEqual(scrub.update(translation: 3, location: dial, panel: panel), .weekly)
        XCTAssertFalse(scrub.moved)
        XCTAssertEqual(scrub.update(translation: 32, location: dial, panel: panel), .monthly)
        XCTAssertTrue(scrub.moved)
        XCTAssertEqual(scrub.update(translation: 100, location: dial, panel: panel), .yearly)
        XCTAssertEqual(scrub.update(translation: -100, location: dial, panel: panel), .daily)
        for (i, period) in DaybookPeriod.allCases.enumerated() {
            let location = CGPoint(x: 130, y: 127 + 55 * i)
            XCTAssertEqual(scrub.update(translation: 0, location: location, panel: panel), period)
        }
    }

    func testSundialScrubDoesNotFlutterAtPeriodBoundaries() {
        let panel = CGRect(x: 20, y: 100, width: 350, height: 220)
        var scrub = SundialScrub(.daily)
        func drag(_ distance: CGFloat) -> DaybookPeriod {
            scrub.update(translation: distance, location: CGPoint(x: 280, y: 180 + distance), panel: panel)
        }
        XCTAssertEqual(drag(16), .daily)
        XCTAssertEqual(drag(19), .weekly)
        XCTAssertEqual(drag(13), .weekly)
        XCTAssertEqual(drag(10), .daily)
        XCTAssertEqual(drag(97), .yearly)
        XCTAssertEqual(drag(-97), .daily)

        func point(_ y: CGFloat) -> DaybookPeriod {
            scrub.update(translation: 0, location: CGPoint(x: 100, y: y), panel: panel)
        }
        XCTAssertEqual(point(211), .monthly)
        XCTAssertEqual(point(208), .monthly)
        XCTAssertEqual(point(206), .weekly)
        XCTAssertEqual(point(212), .weekly)
        XCTAssertEqual(point(214), .monthly)
        XCTAssertEqual(point(500), .yearly)
        XCTAssertEqual(point(0), .daily)
    }

    func testTotalOpensOnlyTheDisplayedCalendarPeriod() throws {
        let today = "2027-01-02"
        func scope(_ period: DaybookPeriod, _ selected: String, start: Int = 2) -> Daybook.Scope {
            period.window(in: empty, selected: selected, firstWeekday: start).expenseScope(today: today)
        }
        XCTAssertEqual(scope(.daily, today).filter.period, .day)
        let yesterday = scope(.daily, "2027-01-01")
        XCTAssertEqual(yesterday.filter.period, .range)
        XCTAssertEqual(try yesterday.filter.query(), SpendingQuery(items: .all, from: "2027-01-01", until: today))
        for (period, first, until) in [
            (scope(.daily, today), today, "2027-01-03"),
            (scope(.weekly, today), "2026-12-28", "2027-01-04"),
            (scope(.weekly, "2026-12-30", start: 1), "2026-12-27", "2027-01-03"),
            (scope(.weekly, today, start: 1), "2026-12-27", "2027-01-03"),
            (scope(.weekly, "2026-12-18"), "2026-12-14", "2026-12-21"),
            (scope(.monthly, "2024-02-19"), "2024-02-01", "2024-03-01"),
            (scope(.monthly, today), "2027-01-01", "2027-01-03"),
            (scope(.yearly, "2026-06-18"), "2026-01-01", "2027-01-01"),
            (scope(.yearly, today), "2027-01-01", "2027-01-03")
        ] {
            XCTAssertTrue(period.text.isEmpty)
            XCTAssertEqual(try period.filter.query(), SpendingQuery(items: .all, from: first, until: until))
        }
    }

    func testPeriodCycleAndNavigation() {
        var period = DaybookPeriod.daily
        for expected in [DaybookPeriod.weekly, .monthly, .yearly, .daily] {
            period = period.next
            XCTAssertEqual(period, expected)
        }
        XCTAssertEqual(DaybookPeriod.monthly.move("2024-03-31", by: -1, today: "2024-03-31"), "2024-02-29")
        XCTAssertEqual(DaybookPeriod.yearly.move("2024-02-29", by: -1, today: "2024-02-29"), "2023-02-28")
        XCTAssertEqual(DaybookPeriod.weekly.move("2025-12-28", by: 1, today: "2026-01-02"), "2026-01-02")
        XCTAssertNil(DaybookPeriod.daily.move("2026-01-02", by: 1, today: "2026-01-02"))
    }

    func testNextPeriodStopsAtTheCurrentPeriodEvenIfItsFirstDayIsInThePast() {
        let today = "2026-06-18"
        XCTAssertNil(DaybookPeriod.monthly.adjacent(to: "2026-06-03", forward: true, today: today))
        XCTAssertNil(DaybookPeriod.yearly.adjacent(to: "2026-03-01", forward: true, today: today))
        XCTAssertEqual(DaybookPeriod.monthly.adjacent(to: "2026-05-31", forward: true, today: today), today)
        let week = DaybookPeriod.weekly.window(in: empty, selected: today)
        XCTAssertNil(DaybookPeriod.weekly.adjacent(to: week.first, forward: true, today: today))
    }

    func testWeekArrowsAcrossNewYearRespectTheRegionalWeekBoundary() {
        let sunday = "2025-12-28", friday = "2026-01-02"
        XCTAssertNil(DaybookPeriod.weekly.adjacent(to: sunday, forward: true, today: friday, firstWeekday: 1))
        XCTAssertEqual(DaybookPeriod.weekly.adjacent(to: sunday, forward: true, today: friday, firstWeekday: 2), friday)
        XCTAssertEqual(DaybookPeriod.weekly.adjacent(to: sunday, forward: false, today: friday, firstWeekday: 1),
                       "2025-12-21")
    }

    func testCalendarWeekAcrossNewYearUsesLocalFirstWeekday() {
        let monday = DaybookPeriod.weekly.window(in: empty, selected: "2026-01-01", firstWeekday: 2)
        XCTAssertEqual(monday.first, "2025-12-29")
        XCTAssertEqual(monday.last, "2026-01-04")
        XCTAssertEqual(monday.keys.count, 7)
        let sunday = DaybookPeriod.weekly.window(in: empty, selected: "2026-01-01", firstWeekday: 1)
        XCTAssertEqual(sunday.first, "2025-12-28")
        XCTAssertEqual(sunday.last, "2026-01-03")
    }

    func testLeapMonthAndAnnualBreakdownSeparateCurrenciesAndPendingPrices() throws {
        let usd = try XCTUnwrap(LedgerCurrency.lookup("USD"))
        let jpy = try XCTUnwrap(LedgerCurrency.lookup("JPY"))
        func payment(_ date: String, _ currency: LedgerCurrency) -> Purchase {
            Purchase(id: UUID(), lineID: UUID(), revision: 1, item: "Tea",
                     amountMinor: 125, currency: currency, paidDay: date)
        }
        let draft = PurchaseDraft(id: UUID(), item: "Eggs", amount: "400", format: AmountFormat(), paidDay: "2024-02-21")
        let rows = [payment("2023-12-31", usd), payment("2024-01-01", usd), payment("2024-02-29", usd),
                    payment("2024-02-29", jpy), payment("2024-12-31", jpy), payment("2025-01-01", jpy)]
        let book = Daybook(LedgerSnapshot(currency: usd, purchases: rows, pending: [draft]))
        let month = DaybookPeriod.monthly.window(in: book, selected: "2024-02-29", firstWeekday: 2)
        XCTAssertEqual(month.keys.count, 29)
        XCTAssertEqual(month.leading, 3)
        XCTAssertEqual(month.summary.totals, [usd: 125, jpy: 125])
        XCTAssertEqual(month.summary.pending, 1)
        XCTAssertEqual(month.sections.map(\.id), ["2024-02-29", "2024-02-21"])
        let year = DaybookPeriod.yearly.window(in: book, selected: "2024-02-29")
        XCTAssertEqual(year.keys.count, 12)
        XCTAssertEqual(year.summary.totals, [usd: 250, jpy: 250])
        XCTAssertEqual(year.sections.map(\.id), ["2024-12-01", "2024-02-01", "2024-01-01"])
        XCTAssertEqual(year.sections[1].totals, month.summary.totals)
        XCTAssertEqual(year.sections[1].pending, 1)
    }
}
