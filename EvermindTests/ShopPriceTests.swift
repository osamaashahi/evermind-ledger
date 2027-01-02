import Foundation
import XCTest
@testable import Evermind

final class ShopPriceTests: XCTestCase {
    private let pkr = LedgerCurrency(code: "PKR", scale: 2)
    private let day = "2027-01-01"

    private func row(_ revision: Int64, _ item: String, amount: Int64, quantity: String?,
                     shop: String?, variety: String?, currency: LedgerCurrency? = nil) -> Purchase {
        Purchase(id: UUID(), lineID: UUID(), revision: revision, item: item, amountMinor: amount,
                 currency: currency ?? pkr, paidDay: day, quantity: quantity, shop: shop, variety: variety)
    }

    func testPreviousPurchaseIsRelativeToTheOpenedEntry() {
        let earlier = row(1, "Milk", amount: 10000, quantity: "500 mL", shop: nil, variety: "Whole")
        let other = row(2, "Milk", amount: 31000, quantity: "1 L", shop: nil, variety: "Skim")
        let pack = row(3, "Milk", amount: 30000, quantity: "1 pack", shop: nil, variety: "Whole")
        let unknown = row(4, "Milk", amount: 32000, quantity: nil, shop: nil, variety: "Whole")
        let foreign = row(5, "Milk", amount: 400, quantity: "1 L", shop: nil, variety: "Whole",
                          currency: LedgerCurrency(code: "USD", scale: 2))
        let opened = row(6, "Milk", amount: 25000, quantity: "1 L", shop: "West", variety: "whole")
        let latest = row(7, "Milk", amount: 26000, quantity: "1 L", shop: nil, variety: "Whole")
        let snapshot = LedgerSnapshot(currency: pkr, purchases: [latest, opened, foreign, unknown, pack, other, earlier], pending: [])
        func previous(_ receipt: Purchase) -> Purchase? {
            let matches = LedgerPriceSeries.purchases(for: receipt, in: snapshot)
            return LedgerPriceSeries.previousPurchase(before: receipt, in: matches)
        }
        XCTAssertEqual(previous(opened), earlier)
        XCTAssertEqual(previous(latest), opened)
        XCTAssertEqual(previous(unknown), pack)
        XCTAssertNil(previous(earlier))
    }

    func testMilkUsesLatestPerShopAndComparesEquivalentQuantities() throws {
        let old = row(1, "Milk", amount: 15_000, quantity: "1 L", shop: "Corner Shop", variety: "Whole")
        let south = row(2, "Milk", amount: 12_500, quantity: "500 mL", shop: "South", variety: "whole")
        let corner = row(3, "milk", amount: 52_000, quantity: "2 L", shop: "CORNER   SHOP", variety: "Whole")
        let unnamed = row(4, "Milk", amount: 20_000, quantity: "1 L", shop: nil, variety: "Whole")
        let unmeasured = row(5, "Milk", amount: 65_000, quantity: nil, shop: "East", variety: "Whole")
        let snapshot = LedgerSnapshot(currency: pkr, purchases: [old, corner, south, unnamed, unmeasured], pending: [])
        let groups = LedgerPriceSeries.groups(in: snapshot, matching: "milk whole")
        XCTAssertEqual(groups.count, 1)
        let series = try XCTUnwrap(groups.first)
        XCTAssertEqual(series.records.map(\.purchase), [unnamed, corner, south, old])
        XCTAssertEqual(series.latestByShop.map(\.purchase), [south, corner])
        XCTAssertEqual(series.latestByShop.map(\.price.minorPerUnit), [25_000, 26_000])
        XCTAssertEqual(series.id, corner.priceSeriesKey)
        XCTAssertEqual(series.id, south.priceSeriesKey)
    }

    func testUnmeasuredReceiptsStayInPurchaseOrderAndNeverIncludeMeasuredPrices() {
        let old = row(1, "Milk", amount: 20_000, quantity: nil, shop: "North", variety: "Whole")
        let south = row(2, "Milk", amount: 25_000, quantity: nil, shop: "South", variety: "whole")
        let north = row(3, "milk", amount: 26_000, quantity: nil, shop: "NORTH", variety: "Whole")
        let measured = row(4, "Milk", amount: 18_000, quantity: "1 L", shop: "East", variety: "Whole")
        let other = [
            row(5, "Milk", amount: 28_000, quantity: nil, shop: nil, variety: "Whole"),
            row(6, "Milk", amount: 30_000, quantity: nil, shop: "North", variety: nil),
            row(7, "Milk", amount: 30_000, quantity: nil, shop: "North", variety: "Skim"),
            row(8, "Bread", amount: 30_000, quantity: nil, shop: "North", variety: "Whole"),
            row(9, "Milk", amount: 100, quantity: nil, shop: "South", variety: "Whole",
                currency: LedgerCurrency(code: "USD", scale: 2))
        ]
        let all = LedgerSnapshot(currency: pkr, purchases: other + [south, old, north, measured], pending: [])
        XCTAssertEqual(LedgerPriceSeries.latestUnmeasuredByShop(for: old, in: all), [north, south])
        XCTAssertTrue(LedgerPriceSeries.latestUnmeasuredByShop(for: measured, in: all).isEmpty)
        XCTAssertTrue(LedgerPriceSeries.latestUnmeasuredByShop(for: north, in: nil).isEmpty)
    }

    func testTrendSkipsDifferentAndUnknownVarietiesButTotalsIncludeEverything() {
        let first = row(7, "Eggs", amount: 1_800, quantity: "6 pcs", shop: "North", variety: "Free range")
        let unknown = row(6, "Eggs", amount: 1_200, quantity: "6 pcs", shop: "North", variety: nil)
        let regular = row(5, "Eggs", amount: 2_100, quantity: "1 dozen", shop: "South", variety: "Regular")
        let pack = row(4, "Eggs", amount: 1_200, quantity: "1 pack", shop: "South", variety: "Free range")
        let foreign = row(3, "Eggs", amount: 900, quantity: "6 pcs", shop: "West", variety: "Free range",
                          currency: LedgerCurrency(code: "USD", scale: 2))
        let prior = row(2, "Egg", amount: 3_600, quantity: "1 dozen", shop: "South", variety: "FREE   RANGE")
        let earlier = row(1, "Egg", amount: 2_500, quantity: "1 dozen", shop: "North", variety: nil)
        let purchases = [first, unknown, regular, pack, foreign, prior, earlier]
        let snapshot = LedgerSnapshot(currency: pkr, purchases: purchases, pending: [])
        XCTAssertEqual(LedgerPriceSeries.groups(in: snapshot).count, 5)
        XCTAssertEqual(LedgerPriceSeries.groups(in: snapshot, matching: "regular").first?.latest.purchase, regular)
        XCTAssertEqual(LedgerPriceSeries.groups(in: snapshot, matching: "egg free range").count, 3)
        let query = SpendingQuery(items: .named(["Eggs"]), metric: .unitPrice)
        XCTAssertEqual(query.contributions(purchases), [first, prior])
        XCTAssertEqual(query.contributions(Array(purchases.dropFirst())), [unknown, earlier])
        XCTAssertEqual(query.contributions([first, unknown, regular]), [first])
        XCTAssertEqual(SpendingQuery(items: .named(["Eggs"])).contributions(purchases), purchases)
        XCTAssertEqual(Daybook(snapshot).day(day).totals, [pkr: 12_400, foreign.currency: 900])
    }

    func testShopAndVarietyAreSearchableAfterEditing() throws {
        let current = row(3, "Milk", amount: 25_000, quantity: "1 L", shop: "South Market", variety: "Whole")
        var prior = current
        prior.shop = "East"
        var snapshot = LedgerSnapshot(currency: pkr, purchases: [current], pending: [], editHistory: [current.id: [prior]])
        XCTAssertTrue(Daybook.Entry.purchase(current).wasEdited(in: snapshot))
        let index = Daybook(snapshot)
        XCTAssertEqual(index.search("south    market")?.totals, [pkr: 25_000])
        XCTAssertEqual(index.search("Whole")?.totals, [pkr: 25_000])
        XCTAssertEqual(index.search("milk whole")?.totals, [pkr: 25_000])
        XCTAssertTrue(try XCTUnwrap(index.search("East")).days.isEmpty)
        XCTAssertFalse(try XCTUnwrap(index.search("South Market")).includesPartialMatches)
        XCTAssertTrue(try XCTUnwrap(index.search("South")).includesPartialMatches)
        prior.shop = current.shop
        prior.variety = nil
        snapshot.editHistory[current.id] = [prior]
        XCTAssertFalse(Daybook.Entry.purchase(current).wasEdited(in: snapshot))
    }
}
