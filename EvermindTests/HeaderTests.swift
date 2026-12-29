import XCTest
@testable import Evermind

final class HeaderTests: XCTestCase {
    private let currency = LedgerCurrency(code: "EUR", scale: 2)
    private let day = "2026-04-12"

    private func purchase(_ minor: Int64, _ date: String, _ unit: LedgerCurrency) -> Purchase {
        Purchase(id: UUID(), lineID: UUID(), revision: 1, item: "Milk", amountMinor: minor,
                 currency: unit, paidDay: date)
    }

    func testHeaderExcludesOtherDaysAndPendingPrices() {
        let entries = [purchase(100, day, currency), purchase(250, day, currency),
                       purchase(810, "2026-04-11", currency)]
        let draft = PurchaseDraft(id: UUID(), item: "Tea", amount: "10", format: AmountFormat(), paidDay: day)
        let snapshot = LedgerSnapshot(currency: currency, purchases: entries, pending: [draft])
        XCTAssertEqual(snapshot.spending(on: day), 350)
        XCTAssertEqual(snapshot.spending(on: "2026-04-13"), 0)
    }

    func testHeaderNeverShowsAFalseTotal() {
        let normal = purchase(1, day, currency)
        for incompatible in [purchase(.max, day, currency),
                             purchase(8, day, LedgerCurrency(code: "JPY", scale: 0))] {
            let snapshot = LedgerSnapshot(currency: currency, purchases: [normal, incompatible], pending: [])
            XCTAssertNil(snapshot.spending(on: day))
        }
    }
}
