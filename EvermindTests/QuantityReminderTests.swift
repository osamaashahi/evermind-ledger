import Foundation
import XCTest
@testable import Evermind

final class QuantityReminderTests: XCTestCase {
    private let currency = LedgerCurrency(code: "USD", scale: 2)
    private let format = AmountFormat(locale: Locale(identifier: "en_US"))

    private func previous(_ name: String, _ quantity: String?, _ day: String = "2027-01-01",
                          variety: String? = nil) -> Purchase {
        Purchase(id: UUID(), lineID: UUID(), revision: 1, item: name, amountMinor: 1_000,
                 currency: currency, paidDay: day, quantity: quantity, variety: variety)
    }

    private func note(_ text: String) -> ChatInput {
        ChatInput(text: text, day: "2027-01-03", format: format, currency: currency)
    }

    private func entries(_ input: ChatInput) throws -> [ChatEntry] {
        guard case .entries(let rows) = ConversationParser.journalRoute(input, known: []) else {
            XCTFail(input.text)
            throw LedgerError.conflict
        }
        return rows
    }

    func testOnlyMissingQuantitiesPromptAndOnlyMatchingVarietiesOfferReuse() throws {
        let rows = [previous("Milk", "1 L"), previous("milk", "500 mL", "2027-01-02"),
                    previous("Eggs", "6 pcs", variety: "Free-range"), previous("Milk", nil, "2027-01-03"),
                    previous("Electricity", "433 pcs"), previous("Desi eggs", "1 dozen")]
        let snapshot = LedgerSnapshot(currency: currency, purchases: rows, pending: [])
        let labels = try entries(note("Milk 260, 1 L Milk 240, Egg 170, Electricity 1400, Bread 50, Desi eggs 350"))
        let prompts = QuantityReminder.missing(in: labels, snapshot: snapshot)
        XCTAssertEqual(prompts.map(\.id), [0, 2, 3, 5])
        XCTAssertEqual(prompts.map(\.previous), ["500 mL", nil, nil, "1 dozen"])
        XCTAssertEqual(QuantityReminder.lastQuantity(for: "egg", variety: "FREE-RANGE", in: snapshot), "6 pcs")
        XCTAssertNil(QuantityReminder.lastQuantity(for: "Eggs", variety: "Regular", in: snapshot))
        XCTAssertEqual(QuantityReminder.missing(in: labels, snapshot: LedgerSnapshot(currency: currency, purchases: [], pending: [])), [])
    }

    #if canImport(SQLite3)
    func testOptionalQuantitiesPreserveExistingJournalEvidenceAndAmounts() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try LedgerStore(url: folder.appendingPathComponent("example.sqlite"))
        _ = try await store.chooseInitialCurrency(currency)
        let original = note("1 L Milk 250, 6 eggs for 170")
        let before = try await store.saveJournalEntries(original, entries: entries(original))
        let input = note("Milk 260 at Shop B, Eggs ?, 1 L Milk 200")
        let parsed = try entries(input)
        XCTAssertEqual(QuantityReminder.missing(in: parsed, snapshot: before).map(\.id), [0, 1])
        for invalid in [[2: "20 L"], [44: "2 L"], [-1: "1 L"], [0: "one"], [0: "0 L"]] {
            do {
                _ = try await store.saveJournalEntries(input, entries: parsed, quantities: invalid)
                XCTFail("Expected invalid input to leave the live snapshot alone")
            } catch EntryError.invalidQuantity {}
            let current = try await store.snapshot()
            XCTAssertEqual(current, before)
        }
        let choices = [0: "2 L", 1: "12 pcs"]
        let after = try await store.saveJournalEntries(input, entries: parsed, quantities: choices)
        let retry = try await store.saveJournalEntries(input, entries: parsed, quantities: choices)
        XCTAssertEqual(after, retry)
        XCTAssertTrue(before.purchases.allSatisfy(after.purchases.contains))
        XCTAssertEqual(try after.totals(on: input.day), [currency: 88_000])
        XCTAssertEqual(after.purchases.first { $0.shop == "Shop B" }?.quantity, "2 L")
        XCTAssertEqual(after.waitingForPrice.first?.quantity, "12 pcs")
        XCTAssertEqual(after.messages.first { $0.id == input.id }?.parts.compactMap(\.evidence), parsed)
        let skipped = note("Milk 300")
        let unmeasured = try await store.saveJournalEntries(skipped, entries: entries(skipped))
        let saved = try XCTUnwrap(unmeasured.purchases.first { $0.amountMinor == 30_000 })
        XCTAssertNil(saved.quantity)
        let data = try await store.archive()
        let restored = try LedgerStore(url: folder.appendingPathComponent("empty.sqlite"))
        let copy = try await restored.restoreArchive(data)
        XCTAssertEqual(copy, unmeasured)
        await restored.close()
        await store.close()
    }
    #endif
}
