import Foundation
import XCTest
@testable import Evermind

final class JournalLanguageRegressionTests: XCTestCase {
    private let usd = LedgerCurrency(code: "USD", scale: 2)
    private let day = "2026-06-18"

    private func input(_ text: String, first: Bool = false) -> ChatInput {
        ChatInput(text: text, day: day, format: AmountFormat(locale: Locale(identifier: "en_US")),
                  currency: first ? nil : usd)
    }

    private func rows(_ request: ChatInput, known: Set<String> = []) -> [ChatEntry] {
        guard case .entries(let rows) = ConversationParser.journalRoute(request, known: known) else {
            XCTFail("Missing direct entry for \(request.text)")
            return []
        }
        let bytes = Array(request.text.utf8)
        for row in rows {
            XCTAssertEqual(Array(bytes[row.itemRange]), Array(row.item.utf8))
            if let amount = row.amount, let span = row.amountRange {
                XCTAssertEqual(Array(bytes[span]), Array(amount.utf8))
            } else {
                XCTAssertNil(row.amount)
                XCTAssertNil(row.amountRange)
            }
        }
        return rows
    }

    func testCurrencyLikeWordsAndExplicitAmounts() throws {
        for initial in [true, false] {
            for name in ["mop", "floor mop", "Mop", "hair gel", "pen"] {
                let request = input(name + " 15", first: initial)
                XCTAssertNil(request.currencyHint)
                XCTAssertEqual(rows(request).first?.item, name)
            }
        }
        for name in ["mop-head", "cad-tools", "eur's", "php’s", "usd-based"] {
            XCTAssertNil(ConversationParser.explicitCurrency(input(name + " 15")))
        }
        for code in ["eur", "cad", "MOP"] {
            let request = input("Tea 20 " + code, first: true)
            XCTAssertEqual(request.currencyHint?.code, code.uppercased())
            XCTAssertEqual(rows(request).first?.item, "Tea")
        }
        for text in ["Tea 1.50 JPY", "Tea 1.50, Bread 4 JPY", "Bought tea for 3.50 JPY"] {
            let request = input(text, first: true)
            XCTAssertEqual(request.currencyHint?.code, "JPY")
            if case .entries = ConversationParser.journalRoute(request, known: []) { XCTFail(text) }
        }
    }

    func testWeakCommandOrCalendarItemRequiresConfirmationBeforeReuse() {
        for name in ["Can opener", "Sun cream", "Show tickets", "Check shirt"] {
            let request = input(name + " 12")
            XCTAssertEqual(ConversationParser.journalRoute(request, known: []), .review, name)
            XCTAssertEqual(ConversationParser.route(request, known: [], previous: nil), .review, name)
            XCTAssertEqual(ConversationParser.reviewFields(request), [.init(item: name, amount: "12", quantity: nil)])
            let known: Set<String> = [ItemName.key(name)]
            XCTAssertEqual(rows(request, known: known).first?.item, name)
            XCTAssertEqual(ConversationParser.lookup(request, known: known), .clarification)
            XCTAssertFalse(V13Prediction.canSuggest(request))
        }
        for question in ["Sun cream 2026", "Can I pay 12?", "Show tickets 50?", "Show last week", "Can you 50", "Sun March 12",
                         "Check total 50", "Show me spending 20", "Check shirt 35 each", "Show 2"] {
            if case .entries = ConversationParser.journalRoute(input(question), known: ["show tickets", "check shirt", "sun cream"]) {
                XCTFail(question)
            }
        }
    }

    func testListsPunctuationCountAndCodesPreserveSource() {
        for text in ["Coffee 5.", "Coffee 5.00.", "Coffee 5.  "] {
            XCTAssertEqual(rows(input(text)).first?.item, "Coffee")
        }
        for text in ["Milk 5\n\nBread 3", "Milk 5,\nBread 3", "Milk 5,\r\n   \r\n Bread 3"] {
            XCTAssertEqual(rows(input(text)).map(\.amount), ["5", "3"])
        }
        for text in ["Bought 6 oranges for 170", "I bought 6 oranges for USD 170.", "6 oranges for 170"] {
            let first = rows(input(text)).first
            XCTAssertEqual(first?.item, "oranges")
            XCTAssertEqual(first?.amount, "170")
            XCTAssertEqual(first?.quantity, "6 pcs")
        }
        for text in ["Paid 200 USD for milk", "Spent usd 200 on milk", "Bought milk for 200 USD"] {
            let first = rows(input(text)).first
            XCTAssertEqual(first?.item, "milk")
            XCTAssertEqual(first?.amount, "200")
        }
        for text in ["Bought 6 oranges for 170 each", "Bought 6 oranges for EUR 170", "Paid 200 USD for milk and 2 EUR for tea",
                     "Bought 0 oranges for 170", "Bought bread for USD", "Milk 5,\n???\nBread 3", "Milk,,\nBread 3",
                     "Milk 0,500", "Coffee 5..", "Bought 2 milk and bread for 5", "Sam paid 12 USD for tea"] {
            if case .entries = ConversationParser.journalRoute(input(text), known: ["milk", "coffee", "bread"]) {
                XCTFail(text)
            }
        }
    }

    func testStoredProductNamesAreQueryableAndUnrecognizedModifiersClarify() {
        for name in ["T-shirt", "McDonald's", "McDonald’s", "Wi-Fi", "Salt & Pepper", "Vitamin B12", "Sun cream"] {
            let known: Set<String> = [ItemName.key(name)]
            let last = input("How much did I pay for \(name) last time?")
            let dayTotal = input("How much did I spend on \(name) today?")
            XCTAssertEqual(ConversationParser.lookup(last, known: known),
                           .init(items: .named([name]), metric: .latest), name)
            XCTAssertEqual(ConversationParser.lookup(dayTotal, known: known),
                           .init(items: .named([name]), from: day, until: "2026-06-19"), name)
        }
        let typed = input("How much did I pay for McDonald’s last time?")
        XCTAssertEqual(ConversationParser.lookup(typed, known: ["mcdonald's"]).namedItems, ["McDonald's"])
        XCTAssertEqual(ConversationParser.lookup(typed, known: ["mcdonald's", "mcdonald’s"]).namedItems, ["McDonald’s"])
        for text in ["How much did I spend on Wi-Fi outside?", "How much did I spend on vitamin B13?",
                     "How much did I pay for 12?", "Can I pay 170 for 6 oranges?"] {
            XCTAssertEqual(ConversationParser.lookup(input(text), known: ["vitamin b12", "wi-fi"]), .clarification, text)
        }
    }

    func testPeriodAndShelfComparisonsStayReadOnly() throws {
        XCTAssertNil(QuestionDates.parse("from this month to last week", day: day))
        let query = ConversationParser.lookup(input("Compare month to date with last month"), known: [])
        XCTAssertEqual(query, .init(items: .all, from: "2026-06-01", until: "2026-06-19", metric: .compare,
                                    against: .init(items: .all, from: "2026-05-01", until: "2026-06-01")))
        XCTAssertEqual(ConversationParser.lookup(input("Are eggs getting more expensive?"), known: []),
                       .init(items: .named(["eggs"]), metric: .unitPrice))
        for text in ["Is 6 oranges for 170 cheaper?", "Are 6 oranges for USD 170 cheaper?", "Compare 6 oranges for 170 USD"] {
            let request = input(text)
            let offer = try XCTUnwrap(DaybookLanguage.offer(request), text)
            XCTAssertEqual(offer.item, "oranges")
            XCTAssertEqual(offer.amount, "170")
            XCTAssertEqual(offer.quantity, "6 pcs")
            guard case .query = ConversationParser.journalRoute(request, known: []) else { return XCTFail(text) }
        }
        for text in ["Compare 6 oranges for EUR 170", "Compare 6 oranges for 170 each", "Compare 6 oranges for 170 and bread"] {
            XCTAssertNil(DaybookLanguage.offer(input(text)))
        }
    }
}
