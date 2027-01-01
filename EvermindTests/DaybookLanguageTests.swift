import Foundation
import XCTest
@testable import Evermind

final class DaybookLanguageTests: XCTestCase {
    private let pkr = LedgerCurrency(code: "PKR", scale: 2)

    private func input(_ text: String, locale: String = "en_US") -> ChatInput {
        ChatInput(text: text, day: "2026-06-18", format: AmountFormat(locale: Locale(identifier: locale)),
                  currency: pkr)
    }

    private func proposal(_ input: ChatInput) -> ExpenseProposal? {
        ChatMessage(input: input, currency: input.currency, state: .review, attempt: nil, query: nil).proposal
    }

    func testRegionalExamplesAndExplicitWeightPrices() throws {
        XCTAssertEqual(LedgerQuantity.examples(locale: Locale(identifier: "en_US")), "2 lb or 8 oz")
        XCTAssertEqual(LedgerQuantity.examples(locale: Locale(identifier: "en_PK")), "2 L or 500 g")
        let pound = try XCTUnwrap(LedgerQuantity.parse("1 pound")?.unitPrice(amountMinor: 700, currency: pkr))
        let ounces = try XCTUnwrap(LedgerQuantity.parse("8 ounces")?.unitPrice(amountMinor: 350, currency: pkr))
        XCTAssertEqual(pound.difference(from: ounces), 0)
        XCTAssertEqual(ounces.per, "lb")
        XCTAssertEqual(ounces.quantity.compatibleUnits, ["lb", "oz"])
        let grams = try XCTUnwrap(LedgerQuantity.parse("500 g")?.unitPrice(amountMinor: 350, currency: pkr))
        XCTAssertNil(grams.difference(from: pound))
    }

    func testReviewHintsPreserveOnlyUnambiguousFields() {
        typealias Fields = ConversationParser.ReviewFields
        XCTAssertEqual(ConversationParser.reviewFields(input("Paid 170")),
                       [Fields(item: "", amount: "170", quantity: nil)])
        XCTAssertEqual(ConversationParser.reviewFields(input("Dragon fruit")),
                       [Fields(item: "Dragon fruit", amount: nil, quantity: nil)])
        XCTAssertEqual(ConversationParser.reviewFields(input("2 L milk 300, Dragon fruit")),
                       [Fields(item: "milk", amount: "300", quantity: "2 L"),
                        Fields(item: "Dragon fruit", amount: nil, quantity: nil)])
        for text in ["Sam paid 60 for dinner", "Milk 200, 3 or 4", "How much did I spend?", "Paid -5"] {
            XCTAssertTrue(ConversationParser.reviewFields(input(text)).isEmpty, text)
        }
    }

    func testWholeCountsNeedAnExplicitTotalInJournalText() throws {
        XCTAssertEqual(LedgerQuantity.entered(" 6 ", decimalSeparator: ".")?.label, "6 pcs")
        XCTAssertEqual(LedgerQuantity.entered("1,5 L", decimalSeparator: ",")?.label, "1.5 L")
        for value in ["0", "-2", "1.5", "6 6", "1000000000"] {
            XCTAssertNil(LedgerQuantity.entered(value, decimalSeparator: "."))
        }
        for text in ["6 oranges 170", "6 oranges for 170 each", "6 oranges for 170?",
                     "0 oranges for 170", "6 oranges for ?", "6 oranges for 170 or 180"] {
            if case .entries = ConversationParser.journalRoute(input(text), known: []) {
                XCTFail(text)
            }
        }
        let value = input("6 oranges for 170")
        guard case .entries(let rows) = ConversationParser.journalRoute(value, known: []) else {
            return XCTFail(value.text)
        }
        let row = try XCTUnwrap(rows.first)
        XCTAssertEqual(row.itemRange, 2..<9)
        XCTAssertEqual(row.amountRange, 14..<17)
        XCTAssertEqual(row.quantity, "6 pcs")
        XCTAssertEqual(row.amount, "170")
    }

    func testJournalKeepsBareItemsUnpricedAndPreservesListEvidence() throws {
        let cases: [(String, [String], [String?], [String?])] = [
            (" milk ", ["milk"], [nil], [nil]),
            ("Milk, Bread 150, Eggs", ["Milk", "Bread", "Eggs"], [nil, "150", nil], [nil, nil, nil]),
            ("Milk 200,Bread", ["Milk", "Bread"], ["200", nil], [nil, nil]),
            ("  2L milk\r\nCafe\u{301}  noir 1,500.25 PKR\n白茶\n", ["milk", "Cafe\u{301}  noir", "白茶"],
             [nil, "1,500.25", nil], ["2 L", nil, nil]),
            ("Milk powder, Eggs ?", ["Milk powder", "Eggs"], [nil, nil], [nil, nil])
        ]
        for (text, names, amounts, quantities) in cases {
            let request = input(text)
            let known: Set<String> = ["milk powder", "白茶"]
            guard case .entries(let entries) = ConversationParser.journalRoute(request, known: known) else {
                return XCTFail(text)
            }
            XCTAssertEqual(entries.map(\.item), names, text)
            XCTAssertEqual(entries.map(\.amount), amounts, text)
            XCTAssertEqual(entries.map(\.quantity), quantities, text)
            let source = Array(text.utf8)
            for entry in entries {
                XCTAssertEqual(Array(source[entry.itemRange]), Array(entry.item.utf8), text)
                if let amount = entry.amount {
                    let range = try XCTUnwrap(entry.amountRange)
                    XCTAssertEqual(Array(source[range]), Array(amount.utf8), text)
                } else {
                    XCTAssertNil(entry.amountRange, text)
                }
            }
            XCTAssertEqual(ConversationParser.lookup(request, known: known), .clarification, text)
            XCTAssertEqual(ConversationParser.parse(request, known: known), .review, text)
        }
        let comma = input("Bread\n1,5 L milk 300,25\nEggs", locale: "de_DE")
        guard case .entries(let list) = ConversationParser.journalRoute(comma, known: []) else {
            return XCTFail(comma.text)
        }
        XCTAssertEqual(list.map(\.amount), [nil, "300,25", nil])
        XCTAssertEqual(list[1].quantity, "1.5 L")
    }

    func testJournalDoesNotConvertAmbiguousFragmentsOrQuestionsIntoPurchases() {
        for text in [
            "Hi", "Help", "Cancel", "Refund", "Income", "USD", "Tomorrow", "Maybe", "Sam",
            "Buy milk", "I need milk", "Milk powder", "Milk and Bread", "How much milk", "Milk?",
            "Milk 250?", "Milk, show 80", "Milk, Sam paid 50 for bread", "Milk\nWhat about tea?",
            "Milk\nCoffee 5\nBudget 40", "Milk\n150", "Milk\nBread 2.009", "Milk, Bread 1,50",
            "Milk, Bread 99 USD", "Milk 150 PKR\nBread 100 USD", "Milk 250, unknown",
            "Milk,,Bread", "Milk,", "2L milk\n410", "Milk\tBread 5", "Milk\nBread\nRent due"
        ] {
            if case .entries = ConversationParser.journalRoute(input(text), known: []) {
                XCTFail("Unexpected direct save: \(text)")
            }
        }
        for text in ["Milk?", "How much did I spend on milk?", "Milk today", "Show milk"] {
            guard case .query = ConversationParser.journalRoute(input(text), known: ["milk"]) else {
                return XCTFail(text)
            }
        }
    }

    func testMeasuredPurchasesRequireConfirmationAndKeepLiteralEvidence() throws {
        let cases: [(String, [String], [String?], [String?])] = [
            ("Bought 2L milk for 410 and bread for 150", ["milk", "bread"], ["410", "150"], ["2 L", nil]),
            ("2 L milk 410", ["milk"], ["410"], ["2 L"]),
            ("500g rice 180, eggs ?", ["rice", "eggs"], ["180", nil], ["500 g", nil]),
            ("Bread 150, 2L milk ?", ["Bread", "milk"], ["150", nil], [nil, "2 L"]),
            ("  1.5 litres of Cafe\u{301}  noir 1,500, 1kg 白茶 1,500  ",
             ["Cafe\u{301}  noir", "白茶"], ["1,500", "1,500"], ["1.5 L", "1 kg"]),
            ("I paid 410 for 2 L of milk.", ["milk"], ["410"], ["2 L"])
        ]
        for (text, names, amounts, quantities) in cases {
            let request = input(text)
            let known = Set(names.map(ItemName.key))
            XCTAssertEqual(ConversationParser.route(request, known: known, previous: nil), .interpret, text)
            XCTAssertFalse(V13Prediction.canSuggest(request), text)
            let suggestion = try XCTUnwrap(proposal(request), text)
            XCTAssertFalse(suggestion.modelSuggested)
            XCTAssertEqual(suggestion.entries.map(\.item), names, text)
            XCTAssertEqual(suggestion.entries.map(\.amount), amounts, text)
            XCTAssertEqual(suggestion.entries.map(\.quantity), quantities, text)
            XCTAssertThrowsError(try VerifiedPurchase.check(suggestion.entries, for: request), text)
            let source = Array(text.utf8)
            var prices = Set<Range<Int>>()
            for entry in suggestion.entries {
                XCTAssertEqual(Array(source[entry.itemRange]), Array(entry.item.utf8))
                if let amount = entry.amount {
                    let range = try XCTUnwrap(entry.amountRange)
                    XCTAssertTrue(prices.insert(range).inserted)
                    XCTAssertEqual(Array(source[range]), Array(amount.utf8))
                } else {
                    XCTAssertNil(entry.amountRange)
                }
            }
        }
    }

    func testCapturedAmountFormatAlsoAppliesToTheQuantity() throws {
        let local = input("1,5 L milk 300,50, eggs ?", locale: "de_DE")
        let suggestion = try XCTUnwrap(proposal(local))
        XCTAssertEqual(suggestion.entries.map(\.quantity), ["1.5 L", nil])
        XCTAssertEqual(suggestion.entries.map(\.amount), ["300,50", nil])
        XCTAssertEqual(try suggestion.total(locale: Locale(identifier: "en_US")), "PKR 300.50")
        XCTAssertNil(proposal(input(local.text)))
        let hint = ChatInput(text: "2L milk 410 PKR", format: local.format)
        XCTAssertEqual(ConversationParser.suggestedCurrency(hint)?.code, pkr.code)
        XCTAssertEqual(proposal(hint)?.entries.first?.amount, "410")
    }

    func testExplicitCodesPreserveCapturedPrecisionAndExistingEntryRoutes() throws {
        let measured = input("2L milk 410.25 PKR")
        XCTAssertEqual(ConversationParser.suggestedCurrency(measured), pkr)
        XCTAssertEqual(try proposal(measured)?.total(locale: Locale(identifier: "en_US")), "PKR 410.25")
        let plain = input("Tea 1,500.25 PKR, Bread ?")
        guard case .entries(let entries) = ConversationParser.parse(plain) else {
            return XCTFail("Unmeasured shorthand must keep its direct route")
        }
        XCTAssertEqual(entries.map(\.amount), ["1,500.25", nil])
        XCTAssertTrue(entries.allSatisfy { $0.quantity == nil })
        let sentence = input("Paid 200 for milk and bought bread too.")
        XCTAssertEqual(ConversationParser.parse(sentence), .interpret)
        XCTAssertEqual(proposal(sentence)?.entries.map(\.item), ["milk", "bread"])
        let whole = LedgerCurrency(code: "PKR", scale: 0)
        let text = "Compare 1L milk for 410.25 PKR"
        XCTAssertEqual(DaybookLanguage.offer(input(text))?.amount, "410.25")
        XCTAssertNil(DaybookLanguage.offer(ChatInput(text: text, format: measured.format, currency: whole)))
        XCTAssertNil(DaybookLanguage.offer(ChatInput(text: text, format: measured.format)))
    }

    func testInvalidOrAmbiguousMeasuresDoNotPartiallyPostOrPrefill() {
        for text in [
            "2 L 410", "2 milk 410", "0 L milk 410", "-2 L milk 410", "2L milk 410 each",
            "2L milk 410, bread", "milk 2L 410", "2L milk 410 USD", "2L milk 1,50",
            "2L milk 410, 2kg rice 9.999", "2L milk 410 PKR, eggs 100 USD",
            "Bought 2 L milk and bread for 410", "Bought 2L milk for 410 or 420",
            "Bought 2 L milk for 410 per litre", "Sam bought 2L milk for 410",
            "Spent 410 on 2 L milk yesterday", "2L milk\n410"
        ] {
            let request = input(text)
            XCTAssertNil(proposal(request), text)
            if case .entries = ConversationParser.parse(request, known: ["milk", "bread", "rice", "eggs"]) {
                XCTFail("Unexpected posting for \(text)")
            }
        }
    }

    func testLatestPriceAndMultiItemSpendingAreReadOnlyAndIndependentOfPriorDates() {
        let previous = SpendingQuery(items: .named(["tea"]), from: "2026-06-17", until: "2026-06-18")
        for (text, expected) in [
            ("How much did I pay for milk last time?", SpendingQuery(items: .named(["milk"]), metric: .latest)),
            ("How much on milk and bread?", SpendingQuery(items: .named(["milk", "bread"])))
        ] {
            let request = input(text)
            XCTAssertEqual(ConversationParser.route(request, known: ["milk", "bread"], previous: previous),
                           .query(expected), text)
            XCTAssertNil(proposal(request))
            XCTAssertNil(DaybookLanguage.offer(request))
        }
    }

    func testShelfPricesAreComparisonsOnly() throws {
        for text in ["Is 1.5 L of milk for 300 PKR cheaper?", "Compare 1.5 L milk for 300"] {
            let request = input(text)
            let offer = try XCTUnwrap(DaybookLanguage.offer(request))
            XCTAssertEqual(offer.item, "milk")
            XCTAssertEqual(offer.amount, "300")
            XCTAssertEqual(offer.quantity, "1.5 L")
            XCTAssertNil(proposal(request))
            XCTAssertFalse(V13Prediction.canSuggest(request))
            guard case .query = ConversationParser.route(request, known: ["milk"], previous: nil)
            else { return XCTFail("A comparison must stay read-only") }
        }
        let local = try XCTUnwrap(DaybookLanguage.offer(input("Compare 1,5L milk for 300,20", locale: "de_DE")))
        XCTAssertEqual(local.amount, "300,20")
        XCTAssertEqual(local.quantity, "1.5 L")
        for text in ["Bought 1.5L milk for 300", "1.5L milk 300", "Compare 1.5L milk for 300 USD",
                     "Is 2L milk for 300 cheaper per litre?", "Compare 2L milk for 0", "Compare 2L milk for 300 each",
                     "Compare milk and bread", "Compare 2L milk and bread for 300", "Compare 2L milk for 1,50"] {
            XCTAssertNil(DaybookLanguage.offer(input(text)), text)
        }
    }
}
