import XCTest
@testable import Evermind

final class HeaderTests: XCTestCase {
    private let currency = LedgerCurrency(code: "EUR", scale: 2)
    private let day = "2026-04-12"

    private func purchase(_ minor: Int64, _ date: String, _ unit: LedgerCurrency) -> Purchase {
        Purchase(id: UUID(), lineID: UUID(), revision: 1, item: "Milk", amountMinor: minor,
                 currency: unit, paidDay: date)
    }

    func testHeaderExcludesOtherDaysAndPendingPrices() throws {
        let entries = [purchase(100, day, currency), purchase(250, day, currency),
                       purchase(810, "2026-04-11", currency)]
        let draft = PurchaseDraft(id: UUID(), item: "Tea", amount: "10", format: AmountFormat(), paidDay: day)
        let snapshot = LedgerSnapshot(currency: currency, purchases: entries, pending: [draft])
        XCTAssertEqual(try snapshot.totals(on: day), [currency: 350])
        XCTAssertEqual(try snapshot.totals(on: "2026-04-13"), [:])
    }

    func testHeaderSeparatesCurrenciesAndFailsOnOverflow() throws {
        let other = LedgerCurrency(code: "JPY", scale: 0)
        let entries = [purchase(1, day, currency), purchase(8, day, other)]
        let mixed = LedgerSnapshot(currency: currency, purchases: entries, pending: [])
        XCTAssertEqual(try mixed.totals(on: day), [currency: 1, other: 8])
        let tooLarge = LedgerSnapshot(currency: currency, purchases: entries + [purchase(.max, day, currency)], pending: [])
        XCTAssertThrowsError(try tooLarge.totals(on: day)) { XCTAssertEqual($0 as? SpendingError, .overflow) }
    }
}
