import Foundation
import XCTest
@testable import Evermind

final class SpendingTrendsTests: XCTestCase {
    private let pkr = LedgerCurrency(code: "PKR", scale: 2)
    private let usd = LedgerCurrency(code: "USD", scale: 2)
    private let electricity = TrendScope.item(.utilities, "Electricity", nil)
    private let milk = TrendScope.item(.groceries, "Milk", nil)

    private func paid(_ item: String, _ day: String, _ minor: Int64, _ quantity: String? = nil,
                      currency: LedgerCurrency? = nil, category: ExpenseCategory? = nil,
                      variety: String? = nil) -> Purchase {
        Purchase(id: UUID(), lineID: UUID(), revision: 1, item: item, amountMinor: minor, currency: currency ?? pkr,
                 paidDay: day, quantity: quantity, categoryOverride: category, variety: variety)
    }

    private func trends(_ rows: [Purchase], scope: TrendScope = .all, month: Int = 5,
                        today: String = "2027-07-12") throws -> SpendingTrends {
        let snapshot = LedgerSnapshot(currency: pkr, purchases: rows, pending: [])
        return try SpendingTrends(snapshot: snapshot, today: today, currency: pkr, scope: scope, periodIndex: month)
    }

    func testWeeklyTrendsKeepFullWeekLabelsAndMatchWeekdaysAcrossNewYear() throws {
        let snapshot = LedgerSnapshot(currency: pkr, purchases: [
            paid("Milk", "2026-12-21", 110), paid("Milk", "2026-12-26", 990),
            paid("Milk", "2026-12-28", 125), paid("Rice", "2027-01-01", 50),
            paid("Rice", "2027-01-02", 900)
        ], pending: [])
        let report = try SpendingTrends(snapshot: snapshot, today: "2027-01-01", currency: pkr,
                                        interval: .weekly, firstWeekday: 2)
        XCTAssertEqual(report.selected.start, "2026-12-28")
        XCTAssertEqual(report.selected.last, "2027-01-03")
        XCTAssertEqual(report.current.paid, 175)
        XCTAssertEqual(report.previous.end, "2026-12-25")
        XCTAssertEqual(report.delta, 65)
        XCTAssertEqual(report.pace.map(\.current), [125, 125, 125, 125, 175])
        XCTAssertEqual(report.pace.last?.previous, 110)
        let closed = try SpendingTrends(snapshot: snapshot, today: "2027-01-01", currency: pkr,
                                        periodIndex: 4, interval: .weekly, firstWeekday: 1)
        XCTAssertEqual(closed.current.start, "2026-12-20")
        XCTAssertEqual(closed.current.paid, 1100)
        XCTAssertTrue(closed.pace.isEmpty)
    }

    func testYearlyPaceComparesCalendarMonthsAcrossLeapYear() throws {
        let snapshot = LedgerSnapshot(currency: pkr, purchases: [
            paid("Milk", "2027-01-04", 100), paid("Milk", "2027-02-28", 100),
            paid("Milk", "2027-03-05", 300), paid("Milk", "2027-03-06", 900),
            paid("Milk", "2028-02-29", 220), paid("Milk", "2028-03-05", 350)
        ], pending: [])
        let report = try SpendingTrends(snapshot: snapshot, today: "2028-03-05", currency: pkr,
                                        interval: .yearly)
        XCTAssertEqual(report.current.start, "2028-01-01")
        XCTAssertEqual(report.previous.end, "2027-03-05")
        XCTAssertEqual(report.pace.map(\.day), ["2028-01-31", "2028-02-29", "2028-03-05"])
        XCTAssertEqual(report.pace.map(\.current), [0, 220, 570])
        XCTAssertEqual(report.pace.map(\.previous), [100, 200, 500])
        XCTAssertEqual(report.delta, 70)
        XCTAssertEqual(report.changes.first?.delta, 70)
        let leap = try SpendingTrends(snapshot: snapshot, today: "2028-02-29", currency: pkr, interval: .yearly)
        XCTAssertEqual(leap.previous.end, "2027-02-28")
        XCTAssertEqual(leap.current.end, "2028-02-28")
        XCTAssertEqual(leap.selected.paid, 220)
        XCTAssertNil(leap.delta)
    }

    func testAllSpendingIncludesWholeBaselineWhilePaceUsesMatchingDates() throws {
        let snapshot = LedgerSnapshot(currency: pkr, purchases: [
            paid("Milk", "2027-01-02", 200), paid("Taxi", "2027-01-01", 100, category: .transport),
            paid("Rice", "2026-12-01", 125), paid("Milk", "2026-12-30", 900),
            paid("Milk", "2026-01-01", 150), paid("Taxi", "2026-01-31", 700, category: .transport),
            paid("Milk", "2026-01-02", 500, currency: usd)
        ], pending: [])
        let overview = try SpendingTrends(snapshot: snapshot, today: "2027-01-02", currency: pkr, fullBaseline: true)
        XCTAssertEqual(overview.current.paid, 300)
        XCTAssertEqual(overview.previous.paid, 1025)
        XCTAssertEqual(overview.pace.last?.previous, 125)
        let choices = try overview.comparisonOptions(in: snapshot, year: 2026)
        XCTAssertEqual(choices.first?.paid, 1025)
        XCTAssertEqual(choices.last?.paid, 850)
        let custom = try SpendingTrends(snapshot: snapshot, today: "2027-01-02", currency: pkr,
                                        comparisonStart: "2026-01-01", fullBaseline: true)
        XCTAssertEqual(custom.previous.paid, 850)
        XCTAssertEqual(custom.pace.last?.current, 300)
        XCTAssertEqual(custom.pace.last?.previous, 150)
        for row in custom.changes {
            let category = try SpendingTrends(snapshot: snapshot, today: "2027-01-02", currency: pkr,
                                              scope: row.scope, comparisonStart: custom.previous.start)
            XCTAssertEqual(category.previous.paid, row.previous.paid)
            XCTAssertEqual(category.current.paid, row.current.paid)
        }
        XCTAssertThrowsError(try SpendingTrends(snapshot: snapshot, today: "2027-01-02", currency: pkr,
                                                comparisonStart: "2027-01-01"))
    }

    func testAllSpendingKeepsLeapDayAndCustomWeekTotalsSeparateFromPace() throws {
        let snapshot = LedgerSnapshot(currency: pkr, purchases: [
            paid("Milk", "2028-02-29", 210), paid("Rice", "2028-02-28", 80),
            paid("Milk", "2027-02-28", 120), paid("Milk", "2027-03-01", 200),
            paid("Milk", "2026-12-28", 55), paid("Milk", "2027-01-03", 100)
        ], pending: [])
        let year = try SpendingTrends(snapshot: snapshot, today: "2028-02-29", currency: pkr,
                                      interval: .yearly, fullBaseline: true)
        XCTAssertEqual(year.current.paid, 290)
        XCTAssertEqual(year.previous.paid, 420)
        XCTAssertEqual(year.pace.last?.day, "2028-02-28")
        XCTAssertEqual(year.pace.last?.current, 80)
        XCTAssertEqual(year.pace.last?.previous, 220)
        let week = try SpendingTrends(snapshot: snapshot, today: "2028-02-29", currency: pkr,
                                      interval: .weekly, firstWeekday: 2, comparisonStart: "2026-12-28")
        XCTAssertEqual(week.previous.paid, 155)
        XCTAssertEqual(week.pace.last?.previous, 55)
        XCTAssertEqual(week.pace.last?.current, 290)
    }

    func testCategoryUsesFullComparisonAndKeepsSelectedMonthThroughToday() throws {
        let snapshot = LedgerSnapshot(currency: pkr, purchases: [
            paid("Milk", "2027-01-02", 200), paid("Milk", "2027-01-03", 900),
            paid("Milk", "2026-12-31", 700), paid("Tea", "2026-12-08", 600, category: .groceries),
            paid("Milk", "2026-01-31", 500, "1 L"), paid("Milk", "2026-01-23", 100, currency: usd),
            paid("Milk", "2026-01-10", 100, category: .other)
        ], pending: [])
        let report = try SpendingTrends(snapshot: snapshot, today: "2027-01-02", currency: pkr, scope: .category(.groceries))
        XCTAssertEqual(report.current.paid, 200)
        XCTAssertEqual(report.previous.end, "2026-12-31")
        XCTAssertEqual(report.previous.paid, 1300)
        XCTAssertEqual(report.changes.map(\.previous.paid), [700, 600])
        XCTAssertNil(report.changes.last?.current.paid)
        XCTAssertTrue(report.pace.isEmpty)
        let options = try report.comparisonOptions(in: snapshot, year: 2026)
        XCTAssertEqual(options.count, 12)
        XCTAssertEqual(options.first?.paid, 1300)
        XCTAssertEqual(options.last?.paid, 500)
        for scope in [TrendScope.category(.groceries), milk] {
            let custom = try SpendingTrends(snapshot: snapshot, today: "2027-01-02", currency: pkr,
                                            scope: scope, comparisonStart: "2026-01-01")
            XCTAssertEqual(custom.previous.paid, 500)
            XCTAssertEqual(custom.current.paid, 200)
            XCTAssertEqual(custom.previous.end, "2026-01-31")
        }
        for invalid in ["2026-12-02", "2027-01-01", "2028-01-01", "bad"] {
            XCTAssertThrowsError(try SpendingTrends(snapshot: snapshot, today: "2027-01-02", currency: pkr,
                                                    scope: .category(.groceries), comparisonStart: invalid))
        }
    }

    func testCategoryWeeksAcrossYearsAndLeapYearComparison() throws {
        let snapshot = LedgerSnapshot(currency: pkr, purchases: [
            paid("Milk", "2027-01-03", 120), paid("Milk", "2027-01-04", 90),
            paid("Milk", "2027-12-31", 40), paid("Milk", "2028-02-29", 220)
        ], pending: [])
        let week = try SpendingTrends(snapshot: snapshot, today: "2027-01-05", currency: pkr,
                                      scope: .category(.groceries), interval: .weekly, firstWeekday: 2)
        XCTAssertEqual(week.previous.start, "2026-12-28")
        XCTAssertEqual(week.previous.end, "2027-01-03")
        XCTAssertEqual(week.previous.paid, 120)
        let options = try week.comparisonOptions(in: snapshot, year: 2027, firstWeekday: 2)
        XCTAssertEqual(options.map(\.paid), [120])
        let prior = try week.comparisonOptions(in: snapshot, year: 2026, firstWeekday: 2)
        XCTAssertEqual(prior.first?.end, "2026-12-27")
        let year = try SpendingTrends(snapshot: snapshot, today: "2028-02-29", currency: pkr,
                                      scope: .category(.groceries), interval: .yearly)
        XCTAssertEqual(year.current.paid, 220)
        XCTAssertEqual(year.previous.paid, 250)
        XCTAssertEqual(year.previous.end, "2027-12-31")
        XCTAssertEqual(try year.comparisonOptions(in: snapshot, year: 2027).first?.paid, 250)
    }

    func testSixBarsUsePaymentDatesAndMatchedDaysWithSeparateFullMonthBaseline() throws {
        let rows = [paid("Tea", "2027-01-23", 100), paid("Tea", "2027-02-28", 200),
                    paid("Tea", "2027-06-12", 300), paid("Tea", "2027-06-13", 400),
                    paid("Tea", "2027-07-12", 500), paid("Tea", "2027-07-13", 800)]
        let report = try trends(rows)
        XCTAssertEqual(report.periods.map(\.start), ["2027-02-01", "2027-03-01", "2027-04-01",
                                                   "2027-05-01", "2027-06-01", "2027-07-01"])
        XCTAssertEqual(report.periods.map(\.paid), [200, nil, nil, nil, 700, 500])
        XCTAssertTrue(report.selected.isPartial)
        XCTAssertEqual(report.current.purchases, [rows[4]])
        XCTAssertEqual(report.previous.end, "2027-06-12")
        XCTAssertEqual(report.previous.purchases, [rows[2]])
        XCTAssertEqual(report.delta, 200)
        let first = try trends(rows, month: 0)
        XCTAssertFalse(first.current.isPartial)
        XCTAssertEqual(first.previous.start, "2027-01-01")
        XCTAssertEqual(first.current.end, "2027-02-28")
        XCTAssertEqual(first.delta, 100)
    }

    func testShorterLeapMonthLimitsComparisonWithoutHidingPaidAmount() throws {
        let report = try trends([paid("Tea", "2028-02-29", 100), paid("Tea", "2028-03-29", 300),
                                 paid("Tea", "2028-03-30", 500)], today: "2028-03-30")
        XCTAssertEqual(report.periods.first?.start, "2027-10-01")
        XCTAssertEqual(report.selected.paid, 800)
        XCTAssertEqual(report.current.paid, 300)
        XCTAssertEqual(report.current.end, "2028-03-29")
        XCTAssertEqual(report.previous.end, "2028-02-29")
        XCTAssertEqual(report.delta, 200)
    }

    func testElectricityChangesUseUsageAndEffectiveCostAndDoNotClaimMissingBillAsSavings() throws {
        let may = paid("Electricity", "2027-05-18", 45_000, "45 kWh")
        let june = paid("Electricity", "2027-06-18", 100_000, "100 kWh")
        let paidBills = try trends([may, june], scope: electricity, month: 4)
        XCTAssertEqual(paidBills.delta, 55_000)
        XCTAssertEqual(paidBills.unit, "kWh")
        XCTAssertEqual(paidBills.current.rate, 1_000)
        XCTAssertEqual(paidBills.current.quantity, 100)
        XCTAssertEqual(paidBills.previous.quantity, 45)
        XCTAssertEqual(paidBills.breakdown?.usage, 55_000)
        XCTAssertEqual(paidBills.breakdown?.cost, 0)
        let missing = try trends([may, june], scope: electricity)
        XCTAssertNil(missing.selected.paid)
        XCTAssertNil(missing.delta)
        XCTAssertNil(missing.breakdown)
        XCTAssertEqual(missing.previous.purchases, [june])
        let july = paid("Electricity", "2027-07-02", 45_000, "45 kWh")
        let earlierPayment = try trends([june, july], scope: electricity)
        XCTAssertEqual(earlierPayment.delta, -55_000)
        XCTAssertEqual(earlierPayment.breakdown?.usage, -55_000)
    }

    func testSymmetricSplitAndRoundingAlwaysReconcileToConfirmedPayments() throws {
        let rows = [paid("Electricity", "2027-06-10", 45_000, "45 kWh"),
                    paid("Electricity", "2027-07-10", 120_000, "100 kWh")]
        let report = try trends(rows, scope: electricity)
        XCTAssertEqual(report.delta, 75_000)
        XCTAssertEqual(report.breakdown?.usage, 60_500)
        XCTAssertEqual(report.breakdown?.cost, 14_500)
        let fractions = try trends([paid("Milk", "2027-06-04", 300, "7 L"),
                                    paid("Milk", "2027-07-04", 200, "3 L")], scope: milk)
        let parts = try XCTUnwrap(fractions.breakdown)
        XCTAssertEqual(parts.usage, -219)
        XCTAssertEqual(parts.cost, 119)
        XCTAssertEqual(parts.usage + parts.cost, fractions.delta)
    }

    func testMissingQuantitiesAndMultipleBillsHaveNoUsageExplanation() throws {
        let earlier = paid("Electricity", "2027-06-18", 45_000, "45 kWh")
        let later = paid("Electricity", "2027-07-08", 100_000, "100 kWh")
        for rows in [[earlier, paid("Electricity", "2027-07-09", 100_000, "100 pcs")],
                     [earlier, paid("Electricity", "2027-07-09", 100_000)],
                     [earlier, later, paid("Electricity", "2027-07-10", 1_000, "1 kWh")]] {
            let report = try trends(rows, scope: electricity)
            XCTAssertNil(report.breakdown)
            XCTAssertNil(report.current.rate)
            XCTAssertNil(report.current.quantity)
            XCTAssertNotNil(report.delta)
        }
    }

    func testNormalizedQuantityAndWeightedRateIsolateCurrencyCategoryAndVariety() throws {
        let whole = TrendScope.item(.groceries, "Milk", "Whole")
        let rows = [paid("Milk", "2027-06-01", 25_000, "1 L", variety: "Whole"),
                    paid("MILK", "2027-07-01", 12_000, "500 mL", variety: "whole"),
                    paid("Milk", "2027-07-02", 40_000, "1.5 L", variety: "Whole"),
                    paid("Milk", "2027-07-01", 22_000, "1 L", variety: "Skim"),
                    paid("Milk", "2027-07-01", 300, "1 L", currency: usd, variety: "Whole"),
                    paid("Milk", "2027-07-01", 200, "1 L", category: .other, variety: "Whole")]
        let item = try trends(rows, scope: whole)
        XCTAssertEqual(item.current.purchases, Array(rows[1...2]))
        XCTAssertEqual(item.current.quantity, 2)
        XCTAssertEqual(item.current.rate, 26_000)
        XCTAssertEqual(item.breakdown?.usage, 25_500)
        XCTAssertEqual(item.breakdown?.cost, 1_500)
        let grocery = try trends(rows, scope: .category(.groceries))
        XCTAssertEqual(grocery.selected.paid, 74_000)
        XCTAssertEqual(grocery.changes.count, 2)
        let snapshot = LedgerSnapshot(currency: pkr, purchases: rows, pending: [])
        XCTAssertEqual(SpendingTrends.currencies(in: snapshot), [pkr, usd])
        XCTAssertEqual(SpendingTrends.scopes(in: snapshot, currency: usd).count, 3)
        let matched = SpendingTrends.scopes(in: snapshot, currency: pkr).filter { $0.id == whole.id }
        XCTAssertEqual(matched.count, 1)
        let mixed = try trends([paid("Milk", "2027-06-02", 200, "2 pcs"),
                                paid("Milk", "2027-07-02", 300, "1 L")], scope: milk)
        XCTAssertNil(mixed.breakdown)
        XCTAssertNil(mixed.unit)
    }

    func testChangesUseMagnitudeAndSkipInactiveRowsAndNonmatchingPending() throws {
        let rows = [paid("Milk", "2027-06-01", 300, "1 L"), paid("Milk", "2027-07-02", 450, "1 L"),
                    paid("Petrol", "2027-06-01", 800), paid("Petrol", "2027-07-01", 300),
                    paid("Electricity", "2027-04-01", 400), paid("Rent", "2027-07-02", 500)]
        let input = ChatInput(text: "Milk", day: "2027-06-28", currency: pkr)
        let part = ChatPart(id: UUID(), messageID: input.id, item: "Milk", evidence: nil,
                            operationID: nil, replyText: nil, discarded: false, paidDay: "2027-07-01")
        let message = ChatMessage(input: input, currency: pkr, state: .posted, attempt: nil, query: nil, parts: [part])
        let snapshot = LedgerSnapshot(currency: pkr, purchases: rows, pending: [], messages: [message])
        let report = try SpendingTrends(snapshot: snapshot, today: "2027-07-12", currency: pkr)
        XCTAssertEqual(report.changes.map(\.scope), [.category(.car), .category(.groceries), .category(.household)])
        XCTAssertEqual(report.changes.map(\.delta), [-500, 150, nil])
        XCTAssertEqual(report.current.pending, 1)
        XCTAssertEqual(report.previous.pending, 0)
        XCTAssertEqual(report.current.paid, 1_250)
        let item = try SpendingTrends(snapshot: snapshot, today: "2027-07-12", currency: pkr, scope: milk)
        XCTAssertNil(item.breakdown)
        let other = try SpendingTrends(snapshot: snapshot, today: "2027-07-12", currency: usd)
        XCTAssertEqual(other.current.pending, 0)
        XCTAssertNil(other.current.paid)
    }

    func testInvalidRangesAndOverflowCannotProduceMisleadingAmounts() throws {
        XCTAssertThrowsError(try trends([], month: 6))
        XCTAssertThrowsError(try trends([], today: "2027-02-29"))
        XCTAssertThrowsError(try trends([paid("Milk", "2027-07-01", .max), paid("Eggs", "2027-07-02", 1)])) {
            XCTAssertEqual($0 as? SpendingError, .overflow)
        }
    }
}
