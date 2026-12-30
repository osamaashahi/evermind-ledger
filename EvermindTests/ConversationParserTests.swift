import Foundation
import XCTest
@testable import Evermind

final class ConversationParserTests: XCTestCase {
    private let day = "2024-02-29"
    private let usd = LedgerCurrency(code: "USD", scale: 2)

    private func input(_ text: String, locale: String = "en_US", currency: LedgerCurrency? = nil) -> ChatInput {
        ChatInput(text: text, day: day, format: AmountFormat(locale: Locale(identifier: locale)), currency: currency)
    }

    private func entries(_ message: ChatInput, known: Set<String> = [],
                         file: StaticString = #filePath, line: UInt = #line) throws -> [ChatEntry] {
        guard case .entries(let result) = ConversationParser.parse(message, known: known) else {
            XCTFail("Expected shorthand for \(message.text)", file: file, line: line)
            return []
        }
        let bytes = Array(message.text.utf8)
        var end = 0
        for part in result {
            XCTAssertGreaterThanOrEqual(part.itemRange.lowerBound, end, file: file, line: line)
            XCTAssertEqual(Array(bytes[part.itemRange]), Array(part.item.utf8), file: file, line: line)
            end = part.itemRange.upperBound
            if let price = part.amount {
                let range = try XCTUnwrap(part.amountRange, file: file, line: line)
                XCTAssertGreaterThanOrEqual(range.lowerBound, end, file: file, line: line)
                XCTAssertEqual(Array(bytes[range]), Array(price.utf8), file: file, line: line)
                end = range.upperBound
            } else {
                XCTAssertNil(part.amountRange, file: file, line: line)
            }
        }
        return result
    }

    func testNewLiteralLabelsAndIndependentRepeatedEvidence() throws {
        for label in ["Atta", "Matcha", "Quinoa", "Cafe\u{301}", "白茶", "Água"] {
            let parts = try entries(input("  \(label)  1400 "))
            XCTAssertEqual(parts.map(\.item), [label])
            XCTAssertEqual(parts.map(\.amount), ["1400"])
        }
        let list = try entries(input("  Cafe\u{301} 200,   Tea 200, Tea 200, Bread ?  ", currency: usd))
        XCTAssertEqual(list.map(\.item), ["Cafe\u{301}", "Tea", "Tea", "Bread"])
        XCTAssertEqual(list.map(\.amount), ["200", "200", "200", nil])
        XCTAssertEqual(Set(list.compactMap(\.amountRange)).count, 3)
    }

    func testNewMultiwordLabelNeedsExplicitReviewBeforeReuse() throws {
        let capture = input("  Milk powder 500  ", currency: usd)
        XCTAssertEqual(ConversationParser.parse(capture), .review)
        let suggestion = try XCTUnwrap(ConversationParser.suggestedEntry(capture))
        XCTAssertEqual(suggestion.item, "Milk powder")
        XCTAssertEqual(suggestion.amount, "500")
        XCTAssertNil(ConversationParser.suggestedEntry(input("Milk powder 500, Tea 150")))
        let later = input("MILK   POWDER 400, Milk 220", currency: usd)
        XCTAssertEqual(ConversationParser.parse(later), .review)
        let list = try entries(later, known: [ItemName.key(suggestion.item)])
        XCTAssertEqual(list.map(\.item), ["MILK   POWDER", "Milk"])
        XCTAssertEqual(list.map(\.amount), ["400", "220"])
    }

    func testIntentAndSyntaxChecksApplyToKnownNamesToo() {
        for text in ["Salary 500", "Cashback 100", "Wages 200", "Bonus 900"] {
            XCTAssertEqual(ConversationParser.parse(input(text)), .review)
        }
        for text in ["Budget 500", "Saw milk for 220", "Rent due 300", "Refund 80", "Quote 240",
                     "Milk 220/kg", "Tea 2 for 100", "Milk 220, might spend 500 on fuel",
                     "Milk 220, Bread", "Milk 220,", ",Milk 220", "Milk ? ?", "Tea 2?"] {
            let key = ItemName.key(String(text.prefix(while: { !$0.isNumber })))
            XCTAssertEqual(ConversationParser.parse(input(text), known: [key]), .review, text)
            XCTAssertNil(ConversationParser.suggestedEntry(input(text)), text)
        }
    }

    func testSeparatorFollowsTheEntireNumberOrQuestionMark() throws {
        for separator in [",", ", ", ",   "] {
            let message = input("Milk 1,500\(separator)Tea 150", currency: usd)
            let parts = try entries(message)
            XCTAssertEqual(parts.map(\.amount), ["1,500", "150"])
            let total = try parts.reduce(Int64(0)) { sum, part in
                try sum + message.format.minorUnits(XCTUnwrap(part.amount), currency: usd)
            }
            XCTAssertEqual(total, 165_000)
        }
        let mixed = try entries(input("Milk 1,500.25, Bread ?,Tea 2", currency: usd))
        XCTAssertEqual(mixed.map(\.amount), ["1,500.25", nil, "2"])
    }

    func testWholeInvalidListStaysInReview() {
        let invalid = ["1,50", "1, 500", "1,,500", "1,50,000", "1,500.999", "1,", "-1", "0",
                       "92233720368547758.08", "500.10.25", "0.000", "23USD"]
        for price in invalid {
            for text in ["Milk \(price)", "Tea 150, Milk \(price)"] {
                XCTAssertEqual(ConversationParser.parse(input(text, currency: usd)), .review, text)
            }
        }
        XCTAssertEqual(ConversationParser.parse(input("Tea 150, Milk 1,50")), .review)
    }

    func testNumberFormatAndCurrencyAreIndependent() throws {
        let german = input("Milk 1,50, Tea 2", locale: "de_DE", currency: usd)
        let prices = try entries(german).map { try german.format.minorUnits(XCTUnwrap($0.amount), currency: usd) }
        XCTAssertEqual(prices, [150, 200])
        let indian = input("Milk 1,50,000", locale: "en_IN", currency: usd)
        let item = try XCTUnwrap(entries(indian).first)
        XCTAssertEqual(try indian.format.minorUnits(XCTUnwrap(item.amount), currency: usd), 15_000_000)
        let french = AmountFormat(locale: Locale(identifier: "fr_FR"))
        let price = "1\(french.groupingSeparator)500\(french.decimalSeparator)25"
        let parts = try entries(input("Milk \(price),Tea 5", locale: "fr_FR", currency: usd))
        XCTAssertEqual(parts.map(\.amount), [price, "5"])
    }

    func testExplicitCodeIsAHintAndConflictRequiresReview() throws {
        let first = input("Milk 200 USD, Bread ?")
        XCTAssertEqual(ConversationParser.suggestedCurrency(first), usd)
        XCTAssertEqual(try entries(first).map(\.amount), ["200", nil])
        XCTAssertEqual(try entries(input("Tea 150 USD", currency: usd)).first?.amount, "150")
        for text in ["Milk 200 EUR", "Milk 200 USD, Tea 15 EUR", "Milk $200", "Milk 200 XYZ"] {
            let message = input(text, currency: usd)
            XCTAssertEqual(ConversationParser.parse(message), .review, text)
            XCTAssertNil(ConversationParser.suggestedCurrency(message), text)
        }
        for text in ["USD 220", "Milk EUR 220", "Milk 220, EUR 200"] {
            XCTAssertEqual(ConversationParser.parse(input(text), known: ["milk eur"]), .review, text)
        }
        XCTAssertNil(ConversationParser.suggestedCurrency(input("Bob 50")))
        XCTAssertEqual(try entries(input("Bob 50")).first?.item, "Bob")
    }

    func testFixedQuestionDatesAndExactNamedLists() {
        let today = SpendingQuery(items: .all, from: day, until: "2024-03-01")
        for text in ["/today", "How much did I spend today?", "how much did i pay today"] {
            XCTAssertEqual(ConversationParser.parse(input(text)), .query(today), text)
        }
        let pair = SpendingQuery(items: .named(["milk", "bread"]))
        for text in ["/spent milk, bread", "How much did I spend on milk and bread?",
                     "How much did I pay for milk and bread together?"] {
            XCTAssertEqual(ConversationParser.parse(input(text)), .query(pair), text)
        }
        XCTAssertEqual(ConversationParser.parse(input("/spent Milk powder, Mint, mint")),
                       .query(SpendingQuery(items: .named(["Milk powder", "Mint"]))))
        XCTAssertEqual(ConversationParser.parse(input("How much did I spend on onions and carrots today?")),
                       .query(SpendingQuery(items: .named(["onions", "carrots"]), from: day, until: "2024-03-01")))
    }

    func testYesterdayQuestionsUseThePreviousCalendarDay() throws {
        for (day, previous) in [("2024-03-01", "2024-02-29"), ("2026-01-01", "2025-12-31"),
                                ("2026-03-09", "2026-03-08"), ("2026-11-02", "2026-11-01")] {
            let yesterday = SpendingQuery(items: .all, from: previous, until: day)
            for text in ["how much did i pay yesterday", "How much did I spend yesterday?",
                         "  HOW much  did I PAY YESTERDAY ? ", "/yesterday"] {
                XCTAssertEqual(ConversationParser.parse(ChatInput(text: text, day: day)), .query(yesterday), text)
            }
            // Opening current spending from a saved answer must keep the same day.
            let filter = try XCTUnwrap(SpendingFilter(question: yesterday))
            XCTAssertEqual(filter.first, previous)
            XCTAssertEqual(filter.last, previous)
            XCTAssertEqual(try filter.query(), yesterday)
        }
        for day in ["2026-02-29", "0001-01-01"] {
            XCTAssertEqual(ConversationParser.parse(ChatInput(text: "How much did I pay yesterday?", day: day)), .review)
        }
    }

    func testNamedYesterdayQuestionsPreserveTheWholeSelection() {
        let items = SpendingQuery(items: .named(["Milk powder", "bread"]), from: "2024-02-28", until: day)
        for text in ["How much did I pay for Milk powder and bread yesterday?",
                     "How much did I spend yesterday on Milk powder and bread?",
                     "How much did I pay yesterday for Milk powder and bread together?",
                     "How much did I spend on Milk powder and bread together yesterday."] {
            XCTAssertEqual(ConversationParser.parse(input(text)), .query(items), text)
        }
    }

    func testMalformedQuestionsNeverBecomeAllOrPostPurchases() {
        for text in ["/spent", "/spent ,", "/spent ,Milk", "/spent Tea,", "/spent Tea,,Bread",
                     "/spent Milk 200", "/today Tea", "/yesterday Tea", "/unknown", "How much did I spend on?",
                     "How much did I pay for yesterday?", "How much did I spend yesterday on?",
                     "How much did I spend on tea today and milk yesterday?", "How much did I pay yesterday today?",
                     "How much did I spend on milk and?", "Did I pay 220 for milk?"] {
            XCTAssertEqual(ConversationParser.parse(input(text)), .review, text)
        }
    }

    func testBareNumbersAndProseAreNeverDirectPurchases() {
        XCTAssertEqual(ConversationParser.parse(input("100")), .number)
        XCTAssertEqual(ConversationParser.parse(input("1,500.25")), .number)
        for text in ["Paid 200 for milk and bought bread too.", "Spent 340 on onions.",
                     "I paid 200 for milk.", "Bought milk for 200."] {
            XCTAssertEqual(ConversationParser.parse(input(text)), .interpret, text)
        }
    }
}
