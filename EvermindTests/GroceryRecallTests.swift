import Foundation
import XCTest
@testable import Evermind

final class GroceryRecallTests: XCTestCase {
    private let day = "2027-01-15"
    private let currency = LedgerCurrency(code: "USD", scale: 2)
    private let format = AmountFormat(locale: Locale(identifier: "en_US"))

    private func input(_ text: String) -> ChatInput {
        ChatInput(text: text, day: day, format: format, currency: currency)
    }

    private func lookup(_ text: String, known: Set<String>) -> SpendingQuery {
        JournalIntent.lookup(input(text), known: known, firstWeekday: 2)
    }

    func testBareItemIncludesConfirmedVariantsWithoutLooseSubstringMatching() throws {
        let names: Set<String> = ["desi eggs", "eggs", "brown eggs", "organic eggs", "free-range eggs",
                                  "egg salad", "egg rolls", "egg shampoo", "eggplant", "easter eggs",
                                  "chocolate eggs", "chocolate brown eggs", "eggs and toast", "milk"]
        for text in ["how much have i been spending on eggs", "How much did I spend on egg?",
                     "Show my purchases for eggs", "How many times did I buy eggs?", "Search for eggs"] {
            let query = lookup(text, known: names)
            XCTAssertEqual(JournalIntent.resolve(input(text), known: names), .question, text)
            let labels = try XCTUnwrap(query.namedItems)
            XCTAssertEqual(Set(labels.map(ItemName.identity)),
                           ["egg", "desi eggs", "brown eggs", "organic eggs", "free-range eggs"], text)
            XCTAssertEqual(try query.validated(), query)
            XCTAssertEqual(try SpendingFilter(question: query)?.query(), query.scope.query)
        }
        let milks: Set<String> = ["milk", "whole milk", "skim milk", "milk powder", "milk chocolate",
                                  "coconut milk", "milk tea", "chocolate milk", "milk frother"]
        XCTAssertEqual(lookup("How much on milk?", known: milks).namedItems, ["milk", "skim milk", "whole milk"])
        XCTAssertEqual(lookup("How much on whole milk?", known: ["skim milk"]).namedItems, ["whole milk"])
    }

    func testSpecificAndPriceQuestionsKeepExactItems() {
        let known: Set<String> = ["egg", "desi eggs", "organic eggs", "regular eggs"]
        for text in ["How much on desi eggs?", "How much have I spent on desi egg?"] {
            XCTAssertEqual(lookup(text, known: known).namedItems, ["desi eggs"])
        }
        XCTAssertEqual(lookup("How much on regular eggs?", known: known).namedItems, ["regular eggs"])
        XCTAssertEqual(lookup("How much on eggs only?", known: known).items, .named(["eggs"]))
        XCTAssertEqual(lookup("Last price of eggs", known: known).items, .named(["eggs"]))
        XCTAssertEqual(lookup("Are eggs getting more expensive?", known: known),
                       SpendingQuery(items: .named(["eggs"]), metric: .unitPrice))
        XCTAssertEqual(lookup("Compare eggs and desi eggs", known: known).items, .named(["eggs"]))
        XCTAssertEqual(lookup("How much have I spent on eggs?", known: ["easter eggs", "eggplant"]).items,
                       .named(["eggs"]))
    }

    #if canImport(SQLite3)
    func testDesiEggsAcrossDaysAndScopedTotalsLeaveTheJournalUntouched() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try LedgerStore(url: folder.appendingPathComponent("synthetic.sqlite"))
        _ = try await store.chooseInitialCurrency(currency)
        func add(_ item: String, _ amount: String, _ date: String) async throws {
            let draft = PurchaseDraft(id: UUID(), item: item, amount: amount, format: format, paidDay: date)
            _ = try await store.submit(draft)
        }
        try await add("Desi Eggs", "170", "2027-01-10")
        try await add("desi eggs", "180", "2027-01-14")
        try await add("Chocolate eggs", "90", day)
        try await add("Eggplant", "40", day)
        let original = try await store.snapshot()
        let request = "how much have i been spending on eggs"
        let query = lookup(request, known: JournalSuggestions(original).labels)
        let report = try await store.spending(query)
        XCTAssertEqual(report.purchases.map(\.paidDay), ["2027-01-14", "2027-01-10"])
        XCTAssertEqual(report.totals, [currency: 35_000])
        XCTAssertTrue(report.isComplete)
        let unchanged = try await store.snapshot()
        XCTAssertEqual(original, unchanged)

        try await add("Egg", "100", day)
        try await add("Organic eggs", "200", "2026-12-20")
        let snapshot = try await store.snapshot()
        let known = JournalSuggestions(snapshot).labels
        let yesterday = try await store.spending(lookup("How much did I spend on eggs yesterday?", known: known))
        XCTAssertEqual(yesterday.totals, [currency: 18_000])
        XCTAssertTrue(yesterday.isComplete)
        let months = try await store.spending(lookup("How much did I spend on eggs last month vs this month?", known: known))
        XCTAssertEqual(months.totals, [currency: 20_000])
        XCTAssertEqual(months.comparison?.totals, [currency: 45_000])
        let exact = try await store.spending(SpendingQuery(items: .named(["eggs"])))
        XCTAssertEqual(exact.totals, [currency: 10_000])
        let after = try await store.snapshot()
        XCTAssertEqual(snapshot, after)

        let pending = input("Brown eggs ?")
        guard case .entries(let rows) = ConversationParser.journalRoute(pending, known: known) else {
            return XCTFail("Failed to create an unpriced item for the test")
        }
        _ = try await store.saveJournalEntries(pending, entries: rows)
        let partial = try await store.spending(lookup(request, known: known))
        XCTAssertEqual(partial.totals, [currency: 65_000])
        XCTAssertEqual(partial.priceCards, ["Brown eggs"])
        XCTAssertFalse(partial.isComplete)
        await store.close()
    }
    #endif
}
