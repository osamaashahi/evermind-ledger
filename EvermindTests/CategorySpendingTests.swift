import Foundation
import XCTest
@testable import Evermind

final class CategorySpendingTests: XCTestCase {
    private let day = "2027-01-01"
    private let usd = LedgerCurrency(code: "USD", scale: 2)
    private let format = AmountFormat(locale: Locale(identifier: "en_US"))

    func testAskKeepsCategoryAndDatesAndHonorsActualItems() throws {
        for term in ["groceries", "grocery", "household", "utilities", "car", "dining", "transport", "education", "entertainment", "shopping", "health"] {
            let text = "How much did I spend on \(term) today?"
            let input = ChatInput(text: text, day: day, format: format, currency: usd)
            let query = ConversationParser.lookup(input, known: ["milk", "petrol", "electricity"])
            let category = try XCTUnwrap(ExpenseCategory(rawValue: term == "grocery" ? "groceries" : term))
            XCTAssertEqual(query.items, .category(category), text)
            XCTAssertEqual(query.from, day)
            XCTAssertEqual(query.until, "2027-01-02")
            let filter = try XCTUnwrap(SpendingFilter(question: query))
            XCTAssertEqual(try filter.query(), query)
        }
        let specific = ChatInput(text: "How much did I spend on car wash?", day: day, format: format)
        XCTAssertEqual(ConversationParser.lookup(specific, known: ["car wash"]).items, .named(["car wash"]))
        let exact = ChatInput(text: "How much did I spend on car?", day: day, format: format)
        XCTAssertEqual(ConversationParser.lookup(exact, known: ["car"]).items, .named(["car"]))
        let explicit = ChatInput(text: "How much did I spend on car category?", day: day, format: format)
        XCTAssertEqual(ConversationParser.lookup(explicit, known: ["car"]).items, .category(.car))
        let mixed = ChatInput(text: "How much did I spend on groceries and milk?", day: day, format: format)
        XCTAssertEqual(ConversationParser.lookup(mixed, known: ["milk"]), .clarification)
        let compare = ChatInput(text: "Compare groceries and dining this month", day: day, format: format)
        let result = ConversationParser.lookup(compare, known: ["milk", "dinner"])
        XCTAssertEqual(result.items, .category(.groceries))
        XCTAssertEqual(result.against?.items, .category(.dining))
    }

    #if canImport(SQLite3)
    func testCategoriesFollowTheExpenseAcrossEditsBackupsAndDeletion() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try LedgerStore(url: folder.appendingPathComponent("first.sqlite"))
        func draft(_ name: String, _ price: String, _ category: ExpenseCategory? = nil) -> PurchaseDraft {
            PurchaseDraft(id: UUID(), item: name, amount: price, format: format, paidDay: day, categoryOverride: category)
        }
        _ = try await store.submit(draft("Milk", "10"))
        let snapshot = try await store.confirmCurrency(usd)
        let original = try XCTUnwrap(snapshot.purchases.first)
        XCTAssertEqual(original.category, .groceries)
        _ = try await store.submit(draft("Milk", "20"))
        _ = try await store.submit(draft("Electricity", "40"))
        _ = try await store.submit(draft("Petrol", "100"))
        let saved = try await store.edit(draft("Milk", "10", .dining), replacing: original)
        let corrected = try XCTUnwrap(saved.purchases.first { $0.id == original.id })
        XCTAssertEqual(corrected.category, .dining)
        XCTAssertEqual(saved.editHistory[original.id]?.first?.category, .groceries)
        XCTAssertEqual(try saved.totals(on: day), [usd: 17_000])
        _ = try await store.send(ChatInput(text: "Bread ?", day: day, format: format, currency: usd))
        let data = try await store.archive()
        await store.close()
        let second = try LedgerStore(url: folder.appendingPathComponent("second.sqlite"))
        let restored = try await second.restoreArchive(data)
        XCTAssertTrue(restored.purchases.contains(corrected))
        XCTAssertTrue(String(decoding: restored.purchasesCSV(), as: UTF8.self).contains(",10.00,Dining"))
        let sources = try await second.source(for: corrected)
        XCTAssertEqual(sources.map(\.purchase.category), [.dining, .groceries])
        for (category, value) in [(ExpenseCategory.groceries, 2000), (.utilities, 4000), (.car, 10000), (.dining, 1000)] {
            let report = try await second.spending(SpendingQuery(items: .category(category)))
            XCTAssertEqual(report.totals, [usd: Int64(value)])
            XCTAssertEqual(report.priceCards.isEmpty, category != .groceries)
        }
        let later = try await second.spending(SpendingQuery(items: .category(.car), from: "2027-01-02"))
        XCTAssertTrue(later.purchases.isEmpty)
        _ = try await second.erasePurchase(corrected)
        let empty = try await second.spending(SpendingQuery(items: .category(.dining)))
        XCTAssertTrue(empty.purchases.isEmpty)
        let after = try await second.archive()
        XCTAssertFalse(String(decoding: after, as: UTF8.self).contains("categoryOverride"))
        await second.close()
    }
    #endif
}
