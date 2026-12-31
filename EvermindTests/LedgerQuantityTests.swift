import Foundation
import XCTest
@testable import Evermind

final class LedgerQuantityTests: XCTestCase {
    private let usd = LedgerCurrency(code: "USD", scale: 2)
    private let english = Locale(identifier: "en_US")

    private func price(_ amount: Int64, _ text: String, _ currency: LedgerCurrency? = nil) throws -> LedgerUnitPrice {
        try XCTUnwrap(LedgerQuantity.parse(text)?.unitPrice(amountMinor: amount, currency: currency ?? usd))
    }

    private func row(_ revision: Int64, _ item: String, _ quantity: String?,
                     currency: LedgerCurrency? = nil, id: UUID = UUID()) -> Purchase {
        Purchase(id: id, lineID: UUID(), revision: revision, item: item,
                 amountMinor: 150, currency: currency ?? usd, paidDay: "2026-06-12", quantity: quantity)
    }

    func testQuantitiesAreCanonicalAndSurviveNumberFormatChanges() throws {
        let examples = [
            "2L": "2 L", "1.50 litres": "1.5 L", "12.3 mL": "12.3 mL",
            "10 milliliters": "10 mL", "500 grams": "500 g", "2KG": "2 kg",
            "2 dozen": "2 dozen", "12 pieces": "12 pcs", "1 PACK": "1 pack",
            "000.000001 kg": "0.000001 kg", "999999999.999999g": "999999999.999999 g"
        ]
        for (raw, canonical) in examples {
            let quantity = try XCTUnwrap(LedgerQuantity.parse(raw))
            XCTAssertEqual(quantity.label, canonical)
            XCTAssertEqual(LedgerQuantity.parse(canonical), quantity)
        }
        XCTAssertEqual(LedgerQuantity.parse("1,5 L", decimalSeparator: ",")?.label, "1.5 L")
        XCTAssertEqual(LedgerQuantity.parse("١٫٥ L", decimalSeparator: "٫")?.label, "1.5 L")
        XCTAssertNil(LedgerQuantity.parse("1.5 L", decimalSeparator: ","))
        for invalid in ["", "0g", "-1 L", "+1 L", "1L2", "2", "2 dog", "1 000g", "1,000g",
                        "1.0.5 g", "1. g", ".5 L", "²kg", "NaN kg", "1\ng", "1e2 L",
                        "0.0000001 kg", "1000000000 L", "1 pack of 3", "1x5 mL"] {
            XCTAssertNil(LedgerQuantity.parse(invalid), invalid)
        }
    }

    func testUnitPriceAndComparisonUseRecordedSizeAndCurrency() throws {
        let milk = try price(41000, "2 L")
        let offer = try price(30000, "1500 mL")
        XCTAssertEqual(milk.per, "L")
        XCTAssertEqual(milk.minorPerUnit, 20500)
        XCTAssertEqual(offer.difference(from: milk), -500)
        XCTAssertEqual(try price(180000, "500 g").minorPerUnit, 360000)
        XCTAssertEqual(try price(120, "1 dozen").difference(from: price(10, "1 pc")), 0)
        XCTAssertEqual(try price(30, "3 pack").per, "pack")
        XCTAssertNil(try price(30, "3 pack").difference(from: price(30, "3 pcs")))
        XCTAssertNil(try price(41000, "2 kg").difference(from: milk))
        XCTAssertNil(try price(41000, "2 L", .init(code: "EUR", scale: 2)).difference(from: milk))
        XCTAssertNil(try price(41000, "2 L", .init(code: "USD", scale: 3)).difference(from: milk))
        XCTAssertNil(LedgerQuantity.parse("1 g")?.unitPrice(amountMinor: 0, currency: usd))
    }

    func testDisplayRoundingDoesNotChangeVerdict() throws {
        let first = try price(1, "3 L")
        let second = try price(1, "4 L")
        XCTAssertEqual(first.formatted(first.minorPerUnit, locale: english), "<0.01")
        XCTAssertLessThan(try XCTUnwrap(second.difference(from: first)), 0)
        XCTAssertEqual(try price(100, "3 kg").difference(from: price(200, "6000 g")), 0)
        XCTAssertEqual(first.formatted(Decimal(string: "2.5")!, locale: english), "0.02")
        XCTAssertEqual(first.formatted(Decimal(string: "3.5")!, locale: english), "0.04")
        let yen = try price(450, "500 g", .init(code: "JPY", scale: 0))
        XCTAssertEqual(yen.formatted(yen.minorPerUnit, locale: english), "900")
        let dinar = try price(11, "2 pack", .init(code: "KWD", scale: 3))
        XCTAssertEqual(dinar.formatted(dinar.minorPerUnit, locale: english), "0.006")
    }

    func testRatesCanExceedInt64AndDifferencesRemainExactAboveDoublePrecision() throws {
        let rate = try price(.max, "0.000001 mL")
        XCTAssertEqual(rate.minorPerUnit, Decimal(Int64.max) * 1_000_000_000)
        let maximum = try price(.max, "999999999.999999 dozen")
        let pennyLess = try price(.max - 1, "999999999.999999 dozen")
        XCTAssertGreaterThan(try XCTUnwrap(maximum.difference(from: pennyLess)), 0)
        let draft = PurchaseDraft(id: UUID(), item: "Flour", amount: "1,25",
                                  format: AmountFormat(locale: Locale(identifier: "de_DE")),
                                  paidDay: "2026-06-12", quantity: "250 g")
        XCTAssertEqual(draft.unitPrice(in: usd)?.minorPerUnit, 500)
    }

    func testPriceBookKeepsMeasurementAndCurrencySeparateAndPreservesPurchaseOrder() throws {
        let older = row(1, "Egg", "1 dozen")
        let edited = row(7, "Egg", "2 dozen", id: older.id)
        let newer = row(2, " Eggs ", "6 pcs")
        let packs = row(3, "Eggs", "2 pack")
        let foreign = row(4, "Egg", "6 pcs", currency: .init(code: "JPY", scale: 0))
        let ledger = LedgerSnapshot(
            currency: usd, purchases: [edited, row(6, "Bread", nil), row(5, "Milk", "2 L"), foreign, packs, newer],
            pending: [], editHistory: [older.id: [older]]
        )
        let all = LedgerPriceSeries.groups(in: ledger)
        XCTAssertEqual(all.map(\.latest.purchase.item), ["Milk", "Egg", "Eggs", " Eggs "])
        let eggs = LedgerPriceSeries.groups(in: ledger, matching: " EGGS ")
        XCTAssertEqual(eggs.count, 3)
        XCTAssertEqual(eggs.last?.records.map(\.purchase.revision), [2, 7])
        XCTAssertTrue(LedgerPriceSeries.groups(in: ledger, matching: "bread").isEmpty)
    }
}
