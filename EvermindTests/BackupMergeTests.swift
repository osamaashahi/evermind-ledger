#if canImport(SQLite3)
import Foundation
import XCTest
@testable import Evermind

final class BackupMergeTests: XCTestCase {
    private let day = "2027-01-01"
    private let usd = LedgerCurrency(code: "USD", scale: 2)
    private let yen = LedgerCurrency(code: "JPY", scale: 0)
    private let format = AmountFormat(locale: Locale(identifier: "en_US"))

    private func location() -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder.appendingPathComponent("merge.sqlite")
    }

    private func draft(_ item: String, _ price: String) -> PurchaseDraft {
        PurchaseDraft(id: UUID(), item: item, amount: price, format: format, paidDay: day)
    }

    func testMergePreservesBothEditHistoriesAndLocalSettingsAndAnswers() async throws {
        let source = try LedgerStore(url: location())
        var milk = draft("Milk", "25")
        milk.shop = "West Market"
        milk.quantity = "1 L"
        milk.variety = "Whole"
        _ = try await source.submit(milk)
        let confirmed = try await source.confirmCurrency(usd, prices: [milk.id: "250"])
        let first = try XCTUnwrap(confirmed.purchases.first)
        var change = draft("Milk", "260")
        change.shop = "East Market"
        change.variety = milk.variety
        change.quantity = milk.quantity
        change.categoryOverride = .household
        let edited = try await source.edit(change, replacing: first)
        let file = try await source.archive()

        let url = location()
        let target = try LedgerStore(url: url)
        _ = try await target.chooseInitialCurrency(yen)
        let tea = try await target.submit(draft("Tea", "120"))
        _ = try await target.edit(draft("Tea", "130"), replacing: XCTUnwrap(tea.purchases.first))
        let question = ChatInput(text: "How much did I spend today?", day: day, format: format, currency: yen)
        _ = try await target.send(question)
        let answer = try await target.answer(for: question.id)
        XCTAssertEqual(answer?.totals, [yen: 130])
        let chat = try await target.newChat().activeChatID
        let before = try await target.renameChat(chat, title: "Local")
        let originalRows = try await target.archive()
        let preview = try await target.previewMerge(file)
        XCTAssertEqual(preview.expenses, 1)
        XCTAssertEqual(preview.pending, 0)
        let afterPreview = try await target.archive()
        XCTAssertEqual(afterPreview, originalRows)

        let merged = try await target.mergeBackup(file, expected: preview)
        XCTAssertEqual(merged.currency, yen)
        XCTAssertEqual(merged.activeChatID, chat)
        XCTAssertEqual(merged.chats, before.chats)
        XCTAssertEqual(try merged.totals(on: day), [yen: 130, usd: 26_000])
        let local = try XCTUnwrap(before.purchases.first)
        XCTAssertTrue(merged.purchases.contains(local))
        XCTAssertEqual(merged.editHistory[local.id], before.editHistory[local.id])
        let imported = try XCTUnwrap(merged.purchases.first { $0.id == first.id })
        XCTAssertEqual(imported.categoryOverride, .household)
        XCTAssertEqual(merged.recordedMS[first.id], edited.recordedMS[first.id])
        XCTAssertEqual(merged.editHistory[first.id]?.map(\.amountMinor), [25_000])
        let history = try await target.source(for: imported)
        XCTAssertEqual(history.first?.draft, change)
        XCTAssertEqual(history.last?.draft.shop, milk.shop)
        XCTAssertEqual(history.last?.priorDraft, milk)
        await target.close()

        let reopened = try LedgerStore(url: url)
        let afterRestart = try await reopened.snapshot()
        XCTAssertEqual(afterRestart, merged)
        let oldAnswer = try await reopened.answer(for: question.id)
        XCTAssertEqual(oldAnswer, answer)
        let repeated = try await reopened.previewMerge(file)
        XCTAssertEqual(repeated.expenses + repeated.pending, 0)
        XCTAssertEqual(repeated.duplicates, 1)
        let copy = try LedgerStore(url: location())
        let restored = try await copy.restoreArchive(reopened.archive())
        XCTAssertEqual(restored, merged)
    }

    func testMixedPurchaseAndPendingRetainCurrencyAndNeverReplayAfterPricing() async throws {
        let source = try LedgerStore(url: location())
        let input = ChatInput(text: "Tea 5, Bread ?", day: day, format: format)
        _ = try await source.send(input)
        let paid = try await source.confirmCurrency(usd)
        let card = try XCTUnwrap(paid.waitingForPrice.first)
        let details = PendingItemDetails(item: "Bread", quantity: "2 pcs", paidDay: day,
                                         shop: "Corner Shop", variety: "Brown")
        _ = try await source.editPending(card, details: details)
        let file = try await source.archive()
        let target = try LedgerStore(url: location())
        _ = try await target.chooseInitialCurrency(yen)
        let preview = try await target.previewMerge(file)
        XCTAssertEqual(preview.expenses, 1)
        XCTAssertEqual(preview.pending, 1)
        let merged = try await target.mergeBackup(file, expected: preview)
        XCTAssertEqual(try merged.totals(on: day), [usd: 500])
        let bread = try XCTUnwrap(merged.waitingForPrice.first)
        XCTAssertEqual(bread.id, card.id)
        XCTAssertEqual(bread.quantity, details.quantity)
        XCTAssertEqual(bread.shop, details.shop)
        XCTAssertEqual(bread.variety, details.variety)
        let repeated = try await target.previewMerge(file)
        XCTAssertEqual(repeated.expenses + repeated.pending, 0)
        let priced = try await target.answer(PriceReply(part: bread, amount: "4", format: format))
        XCTAssertEqual(priced.currency, yen)
        XCTAssertEqual(try priced.totals(on: day), [usd: 900])
        XCTAssertTrue(priced.waitingForPrice.isEmpty)
        let afterPrice = try await target.previewMerge(file)
        XCTAssertEqual(afterPrice.expenses + afterPrice.pending, 0)
        let unchanged = try await target.snapshot()
        XCTAssertEqual(unchanged, priced)
    }

    func testOlderBackupKeepsLocalEditsAndPreservesDistinctIdenticalPurchases() async throws {
        let source = try LedgerStore(url: location())
        _ = try await source.chooseInitialCurrency(usd)
        let original = try await source.submit(draft("Milk", "250"))
        let milk = try XCTUnwrap(original.purchases.first)
        _ = try await source.submit(draft("Tea", "5"))
        let target = try LedgerStore(url: location())
        _ = try await target.restoreArchive(source.archive())
        _ = try await target.edit(draft("Milk", "260"), replacing: milk)
        let local = try await target.submit(draft("Coffee", "8"))
        _ = try await source.submit(draft("Tea", "5"))
        let file = try await source.archive()
        let preview = try await target.previewMerge(file)
        XCTAssertEqual(preview.expenses, 1)
        XCTAssertEqual(preview.duplicates + preview.conflicts, 2)
        let merged = try await target.mergeBackup(file, expected: preview)
        XCTAssertTrue(local.purchases.allSatisfy(merged.purchases.contains))
        XCTAssertEqual(merged.editHistory[milk.id], [milk])
        XCTAssertEqual(merged.purchases.filter { $0.item == "Tea" }.count, 2)
        XCTAssertEqual(try merged.totals(on: day), [usd: 27_800])
        let again = try await target.previewMerge(file)
        XCTAssertEqual(again.expenses + again.pending, 0)
    }

    func testRestoringDeletedSiblingKeepsRedactedParentAndOtherDetails() async throws {
        let target = try LedgerStore(url: location())
        let input = ChatInput(text: "Milk 250, Bread 100, Tea ?", day: day, format: format)
        _ = try await target.send(input)
        let original = try await target.confirmCurrency(usd)
        let file = try await target.archive()
        let bread = try XCTUnwrap(original.purchases.first { $0.item == "Bread" })
        let remaining = try await target.erasePurchase(bread).snapshot
        let tea = try XCTUnwrap(remaining.waitingForPrice.first)
        let correction = PendingItemDetails(item: "Tea", quantity: "2 pcs", paidDay: day, shop: "Local")
        let local = try await target.editPending(tea, details: correction)
        let redacted = try XCTUnwrap(local.messages.first?.input)
        XCTAssertNotEqual(redacted.text, input.text)

        let preview = try await target.previewMerge(file)
        XCTAssertEqual(preview.expenses, 1)
        XCTAssertEqual(preview.pending, 0)
        XCTAssertEqual(preview.duplicates + preview.conflicts, 2)
        let merged = try await target.mergeBackup(file, expected: preview)
        XCTAssertEqual(merged.messages.map(\.input), [redacted])
        XCTAssertEqual(merged.messages.first?.parts.map(\.item), ["Milk", "Bread", "Tea"])
        XCTAssertEqual(merged.waitingForPrice, local.waitingForPrice)
        XCTAssertTrue(local.purchases.allSatisfy(merged.purchases.contains))
        XCTAssertEqual(try merged.totals(on: day), [usd: 35_000])
        let again = try await target.previewMerge(file)
        XCTAssertEqual(again.expenses + again.pending, 0)
    }

    func testUnboundDraftAndReviewRemainPendingUntilConfirmedAndCannotReturn() async throws {
        let source = try LedgerStore(url: location())
        _ = try await source.submit(draft("Tea", "5"))
        let request = ChatInput(text: "I paid 3 for coffee", day: day, format: format)
        let incoming = try await source.send(request)
        XCTAssertEqual(incoming.messages.first?.state, .review)
        let file = try await source.archive()
        let target = try LedgerStore(url: location())
        let local = try await target.submit(draft("Rice", "7"))
        let preview = try await target.previewMerge(file)
        XCTAssertEqual(preview.expenses, 0)
        XCTAssertEqual(preview.pending, 2)
        let merged = try await target.mergeBackup(file, expected: preview)
        XCTAssertEqual(merged.pending, local.pending + incoming.pending)
        XCTAssertEqual(merged.pendingCount, 3)
        XCTAssertTrue(merged.purchases.isEmpty)
        XCTAssertNil(merged.currency)
        let repeated = try await target.previewMerge(file)
        XCTAssertEqual(repeated.duplicates, 2)
        XCTAssertEqual(repeated.pending, 0)
        let confirmed = try await target.confirmCurrency(usd)
        let proposal = try XCTUnwrap(confirmed.messages.first?.proposal)
        let final = try await target.confirmProposal(proposal)
        XCTAssertEqual(try final.totals(on: day), [usd: 1_500])
        XCTAssertEqual(final.pendingCount, 0)
        let old = try await target.previewMerge(file)
        XCTAssertEqual(old.expenses + old.pending, 0)
        let replay = try await target.mergeBackup(file, expected: old)
        XCTAssertEqual(replay, final)
    }

    func testUnconfirmedDollarAndEuroDraftsCannotShareOneCurrencyChoice() async throws {
        let target = try LedgerStore(url: location())
        let source = try LedgerStore(url: location())
        let local = try await target.send(ChatInput(text: "Tea 5 USD", day: day, format: format))
        let incoming = try await source.send(ChatInput(text: "Bread 8 EUR", day: day, format: format))
        XCTAssertEqual(local.messages.currencyHint(for: local.pending), usd)
        XCTAssertEqual(incoming.messages.currencyHint(for: incoming.pending)?.code, "EUR")
        let file = try await source.archive()
        let preview = try await target.previewMerge(file)
        XCTAssertEqual(preview.expenses + preview.pending, 0)
        XCTAssertEqual(preview.conflicts, 1)
        let unchanged = try await target.mergeBackup(file, expected: preview)
        XCTAssertEqual(unchanged, local)
        let confirmed = try await target.confirmCurrency(usd)
        XCTAssertEqual(try confirmed.totals(on: day), [usd: 500])
    }

    func testInvalidFileOrStalePreviewCannotWriteAnything() async throws {
        let source = try LedgerStore(url: location())
        _ = try await source.chooseInitialCurrency(usd)
        let tea = draft("Tea", "5")
        _ = try await source.submit(tea)
        let sourceRows = try await source.submit(draft("Milk", "9"))
        let valid = try await source.archive()
        let target = try LedgerStore(url: location())
        _ = try await target.chooseInitialCurrency(usd)
        let preview = try await target.previewMerge(valid)
        XCTAssertEqual(preview.expenses, 2)
        _ = try await target.submit(tea)
        let before = try await target.archive()
        do {
            _ = try await target.mergeBackup(valid, expected: preview)
            XCTFail("An expense arrived since the preview. Require another preview.")
        } catch {}
        let current = try await target.previewMerge(valid)
        XCTAssertEqual(current.expenses, 1)
        let milk = try XCTUnwrap(sourceRows.purchases.first { $0.item == "Milk" })
        _ = try await source.edit(draft("Milk", "99"), replacing: milk)
        let otherFile = try await source.archive()
        do {
            _ = try await target.mergeBackup(otherFile, expected: current)
            XCTFail("An equally sized import from a different backup needs its own preview.")
        } catch {}
        var rows = try JSONDecoder().decode(JournalArchive.self, from: valid).rows
        rows["lines"] = []
        let malformed = try JSONEncoder().encode(JournalArchive(version: JournalArchive.schema, rows: rows))
        for file in [Data(), valid.dropLast(), malformed] {
            do {
                _ = try await target.previewMerge(file)
                XCTFail("Invalid file produced a preview.")
            } catch {}
            do {
                _ = try await target.mergeBackup(file, expected: current)
                XCTFail("A valid preview cannot authorize a different, damaged backup.")
            } catch {}
        }
        let after = try await target.archive()
        XCTAssertEqual(after, before)
    }

    func testFailurePartwayThroughMergeRollsBackAndAllowsRetry() async throws {
        let source = try LedgerStore(url: location())
        _ = try await source.send(ChatInput(text: "Onions 340, Flour 280, Bread ?", day: day, format: format))
        _ = try await source.confirmCurrency(usd)
        let file = try await source.archive()
        let url = location()
        let target = try LedgerStore(url: url)
        _ = try await target.chooseInitialCurrency(yen)
        _ = try await target.submit(draft("Rice", "75"))
        let before = try await target.archive()
        let preview = try await target.previewMerge(file)
        XCTAssertEqual(preview.expenses, 2)
        XCTAssertEqual(preview.pending, 1)
        let observer = try SQLiteDatabase.open(at: url)
        try observer.script("""
            CREATE TRIGGER fail_second_merge_line BEFORE INSERT ON lines
            WHEN (SELECT count(*) FROM lines) = 2
            BEGIN SELECT RAISE(ABORT,'synthetic merge failure'); END;
            """)
        do {
            _ = try await target.mergeBackup(file, expected: preview)
            XCTFail("The second insert must fail.")
        } catch LedgerError.storage(_) {}
        try observer.script("DROP TRIGGER fail_second_merge_line")
        observer.close()
        let after = try await target.archive()
        XCTAssertEqual(after, before)
        let retried = try await target.mergeBackup(file, expected: preview)
        XCTAssertEqual(try retried.totals(on: day), [yen: 75, usd: 62_000])
        XCTAssertEqual(retried.waitingForPrice.map(\.item), ["Bread"])
    }

    @MainActor
    func testImmediateLockAndReopenAfterMergeKeepsBothJournalsEntries() async throws {
        let source = try LedgerStore(url: location())
        _ = try await source.chooseInitialCurrency(usd)
        _ = try await source.submit(draft("Milk", "220"))
        let archive = try await source.archive()
        let file = location()
        let session = LedgerSession(openStore: { try LedgerStore(url: file) })
        await session.load()
        try await session.apply(.add(draft("Tea", "5")))
        try await session.apply(.confirm(usd))
        let preview = try await session.previewMerge(archive)
        try await session.mergeBackup(archive, expected: preview)
        let expected = try XCTUnwrap(session.snapshot)
        XCTAssertEqual(try expected.totals(on: day), [usd: 22_500])
        for _ in 0..<20 {
            session.lock()
            session.lock() // Repeated notifications must retain the pending close.
            XCTAssertNil(session.snapshot)
            await session.load()
            XCTAssertNil(session.unavailable)
            XCTAssertEqual(session.snapshot, expected)
        }
        session.lock()
    }

    @MainActor
    func testVerifiedFileUpdatesSessionOnlyAfterFreshPreviewAndExplicitMerge() async throws {
        let source = try LedgerStore(url: location())
        _ = try await source.chooseInitialCurrency(usd)
        _ = try await source.submit(draft("Tea", "5"))
        #if canImport(CryptoKit)
        let backup = try await source.backup()
        let file = try JournalBackup.open(file: backup.file, key: backup.key)
        #else
        let file = try await source.archive()
        #endif
        let verified = try await LedgerStore.verifyArchive(file)
        XCTAssertEqual(verified, BackupSummary(expenses: 1, pending: 0))
        let target = try LedgerStore(url: location())
        _ = try await target.chooseInitialCurrency(usd)
        let input = ChatInput(text: "Bread", day: day, format: format, currency: usd)
        let original = try await target.addUnpriced(input, item: "Bread", quantity: nil)
        let session = LedgerSession(openStore: { target })
        await session.load()
        let identity = session.journalIdentity
        let first = try await session.previewMerge(file)
        XCTAssertEqual(session.snapshot, original)

        // Changing an unpriced quantity changes neither counts nor payment revisions.
        let bread = try XCTUnwrap(original.waitingForPrice.first)
        let change = PendingItemDetails(item: bread.item, quantity: "2 pcs", paidDay: day)
        try await session.apply(.editPending(bread, change))
        let edited = session.snapshot
        do {
            try await session.mergeBackup(file, expected: first)
            XCTFail("An outdated preview must fail even if all counts match.")
        } catch {}
        XCTAssertFalse(session.isBusy)
        XCTAssertEqual(session.snapshot, edited)
        let current = try await session.previewMerge(file)
        try await session.mergeBackup(file, expected: current)
        XCTAssertEqual(session.journalIdentity, identity)
        XCTAssertEqual(session.snapshot?.waitingForPrice, edited?.waitingForPrice)
        XCTAssertEqual(session.snapshot?.purchases.map(\.item), ["Tea"])
        XCTAssertFalse(session.isBusy)
        session.lock()
        do {
            try await session.mergeBackup(file, expected: current)
            XCTFail("A locked journal cannot accept a merge.")
        } catch LedgerError.unavailable {}
    }
}
#endif
