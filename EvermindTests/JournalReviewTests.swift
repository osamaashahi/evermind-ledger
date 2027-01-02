import XCTest
@testable import Evermind

final class JournalReviewTests: XCTestCase {
    private let pkr = LedgerCurrency(code: "PKR", scale: 2)
    private let usd = LedgerCurrency(code: "USD", scale: 2)

    private func paid(_ item: String, _ amount: Int64, _ day: String = "2026-12-18",
                      currency: LedgerCurrency? = nil, category: ExpenseCategory? = nil) -> Purchase {
        Purchase(id: UUID(), lineID: UUID(), revision: 1, item: item, amountMinor: amount,
                 currency: currency ?? pkr, paidDay: day, categoryOverride: category)
    }

    func testSharesKeepCurrencyAndManualCategoriesSeparate() throws {
        let entries = [paid("Bread", 210), paid("Eggs", 90), paid("Bread", 100, category: .dining),
                       paid("Bread", 500, currency: usd)]
        let day = Daybook.Day(id: "period", entries: entries.map(Daybook.Entry.purchase))
        let groups = try XCTUnwrap(JournalCategory.groups(in: day))
        XCTAssertEqual(groups.map(\.id.category), [.groceries, .dining, .groceries])
        XCTAssertEqual(groups.map(\.amount), [300, 100, 500])
        XCTAssertEqual(groups.map(\.share), ["75%", "25%", "100%"])
        XCTAssertEqual(groups.flatMap(\.purchases).count, entries.count)
        let overflow = Daybook.Day(id: "period", entries: [.purchase(paid("Bread", .max)), .purchase(entries[0])])
        XCTAssertNil(JournalCategory.groups(in: overflow))
    }

    func testOmittingOnePaymentReconcilesTotalsCategoriesAndPaceWithoutEditingLedger() throws {
        let repair = paid("Repair", 6800, "2026-12-12", category: .household)
        let snapshot = LedgerSnapshot(currency: pkr, purchases: [
            paid("Bread", 33150, "2026-11-02"), paid("Bread", 25000, "2026-11-20"),
            paid("Bread", 32720), repair, paid("Taxi", 150000, currency: usd)
        ], pending: [])
        let date = "2026-12-18"
        let original = try SpendingTrends(snapshot: snapshot, today: date, currency: pkr)
        XCTAssertEqual(original.delta, 6370)
        XCTAssertEqual(original.reviewPurchase?.id, repair.id)
        XCTAssertEqual(original.pace.count, 18)
        XCTAssertEqual(original.pace[10].current, 0)
        XCTAssertEqual(original.pace[11].current, 6800)
        XCTAssertEqual(original.pace.last?.previous, 33150)
        let reduced = try SpendingTrends(snapshot: snapshot, today: date, currency: pkr, excluding: repair.id)
        XCTAssertEqual(reduced.delta, -430)
        XCTAssertEqual(reduced.pace.last?.current, 32720)
        XCTAssertEqual(reduced.changes.count, 1)
        XCTAssertEqual(reduced.current.purchases.count, 1)
        XCTAssertEqual(snapshot.purchases.count, 5)
        XCTAssertEqual(original.selected.paid, 39520)
        XCTAssertTrue(try SpendingTrends(snapshot: snapshot, today: date, currency: pkr, month: 4).pace.isEmpty)
    }

    func testNoSpeculativeInsightForRepeatsOrMissingBaseline() throws {
        for before in [[], [paid("Bread", 100, "2026-11-03")]] {
            let rows = before + [paid("Bread", 5000), paid("Eggs", 20)]
            let snapshot = LedgerSnapshot(currency: pkr, purchases: rows, pending: [])
            let report = try SpendingTrends(snapshot: snapshot, today: "2026-12-18", currency: pkr)
            XCTAssertNil(report.reviewPurchase)
            if before.isEmpty { XCTAssertTrue(report.pace.isEmpty) }
        }
    }

    func testMonthLinksAndOutlierGeometry() throws {
        let today = "2027-01-02"
        XCTAssertEqual(SpendingTrends.monthIndex(for: "2026-12-10", today: today), 4)
        XCTAssertEqual(SpendingTrends.monthIndex(for: "2026-08-01", today: today), 0)
        XCTAssertNil(SpendingTrends.monthIndex(for: "2026-07-31", today: today))
        let profile = AlpineProfile(fractions: [0, 1, 6675.0 / 94900.0], width: 390)
        let small = try XCTUnwrap(profile.samples[2])
        XCTAssertEqual(AlpineProfile.baseline - small.y, 14.85, accuracy: 0.05)
    }
}
