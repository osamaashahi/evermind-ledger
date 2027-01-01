#if canImport(SQLite3)
import Foundation
import XCTest
@testable import Evermind

final class JournalArchiveTests: XCTestCase {
    private let usd = LedgerCurrency(code: "USD", scale: 2)
    private let yen = LedgerCurrency(code: "JPY", scale: 0)
    private let format = AmountFormat(locale: Locale(identifier: "en_US"))
    private let day = "2026-03-01"

    private func location() -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder.appendingPathComponent("payments.sqlite")
    }

    private func input(_ text: String, currency: LedgerCurrency? = nil, chat: UUID = LedgerChat.originalID) -> ChatInput {
        ChatInput(text: text, day: day, format: format, currency: currency, chatID: chat)
    }

    func testDaybookSavesExactlyWhatWasShownAndNeverDuplicates() async throws {
        let url = location()
        let store = try LedgerStore(url: url)
        let first = input("Bought 2L milk for 410 and bread for 150")
        guard case .entries(let parsed) = ConversationParser.journalRoute(first, known: []) else {
            return XCTFail("Expected a direct save")
        }
        XCTAssertEqual(parsed.map(\.item), ["milk", "bread"])
        do {
            _ = try await store.saveJournalEntries(first, entries: [parsed[0]])
            XCTFail("An incomplete preview must not commit")
        } catch LedgerError.conflict {}
        let empty = try await store.snapshot()
        XCTAssertTrue(empty.messages.isEmpty)
        let pending = try await store.saveJournalEntries(first, entries: parsed)
        XCTAssertEqual(pending.pending.count, 2)
        let saved = try await store.confirmCurrency(usd)
        XCTAssertEqual(saved.purchases.map(\.amountMinor).sorted(), [15000, 41000])
        let replay = try await store.saveJournalEntries(first, entries: parsed)
        XCTAssertEqual(saved, replay)
        for value in ["Bus pass 4, Tea ?", "I paid 8 for coffee", "2L water 25", "Tea leaves 5"] {
            let entry = input(value, currency: usd)
            guard case .entries(let list) = ConversationParser.journalRoute(entry, known: []) else {
                return XCTFail(value)
            }
            _ = try await store.saveJournalEntries(entry, entries: list)
        }
        await store.close()
        let reopened = try LedgerStore(url: url)
        let restored = try await reopened.snapshot()
        XCTAssertEqual(restored.purchases.count, 6)
        XCTAssertEqual(restored.waitingForPrice.map(\.item), ["Tea"])
        XCTAssertFalse(restored.messages.contains(where: \.unfinished))
        let copy = try LedgerStore(url: location())
        let archive = try await reopened.archive()
        let recovered = try await copy.restoreArchive(archive)
        XCTAssertEqual(restored, recovered)
    }

    func testBareItemNeedsNeitherPriceNorCurrencyOnFirstLaunch() async throws {
        let store = try LedgerStore(url: location())
        let request = input("milk")
        guard case .entries(let entries) = ConversationParser.journalRoute(request, known: []) else {
            return XCTFail("Expected an unpriced item")
        }
        let saved = try await store.saveJournalEntries(request, entries: entries)
        XCTAssertEqual(saved.waitingForPrice.map(\.item), ["milk"])
        XCTAssertTrue(saved.pending.isEmpty)
        XCTAssertNil(saved.currency)
        XCTAssertEqual(try saved.totals(on: day), [:])
        XCTAssertEqual(saved.messages.first?.state, .posted)
    }

    func testImplicitPendingListSavesAtomicallyAndAcceptsPricesAfterRestore() async throws {
        let store = try LedgerStore(url: location())
        let request = input("Milk\nBread 150 USD\nEggs")
        guard case .entries(let entries) = ConversationParser.journalRoute(request, known: []) else {
            return XCTFail("Expected two unpriced items and one payment")
        }
        let invalid = input("Milk\nBread 150 USD\nRefund 5")
        do {
            _ = try await store.saveJournalEntries(invalid, entries: entries)
            XCTFail("An invalid line cannot be ignored")
        } catch LedgerError.conflict {}
        let empty = try await store.snapshot()
        XCTAssertTrue(empty.messages.isEmpty)
        let pending = try await store.saveJournalEntries(request, entries: entries)
        XCTAssertEqual(pending.pending.map(\.item), ["Bread"])
        XCTAssertEqual(pending.messages.currencyHint(for: pending.pending), usd)
        XCTAssertEqual(pending.waitingForPrice.map(\.item), ["Milk", "Eggs"])
        let saved = try await store.confirmCurrency(usd)
        XCTAssertEqual(try saved.totals(on: day), [usd: 15000])
        let replay = try await store.saveJournalEntries(request, entries: entries)
        XCTAssertEqual(replay, saved)

        let copy = try LedgerStore(url: location())
        let restored = try await copy.restoreArchive(store.archive())
        XCTAssertEqual(restored, saved)
        let milk = try XCTUnwrap(restored.waitingForPrice.first)
        let priced = try await copy.answer(PriceReply(part: milk, amount: "250", format: format))
        XCTAssertEqual(try priced.totals(on: day), [usd: 40000])
        XCTAssertEqual(priced.waitingForPrice.map(\.item), ["Eggs"])
    }

    func testAskIsReadOnlyAndIndependentOfPreviousQuestions() async throws {
        let store = try LedgerStore(url: location())
        _ = try await store.send(input("Coffee 7, Tea 3"))
        _ = try await store.confirmCurrency(usd)
        let before = try await store.send(input("How much did I spend on tea?", currency: usd))
        let standalone = ConversationParser.lookup(input("How much did I spend today?", currency: usd), known: [])
        let result = try await store.spending(standalone)
        XCTAssertEqual(result.purchases.map(\.amountMinor).sorted(), [300, 700])
        for phrase in ["Tea 50", "I paid 3 for milk", "And yesterday?", "What about it?"] {
            XCTAssertEqual(ConversationParser.lookup(input(phrase, currency: usd), known: []), .clarification, phrase)
        }
        let after = try await store.snapshot()
        XCTAssertEqual(after, before)
        for value in ["Sam paid 14 for tea", "Bought milk and bread for 9", "Just spent 4.75 on a latte.",
                      "Coffee 4 EUR", "I owe 12", "Coffee 1.234", "Coffee 3, tea 2.001"] {
            if case .entries = ConversationParser.journalRoute(input(value, currency: usd), known: []) {
                XCTFail("Unexpected direct save for \(value)")
            }
        }
    }

    func testHistoryAcrossCurrenciesChatsAndReopen() async throws {
        let original = try LedgerStore(url: location())
        _ = try await original.send(input("Tea 5, bread ?"))
        let snapshot = try await original.confirmCurrency(usd)
        let tea = try XCTUnwrap(snapshot.purchases.first)
        let question = input("How much did I spend today?", currency: usd)
        _ = try await original.send(question)
        let draft = PurchaseDraft(id: UUID(), item: "Tea", amount: "8.95", format: format, paidDay: day, quantity: "1 L")
        _ = try await original.edit(draft, replacing: tea)
        let chat = try await original.newChat().activeChatID
        _ = try await original.renameChat(chat, title: "Trip")
        _ = try await original.setDefaultCurrency(yen)
        let expected = try await original.send(input("Rice 100", currency: yen, chat: chat))
        let data = try await original.archive()
        let url = location()
        let other = try LedgerStore(url: url)
        let restored = try await other.restoreArchive(data)
        XCTAssertEqual(restored, expected)
        await other.close()
        let opened = try LedgerStore(url: url)
        let after = try await opened.recoverConversation()
        XCTAssertEqual(after, expected)
        let old = try await opened.answer(for: question.id)
        XCTAssertEqual(old?.totals, [usd: 500])
        XCTAssertEqual(old?.purchases, [tea])
        let bread = try XCTUnwrap(after.waitingForPrice.first)
        let paid = try await opened.answer(PriceReply(part: bread, amount: "3", format: format))
        XCTAssertEqual(try paid.totals(on: day), [usd: 1195, yen: 100])
        let voided = try await opened.undo(XCTUnwrap(paid.purchases.first), operationID: UUID())
        XCTAssertEqual(voided.purchases.count, 2)
    }

    func testCurrencyChoiceAndRepairSurviveTransfer() async throws {
        let original = try LedgerStore(url: location())
        let pending = try await original.send(input("Apple 3.5"))
        let fresh = try LedgerStore(url: location())
        let transferred = try await fresh.restoreArchive(original.archive())
        XCTAssertEqual(pending, transferred)
        let first = try XCTUnwrap(pending.pending.first)
        let corrected = try await fresh.confirmCurrency(usd, prices: [first.id: "4.00"])
        let target = try LedgerStore(url: location())
        let resumed = try await target.restoreArchive(fresh.archive())
        XCTAssertEqual(corrected, resumed)
        let history = try await target.source(for: XCTUnwrap(resumed.purchases.first))
        XCTAssertEqual(history.first?.priorDraft, first)
    }

    func testRestoreCannotOverwriteEvenDismissedHistory() async throws {
        let original = try LedgerStore(url: location())
        let data = try await original.archive()
        let message = input("Milk 100")
        _ = try await original.send(message)
        do {
            _ = try await original.restoreArchive(data)
            XCTFail("Overwrote pending journal")
        } catch JournalFileError.notEmpty {}
        let paid = try await original.confirmCurrency(usd)
        let empty = try await original.undo(XCTUnwrap(paid.purchases.first), operationID: UUID())
        do {
            _ = try await original.restoreArchive(data)
            XCTFail("Overwrote hidden history")
        } catch JournalFileError.notEmpty {}
        let after = try await original.snapshot()
        XCTAssertEqual(after, empty)
    }

    func testCorruptAndIncompleteRestoreRollBackIncludingGuards() async throws {
        let source = try LedgerStore(url: location())
        _ = try await source.send(input("Tea 17"))
        _ = try await source.confirmCurrency(usd)
        let valid = try await source.archive()
        let archive = try JSONDecoder().decode(JournalArchive.self, from: valid)
        var bad = archive.rows
        bad["lines"] = []
        let malformed = try JSONEncoder().encode(JournalArchive(version: archive.version, rows: bad))
        let empty = try LedgerStore(url: location())
        let initial = try await empty.snapshot()
        for attempt in [Data(), valid.dropLast(), malformed] {
            do {
                _ = try await empty.restoreArchive(attempt)
                XCTFail("Invalid restore succeeded")
            } catch {}
            let unchanged = try await empty.snapshot()
            XCTAssertEqual(unchanged, initial)
        }
        let restored = try await empty.restoreArchive(valid)
        XCTAssertEqual(restored.purchases.first?.amountMinor, 1700)
    }

    func testEraseClearsSidecarsAndHistoryAndAllowsFreshStart() async throws {
        let url = location()
        let store = try LedgerStore(url: url)
        let before = try await store.send(input("Marigold 47"))
        XCTAssertFalse(before.pending.isEmpty)
        _ = try await store.confirmCurrency(usd)
        _ = try await store.send(input("How much did I spend today?", currency: usd))
        let copy = try await store.archive()
        let result = try await store.eraseJournal()
        XCTAssertTrue(result.cleaned)
        XCTAssertNil(result.snapshot.currency)
        XCTAssertTrue(result.snapshot.purchases.isEmpty)
        XCTAssertTrue(result.snapshot.messages.isEmpty)
        XCTAssertTrue(result.snapshot.knownNames.isEmpty)
        for path in [url.path, url.path + "-wal", url.path + "-shm"] where FileManager.default.fileExists(atPath: path) {
            let contents = try Data(contentsOf: URL(fileURLWithPath: path))
            XCTAssertNil(contents.range(of: Data("Marigold".utf8)))
        }
        await store.close()
        let reopened = try LedgerStore(url: url)
        let after = try await reopened.snapshot()
        XCTAssertEqual(after, result.snapshot)
        let restored = try await reopened.restoreArchive(copy)
        XCTAssertEqual(restored.purchases.first?.item, "Marigold")
    }

    func testJournalFilterPreservesSelectedDayAndKeepsTodaySeparate() throws {
        let selected = SpendingFilter(journalDay: "2024-02-29", today: "2024-03-06")
        XCTAssertEqual(selected.period, .range)
        XCTAssertEqual(selected.day, "2024-03-06")
        XCTAssertEqual(try selected.query(), SpendingQuery(items: .all, from: "2024-02-29", until: "2024-03-01"))
        XCTAssertEqual(SpendingFilter(journalDay: day, today: day).period, .day)
    }

    func testLatePriceCannotMakeAnOlderEntryTheLatestPurchase() async throws {
        let store = try LedgerStore(url: location())
        let pending = try await store.addUnpriced(input("1 L Milk ?"), item: "Milk", quantity: "1 L")
        let part = try XCTUnwrap(pending.waitingForPrice.first)
        try await Task.sleep(for: .milliseconds(15))
        let newer = PurchaseDraft(id: UUID(), item: "Milk", amount: "4", format: format, paidDay: day, quantity: "1 L")
        _ = try await store.submit(newer)
        _ = try await store.confirmCurrency(usd)
        let final = try await store.answer(PriceReply(part: part, amount: "5", format: format))
        let latest = try await store.spending(SpendingQuery(items: .named(["Milk"]), metric: .latest))
        let rates = try await store.spending(SpendingQuery(items: .named(["Milk"]), metric: .unitPrice))
        XCTAssertEqual(latest.purchases.first?.id, newer.id)
        XCTAssertEqual(rates.purchases.map(\.amountMinor), [400, 500])
        XCTAssertEqual(LedgerPriceSeries.groups(in: final).first?.latest.purchase.id, newer.id)
    }

    func testCSVUsesExactAmountsAndEscapesSpreadsheetFormulas() {
        func purchase(_ item: String, _ amount: Int64, _ currency: LedgerCurrency) -> Purchase {
            Purchase(id: UUID(), lineID: UUID(), revision: 1, item: item, amountMinor: amount,
                     currency: currency, paidDay: day)
        }
        let rows = [purchase("Coffee, \"hot\"", 3, usd), purchase(" =1+1", 17, yen),
                    purchase("麵", Int64.max, usd)]
        let snapshot = LedgerSnapshot(currency: usd, purchases: rows, pending: [])
        XCTAssertEqual(String(decoding: snapshot.purchasesCSV(), as: UTF8.self),
                       "Date,Item,Quantity,Shop,Variety,Currency,Amount,Category\r\n" +
                       "\(day),\"Coffee, \"\"hot\"\"\",\"\",\"\",\"\",USD,0.03,Dining\r\n" +
                       "\(day),\"' =1+1\",\"\",\"\",\"\",JPY,17,Other\r\n" +
                       "\(day),\"麵\",\"\",\"\",\"\",USD,92233720368547758.07,Other\r\n")
    }

    @MainActor
    func testReplacingJournalResetsSessionAndRejectsStaleRestore() async throws {
        let url = location()
        let store = try LedgerStore(url: url)
        let session = LedgerSession { store }
        await session.load()
        try await session.apply(.send(input("Coffee 25")))
        let before = session.generation
        let data = try await store.archive()
        do {
            try await session.replaceJournal(.restore(data))
            XCTFail("Restore must not replace history")
        } catch JournalFileError.notEmpty {}
        XCTAssertEqual(before, session.generation)
        XCTAssertFalse(session.isBusy)
        try await session.replaceJournal(.erase)
        XCTAssertNotEqual(before, session.generation)
        XCTAssertEqual(session.snapshot?.pending.count, 0)
        try await session.replaceJournal(.restore(data))
        XCTAssertEqual(session.snapshot?.pending.count, 1)
        session.lock()
        do {
            try await session.replaceJournal(.erase)
            XCTFail("Locked ledger must reject writes")
        } catch LedgerError.unavailable {}
    }

    func testErasingAnOpenPricePreservesSiblingsAndRemovesPriorAnswers() async throws {
        let file = location()
        let store = try LedgerStore(url: file)
        let line = input("Marigold ?, Bread 100, Tea ?")
        _ = try await store.send(line)
        let initial = try await store.confirmCurrency(usd)
        let flower = try XCTUnwrap(initial.waitingForPrice.first { $0.item == "Marigold" })
        let dependent = input("How much did I spend today?", currency: usd)
        _ = try await store.send(dependent)
        let unrelated = input("How much did I spend on bread today?", currency: usd)
        _ = try await store.send(unrelated)
        let (remaining, cleaned) = try await store.eraseEntries([], pending: [flower])
        XCTAssertTrue(cleaned)
        XCTAssertEqual(remaining.waitingForPrice.map(\.item), ["Tea"])
        XCTAssertEqual(remaining.purchases, initial.purchases)
        XCTAssertFalse(remaining.messages.contains { $0.id == dependent.id })
        let saved = try await store.answer(for: unrelated.id)
        XCTAssertEqual(saved?.totals, [usd: 10000])
        let data = try await store.archive()
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertFalse(text.lowercased().contains("marigold"))
        XCTAssertFalse(text.contains(flower.id.uuidString))
        for path in [file.path, file.path + "-wal"] where FileManager.default.fileExists(atPath: path) {
            let bytes = try Data(contentsOf: URL(fileURLWithPath: path))
            XCTAssertNil(bytes.range(of: Data("Marigold".utf8)))
        }
        let copy = try LedgerStore(url: location())
        let restored = try await copy.restoreArchive(data)
        XCTAssertEqual(restored, remaining)
        let tea = try XCTUnwrap(restored.waitingForPrice.first)
        let paid = try await copy.answer(PriceReply(part: tea, amount: "20", format: format))
        XCTAssertEqual(try paid.totals(on: day), [usd: 12000])
    }

    func testErasingDraftRemovesLabelAndEvidenceButKeepsSiblingCurrency() async throws {
        let store = try LedgerStore(url: location())
        let line = input("Saffron tea 743 EUR, Bread 2, Milk ?")
        guard case .entries(let items) = ConversationParser.journalRoute(line, known: [])
        else { return XCTFail("Expected a list with one currency hint") }
        let waiting = try await store.saveJournalEntries(line, entries: items)
        let tea = try XCTUnwrap(waiting.pending.first { $0.item == "Saffron tea" })
        XCTAssertTrue(waiting.knownNames.contains("saffron tea"))
        let remaining = try await store.eraseDraft(tea).snapshot
        XCTAssertFalse(remaining.knownNames.contains("saffron tea"))
        XCTAssertEqual(remaining.currentChatTitle, "Bread, Milk")
        XCTAssertEqual(remaining.pending.map(\.item), ["Bread"])
        XCTAssertEqual(remaining.waitingForPrice.map(\.item), ["Milk"])
        let data = try await store.archive()
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertFalse(text.lowercased().contains("saffron"))
        XCTAssertFalse(text.contains(tea.id.uuidString))
        let copy = try LedgerStore(url: location())
        let restored = try await copy.restoreArchive(data)
        XCTAssertEqual(restored, remaining)
        let eur = try XCTUnwrap(LedgerCurrency.lookup("EUR"))
        XCTAssertEqual(restored.messages.currencyHint(for: restored.pending), eur)
        do {
            _ = try await copy.confirmCurrency(usd)
            XCTFail("Deleting a sibling cannot silently change the list currency")
        } catch LedgerError.currency {}
        let paid = try await copy.confirmCurrency(eur)
        XCTAssertEqual(try paid.totals(on: day), [eur: 200])
        do {
            _ = try await copy.eraseDraft(XCTUnwrap(restored.pending.first))
            XCTFail("A stale currency draft cannot delete a confirmed purchase")
        } catch LedgerError.conflict {}
    }

    func testErasingReviewRemovesPredictionAndCannotRemoveAConfirmedPurchase() async throws {
        let store = try LedgerStore(url: location())
        let request = input("Just spent 4.75 on a latte.")
        let start = try await store.send(request, suggest: true)
        let token = try XCTUnwrap(start.messages.first?.suggestionAttempt)
        let prediction = V13Prediction(ready: true, event: true, readyScore: 0.9664286129248263,
            intent: "purchase", item: .init(start: 21, end: 26), paid: .init(start: 11, end: 15))
        let proposal = try await store.finishSuggestion(request.id, attempt: token, prediction: prediction)
        XCTAssertEqual(proposal.messages.first?.prediction, prediction)
        let review = try XCTUnwrap(start.messages.first)
        let erased = try await store.eraseReview(review)
        XCTAssertTrue(erased.snapshot.messages.isEmpty)
        XCTAssertEqual(erased.snapshot.currentChatTitle, "New chat")
        let data = try await store.archive()
        let archive = try JSONDecoder().decode(JournalArchive.self, from: data)
        for name in ["chat_messages", "chat_parts", "receipts", "confirmed_labels"] {
            XCTAssertEqual(archive.rows[name]?.count, 0)
        }
        let copy = try LedgerStore(url: location())
        let restored = try await copy.restoreArchive(data)
        XCTAssertEqual(restored, erased.snapshot)
        let candidate = try await store.send(input("I paid 3 for coffee"))
        let stale = try XCTUnwrap(candidate.messages.first)
        let approved = try await store.confirmProposal(XCTUnwrap(stale.proposal))
        do {
            _ = try await store.eraseReview(stale)
            XCTFail("A completed review must reject stale deletion")
        } catch LedgerError.conflict {}
        let reloaded = try await store.snapshot()
        XCTAssertEqual(reloaded, approved)
    }

    func testErasingOneLineRemovesHistoryAndAnswersButKeepsSiblings() async throws {
        let url = location()
        let store = try LedgerStore(url: url)
        let line = input("Marigold 200, Bread 100, Tea ?")
        _ = try await store.send(line)
        let original = try await store.confirmCurrency(usd)
        let flower = try XCTUnwrap(original.purchases.first { $0.item == "Marigold" })
        let total = input("How much did I spend today?", currency: usd)
        _ = try await store.send(total)
        let changes = PurchaseDraft(id: UUID(), item: "Tulip", amount: "190", format: format, paidDay: day)
        let edited = try await store.edit(changes, replacing: flower)
        let replacement = try XCTUnwrap(edited.purchases.first { $0.item == "Tulip" })
        let unrelated = input("How much did I spend on bread today?", currency: usd)
        _ = try await store.send(unrelated)
        do {
            _ = try await store.erasePurchase(flower)
            XCTFail("Stale revision was accepted")
        } catch LedgerError.conflict {}
        let (remaining, cleaned) = try await store.erasePurchase(replacement)
        XCTAssertTrue(cleaned)
        XCTAssertEqual(remaining.purchases.map(\.item), ["Bread"])
        XCTAssertEqual(remaining.waitingForPrice.map(\.item), ["Tea"])
        XCTAssertTrue(remaining.editHistory.isEmpty)
        XCTAssertFalse(remaining.messages.contains { $0.id == total.id })
        let saved = try await store.answer(for: unrelated.id)
        XCTAssertEqual(saved?.totals, [usd: 10000])
        let archive = try await store.archive()
        let text = String(decoding: archive, as: UTF8.self).lowercased()
        XCTAssertFalse(text.contains("marigold"))
        XCTAssertFalse(text.contains("tulip"))
        let other = try LedgerStore(url: location())
        let after = try await other.restoreArchive(archive)
        XCTAssertEqual(after, remaining)
        let tea = try XCTUnwrap(after.waitingForPrice.first)
        let priced = try await other.answer(PriceReply(part: tea, amount: "22", format: format))
        XCTAssertEqual(try priced.totals(on: day), [usd: 12200])
    }

    func testErasingAnotherPurchaseWithTheSameLabelKeepsUnrelatedAnswer() async throws {
        let store = try LedgerStore(url: location())
        _ = try await store.send(input("Tea 5"))
        _ = try await store.confirmCurrency(usd)
        let question = input("How much did I spend on tea today?", currency: usd)
        _ = try await store.send(question)
        let later = try await store.send(input("Tea 8", currency: usd))
        let second = try XCTUnwrap(later.purchases.first { $0.amountMinor == 800 })
        let result = try await store.erasePurchase(second)
        XCTAssertEqual(result.snapshot.purchases.count, 1)
        let saved = try await store.answer(for: question.id)
        XCTAssertEqual(saved?.totals, [usd: 500])
    }

    func testErasingLinkedPriceAndCurrencyRepairLeavesNoReceipt() async throws {
        let store = try LedgerStore(url: location())
        let original = try await store.send(input("Marigold ?"))
        let part = try XCTUnwrap(original.waitingForPrice.first)
        let price = input("123.555")
        _ = try await store.send(price)
        let reply = PriceReply(part: part, amount: price.text, format: format, numberMessage: price.id)
        _ = try await store.answer(reply)
        let corrected = try await store.confirmCurrency(usd, prices: [reply.id: "123.55"])
        let result = try await store.erasePurchase(XCTUnwrap(corrected.purchases.first))
        XCTAssertTrue(result.snapshot.messages.isEmpty)
        let data = try await store.archive()
        let archive = try JSONDecoder().decode(JournalArchive.self, from: data)
        for table in ["receipts", "discarded", "revisions", "lines", "chat_parts", "chat_messages"] {
            XCTAssertEqual(archive.rows[table]?.count, 0)
        }
    }

    #if canImport(CryptoKit)
    func testEncryptedBackupAuthenticatesFileAndKey() async throws {
        let source = try LedgerStore(url: location())
        let original = try await source.send(input("Coffee 7"))
        let backup = try await source.backup()
        let other = try await source.backup()
        XCTAssertNotEqual(backup.key, other.key)
        XCTAssertThrowsError(try JournalBackup.open(file: backup.file, key: other.key))
        var changed = backup.file
        changed[changed.endIndex - 1] ^= 1
        XCTAssertThrowsError(try JournalBackup.open(file: changed, key: backup.key))
        XCTAssertThrowsError(try JournalBackup.open(file: backup.file.dropLast(), key: backup.key))
        let target = try LedgerStore(url: location())
        let data = try JournalBackup.open(file: backup.file, key: backup.key)
        let result = try await target.restoreArchive(data)
        XCTAssertEqual(result, original)
    }
    #endif
}
#endif
