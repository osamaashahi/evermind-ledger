import Foundation
import XCTest
@testable import Evermind

final class ExpenseSuggestionTests: XCTestCase {
    private let format = AmountFormat(locale: Locale(identifier: "en_US"))
    private let usd = LedgerCurrency(code: "USD", scale: 2)

    private func suggest(_ text: String) -> [ChatEntry]? {
        ExpenseSuggestion.entries(for: ChatInput(text: text, format: format, currency: usd))
    }

    func testEnglishPurchaseFormsAndMultiwordItems() throws {
        for (text, item, amount) in [
            ("I paid 450 for lunch", "lunch", "450"),
            ("  i SPENT 1,500 on groceries.  ", "groceries", "1,500"),
            ("my tram ticket cost me 12", "tram ticket", "12"),
            ("The tram ticket cost me 12.", "tram ticket", "12"),
            ("I purchased a bus pass for 8.50.", "bus pass", "8.50"),
            ("I bought an iced latte for 4", "iced latte", "4"),
            ("I paid 18 for dog food", "dog food", "18")
        ] {
            let entries = try XCTUnwrap(suggest(text), text)
            XCTAssertEqual(entries.map(\.item), [item], text)
            XCTAssertEqual(entries.map(\.amount), [amount], text)
        }
    }

    func testEachAmountRequiresItsOwnClause() throws {
        let pair = try XCTUnwrap(suggest("Bought milk for 220 and bread for 150"))
        XCTAssertEqual(pair, [
            ChatEntry(item: "milk", amount: "220", itemRange: 7..<11, amountRange: 16..<19),
            ChatEntry(item: "bread", amount: "150", itemRange: 24..<29, amountRange: 34..<37)
        ])
        for text in ["Spent 340 on onions and 280 on carrots.",
                     "I paid 340 for onions and 280 for carrots.",
                     "I spent 340 on onions and I bought carrots for 280."] {
            let parts = try XCTUnwrap(suggest(text), text)
            XCTAssertEqual(parts.map(\.item), ["onions", "carrots"])
            XCTAssertEqual(parts.map(\.amount), ["340", "280"])
        }
    }

    func testMissingPriceStaysUnpriced() throws {
        let pair = try XCTUnwrap(suggest("Paid 200 for milk and bought bread too."))
        XCTAssertEqual(pair, [
            ChatEntry(item: "milk", amount: "200", itemRange: 13..<17, amountRange: 5..<8),
            ChatEntry(item: "bread", amount: nil, itemRange: 29..<34, amountRange: nil)
        ])
        let missing = try XCTUnwrap(suggest("Bought fresh bread"))
        XCTAssertEqual(missing, [ChatEntry(item: "fresh bread", amount: nil,
                                           itemRange: 7..<18, amountRange: nil)])
    }

    func testOriginalBytesForRepeatedPricesAndUnfamiliarNames() throws {
        let text = "  I bought Cafe\u{301}  noir for 18 and paid 18 for 白茶."
        let entries = try XCTUnwrap(suggest(text))
        XCTAssertEqual(entries.map(\.item), ["Cafe\u{301}  noir", "白茶"])
        XCTAssertEqual(entries.map(\.amount), ["18", "18"])
        let bytes = Array(text.utf8)
        XCTAssertEqual(Set(entries.compactMap(\.amountRange)).count, 2)
        for entry in entries {
            let amountRange = try XCTUnwrap(entry.amountRange)
            XCTAssertEqual(Array(bytes[entry.itemRange]), Array(entry.item.utf8))
            XCTAssertEqual(Array(bytes[amountRange]), Array("18".utf8))
        }
    }

    func testCapturedNumberFormatAndPrecision() throws {
        let french = AmountFormat(locale: Locale(identifier: "fr_FR"))
        let number = "1\(french.groupingSeparator)234\(french.decimalSeparator)50"
        let first = ChatInput(text: "I paid \(number) for bread.", format: french)
        let entry = try XCTUnwrap(ExpenseSuggestion.entries(for: first)?.first)
        XCTAssertEqual(entry.amount, number)
        XCTAssertEqual(try french.minorUnits(XCTUnwrap(entry.amount), currency: usd), 123450)
        let whole = LedgerCurrency(code: "JPY", scale: 0)
        XCTAssertNil(ExpenseSuggestion.entries(for: ChatInput(text: first.text, format: french, currency: whole)))
        XCTAssertNil(suggest(first.text))
        for price in ["-1", "+1", "0", "1,50", "1.201", "1, 500", "2/3", "4 EUR", "$5",
                      "92233720368547758.08"] {
            XCTAssertNil(suggest("Bought milk for 200 and bread for \(price)"), price)
        }
    }

    func testUncertainMessagesNeverPrefillAPartialPayment() {
        for text in [
            "", "  . ", "Tea 5", "Sam paid 60 for dinner", "We bought lunch for 12",
            "They quoted 45 for a repair.", "How much did I spend on coffee?",
            "I nearly paid 18 for dog food", "I never bought tea for 3", "Paid 4 for tea?",
            "Paid 4 for tea yesterday.", "I paid 4 for tea with Sam", "Bought tea for 5 each",
            "I bought two cartons for 30.", "I paid 5 for 2 coffees", "Paid about 5 for tea",
            "I bought twenty stamps for 12", "I paid 6 for tea\u{2028}bags",
            "Paid 4 for tea and Sam paid 2 for bread", "Paid 4 for tea and got a refund",
            "Bought milk and bread for 220", "Paid 200 for milk and bread", "I bought tea for",
            "Tea cost", "Tea cost me", "Spent on lunch", "I paid 4 for", "Bought milk and",
            "and bought milk", "Bought milk and and bought bread", "Bought milk\nfor 200",
            String(repeating: " ", count: VerifiedPurchase.maximumBytes) + "Paid 200 for milk."
        ] {
            XCTAssertNil(suggest(text), text)
        }
    }
}
