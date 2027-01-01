import Foundation
import XCTest
@testable import Evermind

final class JournalParsingTests: XCTestCase {
    private let usd = LedgerCurrency(code: "USD", scale: 2)
    private let format = AmountFormat(locale: Locale(identifier: "en_US"))

    private func input(_ text: String) -> ChatInput {
        ChatInput(text: text, day: "2026-07-15", format: format, currency: usd)
    }

    private func rows(_ request: ChatInput) throws -> [ChatEntry] {
        guard case .entries(let entries) = ConversationParser.journalRoute(request, known: []) else {
            XCTFail("Expected a direct save for \(request.text)")
            return []
        }
        let bytes = Array(request.text.utf8)
        for row in entries {
            XCTAssertEqual(Array(bytes[row.itemRange]), Array(row.item.utf8))
            let amount = try XCTUnwrap(row.amount)
            let range = try XCTUnwrap(row.amountRange)
            XCTAssertEqual(Array(bytes[range]), Array(amount.utf8))
        }
        return entries
    }

    private func assertUnresolved(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        let request = input(text)
        let name = ItemName.key(String(text.prefix(while: { !$0.isNumber })))
        if case .entries = ConversationParser.journalRoute(request, known: [name, "milk", "bread"]) {
            XCTFail("Unexpected save for \(text)", file: file, line: line)
        }
        XCTAssertTrue(ConversationParser.reviewFields(request).isEmpty, text, file: file, line: line)
        XCTAssertNil(ConversationParser.suggestedEntry(request), text, file: file, line: line)
        XCTAssertNil(ExpenseSuggestion.entries(for: request), text, file: file, line: line)
    }

    func testNonPurchaseAmountsNeverBecomeExpensesOrDrafts() {
        for text in [
            "Coffee March 2026", "Coffee July 15", "Coffee Monday 5", "Coffee Jul 15", "Ali sent 500",
            "Mom gave 500", "Ali got 500", "Expected lunch 100", "Milk costs 3", "Milk approx 150",
            "Milk maybe 500", "Milk x 2", "Milk qty 2", "Milk count 2", "savings 500", "Advance 50",
            "Loan 5", "IOU 100", "Debt 150", "Reimburse 20", "Loan repayment 500", "Milk rupees 150",
            "Milk pounds 100", "Milk Rs 12", "Bought tea March for 10", "Paid 5 for loan repayment",
            "Milk 5, Coffee July 15", "Milk 5 and Tea approx 2"
        ] {
            assertUnresolved(text)
            XCTAssertFalse(V13Prediction.canSuggest(input(text)), text)
        }
    }

    func testExplicitCodeIndependentOfPriceFormatAndSavedCurrency() throws {
        let eur = try XCTUnwrap(LedgerCurrency.lookup("EUR"))
        for text in ["Tea eur 5", "Tea EuR5", "Tea 5 EUR", "Tea 5eur", "EUR Tea 5", "Tea 3.456 eur",
                     "Bought tea for 5 EUR.", "Milk 200, Tea eur 5"] {
            XCTAssertEqual(ConversationParser.explicitCurrency(input(text)), eur, text)
            XCTAssertNil(ConversationParser.suggestedCurrency(input(text)), text)
            assertUnresolved(text)
            XCTAssertFalse(V13Prediction.canSuggest(input(text)), text)
        }
        for text in ["Tea usd 5", "Tea UsD5", "Tea 5 uSd", "Tea 5usd", "usd Tea 5"] {
            XCTAssertEqual(ConversationParser.explicitCurrency(input(text)), usd, text)
            XCTAssertEqual(ConversationParser.suggestedCurrency(input(text)), usd, text)
            let saved = try rows(input(text))
            XCTAssertEqual(saved.map(\.item), ["Tea"])
            XCTAssertEqual(saved.map(\.amount), ["5"])
        }
        let first = ChatInput(text: "Tea eur 5", format: format)
        XCTAssertEqual(ConversationParser.suggestedCurrency(first), eur)
        let mixed = "Tea 2 USD,Milk eur 3"
        XCTAssertNil(ConversationParser.explicitCurrency(input(mixed)))
        XCTAssertTrue(ConversationParser.hasMixedCurrencies(input(mixed)))
        assertUnresolved(mixed)
        for name in ["Bob", "hair gel", "pen", "coffee cup"] {
            let request = input("\(name) 5")
            XCTAssertNil(ConversationParser.explicitCurrency(request))
            XCTAssertEqual(try rows(request).map(\.item), [name])
        }
    }

    func testQuantitiesBeforeAndAfterNameKeepIndependentTotalsAndSourceBytes() throws {
        for text in ["6 oranges for 170 and carrots for 50", "oranges 6 for 170, carrots for 50",
                     "oranges 6 for usd 170 AND carrots 50", "6 oranges for 170 usd\ncarrots 50"] {
            let entries = try rows(input(text))
            XCTAssertEqual(entries.map(\.item), ["oranges", "carrots"])
            XCTAssertEqual(entries.map(\.amount), ["170", "50"])
            XCTAssertEqual(entries.map(\.quantity), ["6 pcs", nil])
        }
        for text in ["Milk 2L 410", "Milk 2 L for 410", "2L Milk 410", "2 L Milk for usd 410"] {
            let entries = try rows(input(text))
            XCTAssertEqual(entries.map(\.item), ["Milk"])
            XCTAssertEqual(entries.map(\.amount), ["410"])
            XCTAssertEqual(entries.map(\.quantity), ["2 L"])
        }
        let local = ChatInput(text: "Cafe\u{301}  noir 1,5 L 4,50 and 白茶 500g for 8,90",
                              format: AmountFormat(locale: Locale(identifier: "de_DE")), currency: usd)
        let entries = try rows(local)
        XCTAssertEqual(entries.map(\.quantity), ["1.5 L", "500 g"])
        XCTAssertEqual(entries.map(\.amount), ["4,50", "8,90"])
    }

    func testNoSharedTotalsRatesOrPartialLists() {
        for text in ["Milk and bread for 5", "Milk 5 and bread", "milk 5 and and bread 4", "milk 2L of 4",
                     "milk 2L 5 each", "milk 2 L for ?", "milk 2L 5 or 7", "oranges 6 170",
                     "oranges 0 for 170", "oranges 6 for 170 each", "oranges 6 for 170 and carrots for",
                     "milk 5 and bread eur 9", "milk 5 and bread 1.239", "milk 5 and bread for ?"] {
            assertUnresolved(text)
        }
    }

    #if canImport(SQLite3)
    func testJournalPersistsExactListOnce() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("journal.sqlite")
        let store = try LedgerStore(url: url)
        _ = try await store.chooseInitialCurrency(usd)
        let request = input("6 oranges for 170 and carrots for 50, Milk 2L 410 usd")
        let list = try rows(request)
        _ = try await store.saveJournalEntries(request, entries: list)
        _ = try await store.saveJournalEntries(request, entries: list)
        await store.close()
        let reopened = try LedgerStore(url: url)
        let saved = try await reopened.snapshot()
        XCTAssertEqual(saved.purchases.map(\.amountMinor).sorted(), [5000, 17000, 41000])
        XCTAssertEqual(saved.purchases.compactMap(\.quantity).sorted(), ["2 L", "6 pcs"])
        XCTAssertTrue(saved.waitingForPrice.isEmpty)
        await reopened.close()
    }
    #endif
}
