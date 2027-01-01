#if canImport(SQLite3)
import Foundation
import XCTest
@testable import Evermind

final class ArchiveIntegrityTests: XCTestCase {
    private let usd = LedgerCurrency(code: "USD", scale: 2)
    private let eur = LedgerCurrency(code: "EUR", scale: 2)
    private let day = "2026-01-01"
    private let format = AmountFormat(locale: Locale(identifier: "en_US"))

    private func location() -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory.appendingPathComponent("journal.sqlite")
    }

    private func input(_ text: String, _ currency: LedgerCurrency? = nil) -> ChatInput {
        ChatInput(text: text, day: day, format: format, currency: currency)
    }

    private func draft(_ item: String, _ amount: String, id: UUID = UUID()) -> PurchaseDraft {
        PurchaseDraft(id: id, item: item, amount: amount, format: format, paidDay: day)
    }

    private func archive(_ rows: [String: [[SQLValue]]], version: Int64 = JournalArchive.schema) throws -> Data {
        try JSONEncoder().encode(JournalArchive(version: version, rows: rows))
    }

    private func assertInvalid(_ rows: [String: [[SQLValue]]], file: StaticString = #filePath, line: UInt = #line) async throws {
        let data = try archive(rows)
        do {
            _ = try await LedgerStore.verifyArchive(data)
            XCTFail("Verified inconsistent data", file: file, line: line)
        } catch {}
        let live = try LedgerStore(url: location())
        let original = try await live.snapshot()
        do {
            _ = try await live.restoreArchive(data)
            XCTFail("Restored inconsistent data", file: file, line: line)
        } catch {}
        let unchanged = try await live.snapshot()
        XCTAssertEqual(original, unchanged, file: file, line: line)
        let eligible = try await live.restoreEligibility()
        XCTAssertEqual(eligible, .empty, file: file, line: line)
    }

    func testCurrencyChainBindingAndSearchKeyMustAgree() async throws {
        let source = try LedgerStore(url: location())
        _ = try await source.send(input("Tea 5 EUR"))
        let first = try await source.confirmCurrency(eur)
        _ = try await source.setDefaultCurrency(usd)
        _ = try await source.edit(draft("Tea", "8"), replacing: XCTUnwrap(first.purchases.first))
        let file = try JSONDecoder().decode(JournalArchive.self, from: await source.archive())
        let valid = try await LedgerStore.verifyArchive(archive(file.rows))
        XCTAssertEqual(valid.expenses, 1, "Changing today's default must preserve historical purchases")
        var rows = file.rows
        rows["revisions"]![1][6] = .text("USD")
        try await assertInvalid(rows)
        rows["revisions"]![0][6] = .text("USD")
        try await assertInvalid(rows)
        rows = file.rows
        rows["lines"]![0][3] = .text("coffee")
        try await assertInvalid(rows)
    }

    func testInvalidPendingInputDayAndStoredNamesFailBothChecks() async throws {
        let source = try LedgerStore(url: location())
        let message = input("Tea 5, Milk ?")
        let snapshot = try await source.send(message)
        let tea = try XCTUnwrap(snapshot.pending.first)
        let file = try JSONDecoder().decode(JournalArchive.self, from: await source.archive())
        var rows = file.rows
        rows["receipts"]![0][3] = try LedgerStore.json(draft("Tea", "abc", id: tea.id))
        try await assertInvalid(rows)
        rows = file.rows
        rows["chat_messages"]![0][1] = try LedgerStore.json(ChatInput(id: message.id, text: message.text, day: "2026-02-30"))
        try await assertInvalid(rows)
        rows = file.rows
        rows["chat_parts"]![0][3] = .text("Tea\nTea")
        try await assertInvalid(rows)
        rows = file.rows
        rows["chats"]![0][1] = .text("Home\nOffice")
        try await assertInvalid(rows)
    }

    func testLegacyGroupedReceiptCanStillBeRestoredWithoutRepricing() async throws {
        let source = try LedgerStore(url: location())
        let tea = draft("Tea", "500")
        _ = try await source.submit(tea)
        _ = try await source.confirmCurrency(usd)
        let file = try JSONDecoder().decode(JournalArchive.self, from: await source.archive())
        var rows = file.rows
        let legacy = draft("Tea", "0,500", id: tea.id)
        XCTAssertThrowsError(try legacy.validate())
        rows["receipts"]![0][3] = try LedgerStore.json(legacy)
        for version: Int64 in [8, 7, 6] {
            if version < 8 { rows["pending_details"] = nil }
            let data = try archive(rows, version: version)
            let summary = try await LedgerStore.verifyArchive(data)
            XCTAssertEqual(summary.expenses, 1)
            let live = try LedgerStore(url: location())
            let restored = try await live.restoreArchive(data)
            let purchase = try XCTUnwrap(restored.purchases.first)
            XCTAssertEqual(purchase.amountMinor, 50_000)
            let erased = try await live.erasePurchase(purchase)
            XCTAssertTrue(erased.snapshot.purchases.isEmpty)
        }
    }

    func testErasingPendingCardWithPaidNamesakePreservesUnrelatedPaidAnswer() async throws {
        let url = location()
        let source = try LedgerStore(url: url)
        _ = try await source.send(input("Tea 5"))
        _ = try await source.confirmCurrency(usd)
        let unrelated = input("How much did I spend on tea today?", usd)
        _ = try await source.send(unrelated)
        let held = try await source.send(input("Tea ?", usd))
        let related = input("How much did I spend today?", usd)
        _ = try await source.send(related)
        let before = try await source.answer(for: related.id)
        XCTAssertEqual(before?.priceCards, ["Tea"])
        _ = try await source.eraseEntries([], pending: held.waitingForPrice)
        await source.close()
        let reopened = try LedgerStore(url: url)
        let other = try LedgerStore(url: location())
        let restored = try await other.restoreArchive(reopened.archive())
        XCTAssertFalse(restored.messages.contains { $0.id == related.id })
        XCTAssertEqual(restored.purchases.map(\.item), ["Tea"])
        let saved = try await other.answer(for: unrelated.id)
        XCTAssertEqual(saved?.totals, [usd: 500])
    }

    func testEditedManualPendingCardLeavesNoOriginalOrAliasInExport() async throws {
        let source = try LedgerStore(url: location())
        let note = input("Dragon fruit")
        _ = try await source.send(note, standalone: true)
        let held = try await source.review(note.id, items: [.manualPending(.init(item: "Apples", quantity: "6 pcs", paidDay: day))])
        let card = try XCTUnwrap(held.waitingForPrice.first)
        let question = input("How much did I spend on apple today?")
        _ = try await source.send(question)
        let old = try await source.answer(for: question.id)
        XCTAssertEqual(old?.priceCards, ["6 pcs Apples"])
        let changed = try await source.editPending(card, details: .init(item: "Bananas", quantity: nil, paidDay: day))
        let erased = try await source.eraseEntries([], pending: changed.waitingForPrice).snapshot
        XCTAssertTrue(erased.messages.isEmpty)
        let file = try await source.archive()
        let text = String(decoding: file, as: UTF8.self).lowercased()
        for name in ["apple", "banana", "dragon fruit"] { XCTAssertFalse(text.contains(name)) }
        let copy = try LedgerStore(url: location())
        let restored = try await copy.restoreArchive(file)
        XCTAssertEqual(restored, erased)
    }

    func testLastLivePartAlsoRemovesDiscardedSiblings() async throws {
        let source = try LedgerStore(url: location())
        let held = try await source.send(input("Tea 5, Milk ?, Rice 2"))
        let priced = try XCTUnwrap(held.pending.first { $0.item == "Rice" })
        _ = try await source.discardPending(id: priced.id)
        _ = try await source.discardCard(XCTUnwrap(held.waitingForPrice.first))
        let paid = try await source.confirmCurrency(usd)
        let erased = try await source.erasePurchase(XCTUnwrap(paid.purchases.first)).snapshot
        XCTAssertTrue(erased.messages.isEmpty)
        let state = try await source.restoreEligibility()
        XCTAssertEqual(state, .currencyOnly)
        let bytes = try await source.archive()
        let summary = try await LedgerStore.verifyArchive(bytes)
        XCTAssertEqual(summary.expenses, 0)
    }

    func testBusyReaderReportsIncompleteCleanupAfterCommittedErase() async throws {
        let url = location()
        let store = try LedgerStore(url: url)
        _ = try await store.submit(draft("Tea", "5"))
        _ = try await store.confirmCurrency(usd)
        let reader = try SQLiteDatabase.open(at: url)
        defer { reader.close() }
        try reader.script("BEGIN DEFERRED")
        XCTAssertEqual(try reader.integer("SELECT count(*) FROM receipts"), 1)
        let erased = try await store.eraseJournal()
        XCTAssertTrue(erased.snapshot.purchases.isEmpty)
        XCTAssertFalse(erased.cleaned)
        try reader.script("ROLLBACK")
        let retry = try await store.eraseJournal()
        XCTAssertTrue(retry.cleaned)
    }

    func testErasingAnOverflowOperandDropsOnlyAffectedPeriods() async throws {
        let source = try LedgerStore(url: location())
        _ = try await source.submit(draft("Large", "92233720368547758.07"))
        _ = try await source.confirmCurrency(usd)
        let result = try await source.send(input("Tea 0.01", usd))
        let request = input("How much did I spend today?", usd)
        _ = try await source.send(request)
        do {
            _ = try await source.answer(for: request.id)
            XCTFail("Expected an overflow response")
        } catch SpendingError.overflow {}
        let unrelated = try await source.submit(PurchaseDraft(id: UUID(), item: "Bread", amount: "5", format: format, paidDay: "2025-12-30"))
        let bread = try XCTUnwrap(unrelated.purchases.first { $0.item == "Bread" })
        let first = try await source.erasePurchase(bread).snapshot
        XCTAssertTrue(first.messages.contains { $0.id == request.id })
        let tea = try XCTUnwrap(result.purchases.first { $0.item == "Tea" })
        let erased = try await source.erasePurchase(tea).snapshot
        XCTAssertFalse(erased.messages.contains { $0.id == request.id })
    }
}
#endif
