#if canImport(SQLite3)
import Foundation
import XCTest
@testable import Evermind

final class EntryHistoryPresentationTests: XCTestCase {
    private let day = "2026-06-18"
    private let format = AmountFormat(locale: Locale(identifier: "en_US"))

    private func ledger() async throws -> LedgerStore {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let store = try LedgerStore(url: folder.appendingPathComponent("history.sqlite"))
        _ = try await store.chooseInitialCurrency(LedgerCurrency(code: "USD", scale: 2))
        return store
    }

    private func draft(_ item: String = "Electricity", amount: String = "17320", quantity: String? = nil,
                       on date: String? = nil, category: ExpenseCategory? = nil,
                       shop: String? = nil, variety: String? = nil) -> PurchaseDraft {
        PurchaseDraft(id: UUID(), item: item, amount: amount, format: format, paidDay: date ?? day,
                      quantity: quantity, categoryOverride: category, shop: shop, variety: variety)
    }

    func testShopAndVarietyChangesStaySeparateFromPriceChanges() async throws {
        let store = try await ledger()
        var state = try await store.submit(draft("Eggs", amount: "250"))
        for edit in [draft("Eggs", amount: "250", shop: "West", variety: "Free range"),
                     draft("Eggs", amount: "250", shop: "East", variety: "Free range"),
                     draft("Eggs", amount: "260", shop: "East", variety: "Free range"),
                     draft("Eggs", amount: "260", shop: "East")] {
            state = try await store.edit(edit, replacing: XCTUnwrap(state.purchases.first))
        }
        let sources = try await store.source(for: XCTUnwrap(state.purchases.first))
        let history = try XCTUnwrap(EntryHistoryPresentation(sources))
        XCTAssertEqual(history.edits.map(\.fields), [[.variety], [.amount], [.shop], [.shop, .variety]])
        XCTAssertEqual(history.edits.map(\.additionsOnly), [false, false, false, true])
        XCTAssertEqual(history.edits.first?.previous.variety, "Free range")
        XCTAssertEqual(history.edits.first?.source.purchase.shop, "East")
        XCTAssertNil(history.edits.first?.source.purchase.variety)
        XCTAssertTrue(history.unchanged.isEmpty)
        await store.close()
    }

    func testOnlyAddedQuantityAndNoLaterPriceInHistoricalCitation() async throws {
        let store = try await ledger()
        let input = ChatInput(text: "Electricity 17320", day: day, format: format,
                              currency: LedgerCurrency(code: "USD", scale: 2))
        guard case .entries(let rows) = ConversationParser.journalRoute(input, known: []) else {
            return XCTFail("Expected an expense")
        }
        let initial = try await store.saveJournalEntries(input, entries: rows)
        let original = try XCTUnwrap(initial.purchases.first)
        let measured = try await store.edit(draft(amount: "17320.00", quantity: "433 kWh"), replacing: original)
        let cited = try XCTUnwrap(measured.purchases.first)
        _ = try await store.edit(draft(amount: "17250", quantity: "433 kWh"), replacing: cited)

        let sources = try await store.source(for: cited)
        let history = try XCTUnwrap(EntryHistoryPresentation(sources))
        XCTAssertEqual(history.edits.map(\.fields), [[.quantity]])
        XCTAssertEqual(history.edits.first?.source.purchase, cited)
        XCTAssertEqual(history.original.purchase, original)
        XCTAssertEqual(history.original.originalText, input.text)
        XCTAssertTrue(history.unchanged.isEmpty)
        await store.close()
    }

    func testChangesCompareEachPairOfSavedRevisionsAndOmitEquivalentSaves() async throws {
        let store = try await ledger()
        var state = try await store.submit(draft())
        for edit in [draft(category: .household), draft(amount: "17320.00", category: .household),
                     draft("Bread", amount: "250", quantity: "2 pcs", on: "2026-06-17"),
                     draft("Bread", amount: "17320", on: "2026-06-17")] {
            state = try await store.edit(edit, replacing: XCTUnwrap(state.purchases.first))
        }
        let sources = try await store.source(for: XCTUnwrap(state.purchases.first))
        let history = try XCTUnwrap(EntryHistoryPresentation(sources))
        XCTAssertEqual(history.edits.map(\.fields), [[.amount, .quantity], [.item, .amount, .quantity, .day], [.category]])
        XCTAssertEqual(history.edits.map(\.previous.amountMinor), [25_000, 1_732_000, 1_732_000])
        XCTAssertEqual(history.unchanged.map(\.draft.amount), ["17320.00"])
        let original = try XCTUnwrap(EntryHistoryPresentation([history.original]))
        XCTAssertTrue(original.edits.isEmpty)
        await store.close()
    }
}
#endif
