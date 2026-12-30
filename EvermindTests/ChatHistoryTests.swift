#if canImport(SQLite3)
import Foundation
import XCTest
@testable import Evermind

final class ChatHistoryTests: XCTestCase {
    private let format = AmountFormat(locale: Locale(identifier: "en_US"))
    private let usd = LedgerCurrency(code: "USD", scale: 2)
    private let original = LedgerChat.originalID

    private func location() -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder.appendingPathComponent("chats.sqlite")
    }

    private func input(_ text: String, chat: UUID = LedgerChat.originalID, currency: LedgerCurrency? = nil,
                       id: UUID = UUID()) -> ChatInput {
        ChatInput(id: id, text: text, day: "2026-02-01", format: format, currency: currency, chatID: chat)
    }

    func testV4UpgradePreservesOriginalBytesAndRollsBackSafely() async throws {
        let file = location()
        let old = Array(LedgerSchema.migrations.prefix(3))
        let db = try SQLiteDatabase.open(at: file, migrations: old)
        let message = input("I bought yogurt for 150")
        let json = String(decoding: try JSONEncoder().encode(message), as: UTF8.self)
        XCTAssertFalse(json.contains("threadID"))
        try db.insert("""
            INSERT INTO chat_messages(id,input,received_ms,time_zone,state) VALUES(?,?,1,'UTC','review')
            """, [.id(message.id), .text(json)])
        db.close()
        XCTAssertThrowsError(try SQLiteDatabase.open(at: file, beforeCommit: { throw LedgerError.unavailable }))
        let rollback = try SQLiteDatabase.open(at: file, migrations: old)
        XCTAssertEqual(try rollback.integer("PRAGMA user_version"), 4)
        XCTAssertEqual(try rollback.integer("SELECT count(*) FROM sqlite_schema WHERE name='chats'"), 0)
        XCTAssertEqual(try rollback.strings("SELECT input FROM chat_messages"), [json])
        rollback.close()
        let store = try LedgerStore(url: file)
        let restored = try await store.recoverConversation()
        XCTAssertEqual(restored.currentChatMessages.map(\.input), [message])
        XCTAssertEqual(restored.chats.map(\.id), [original])
        XCTAssertEqual(restored.chatHistory().first?.pending, 1)
        XCTAssertEqual(restored.activeChatID, original)
        let approved = try await store.confirmProposal(XCTUnwrap(restored.messages.first?.proposal))
        XCTAssertEqual(approved.pending.map(\.amount), ["150"])
        await store.close()
        let check = try SQLiteDatabase.open(at: file)
        XCTAssertEqual(try check.strings("SELECT input FROM chat_messages"), [json])
        check.close()
    }

    @MainActor
    func testChatSelectionSearchRenameAndLedgerWideSpendingSurviveReopen() async throws {
        let file = location()
        let session = LedgerSession { try LedgerStore(url: file) }
        await session.load()
        try await session.apply(.send(input("Yogurt 150")))
        try await session.apply(.confirm(usd))
        try await session.apply(.send(input("Bread 30", currency: usd)))
        try await session.apply(.renameChat(original, "  Weekly   groceries  "))
        try await session.apply(.newChat())
        let second = try XCTUnwrap(session.snapshot?.activeChatID)
        XCTAssertNotEqual(original, second)
        XCTAssertEqual(session.snapshot?.currentChatMessages, [])
        XCTAssertEqual(session.snapshot?.currentChatTitle, "New chat")
        try await session.apply(.newChat())
        XCTAssertEqual(session.snapshot?.activeChatID, second)
        try await session.apply(.send(input("Coffee 10", chat: second, currency: usd)))
        try await session.apply(.send(input("How much did I spend today?", chat: second, currency: usd)))
        let state = try XCTUnwrap(session.snapshot)
        XCTAssertEqual(state.currentChatTitle, "Coffee")
        XCTAssertEqual(state.chatHistory().map(\.id), [second, original])
        XCTAssertEqual(state.chatHistory(matching: "GROC").first?.title, "Weekly groceries")
        XCTAssertEqual(state.chatHistory(matching: "yogurt").first?.preview, "Yogurt 150")
        XCTAssertEqual(state.chatHistory(matching: "bread").map(\.id), [original])
        let report = try await session.spending(XCTUnwrap(state.currentChatMessages.last?.query))
        XCTAssertEqual(report.totals, [usd: 19_000])
        XCTAssertEqual(report.purchases.count, 3)
        session.lock()
        let reopened = try LedgerStore(url: file)
        let recovered = try await reopened.recoverConversation()
        XCTAssertEqual(recovered, state)
        let back = try await reopened.selectChat(original)
        XCTAssertEqual(back.currentChatTitle, "Weekly groceries")
        XCTAssertEqual(back.currentChatMessages.map(\.input.text), ["Yogurt 150", "Bread 30"])
        let renamed = try await reopened.renameChat(original, title: "")
        XCTAssertEqual(renamed.currentChatTitle, "Yogurt")
        let moved = try await reopened.send(input("Tea 8", currency: usd))
        XCTAssertEqual(moved.chatHistory().map(\.id), [original, second])
    }

    func testPriceRepliesCannotCrossChatsEvenWithIdenticalLabels() async throws {
        let store = try LedgerStore(url: location())
        let one = try await store.send(input("Bread ?"))
        let first = try XCTUnwrap(one.chatWaitingForPrice.first)
        let second = try await store.newChat().activeChatID
        let next = try await store.send(input("Bread ?", chat: second))
        let target = try XCTUnwrap(next.chatWaitingForPrice.first)
        XCTAssertNotEqual(target, first)
        let number = input("38", chat: second)
        let waiting = try await store.send(number)
        XCTAssertEqual(waiting.waitingForPrice.count, 2)
        XCTAssertEqual(waiting.chatWaitingForPrice, [target])
        do {
            _ = try await store.answer(PriceReply(part: first, amount: "38", format: format, numberMessage: number.id))
            XCTFail("Price crossed chat boundaries")
        } catch LedgerError.conflict {}
        let after = try await store.snapshot()
        XCTAssertEqual(after, waiting)
        let link = PriceReply(part: target, amount: "38", format: format, numberMessage: number.id)
        _ = try await store.answer(link)
        _ = try await store.answer(link)
        let saved = try await store.confirmCurrency(usd)
        XCTAssertEqual(saved.purchases.map(\.amountMinor), [3800])
        XCTAssertTrue(saved.chatWaitingForPrice.isEmpty)
        XCTAssertEqual(saved.waitingForPrice, [first])
        XCTAssertEqual(saved.chatHistory().map(\.pending), [0, 1])
        let back = try await store.selectChat(original)
        XCTAssertEqual(back.chatWaitingForPrice, [first])
    }

    func testComposersKeepUnsentTextAndRetryIdentitySeparate() {
        var drafts = ChatComposers()
        let second = UUID()
        drafts.update("Yogurt 150", in: original)
        let first = drafts.input(in: original, day: "2026-01-01", currency: usd)
        drafts.finish(first, succeeded: false)
        drafts.update("Tea 30", in: second)
        let tea = drafts.input(in: second, day: "2026-01-02", currency: usd)
        XCTAssertEqual(tea.chatID, second)
        XCTAssertEqual(tea.text, "Tea 30")
        XCTAssertEqual(drafts.input(in: original, day: "2026-01-02", currency: usd), first)
        drafts.update("Tea 40", in: second)
        drafts.finish(tea, succeeded: true)
        drafts.finish(first, succeeded: true)
        XCTAssertEqual(drafts.texts, [second: "Tea 40"])
        XCTAssertNotEqual(drafts.input(in: second, day: "2026-01-02", currency: usd).id, tea.id)
    }

    func testStaleSendsReplaysAndUnknownChatsCannotStealMessages() async throws {
        let store = try LedgerStore(url: location())
        let first = input("Coffee 5")
        _ = try await store.send(first)
        let empty = try await store.newChat()
        let other = empty.activeChatID
        do {
            _ = try await store.send(input("Coffee 5", chat: other, id: first.id))
            XCTFail("Reassigned an existing message")
        } catch LedgerError.conflict {}
        do {
            _ = try await store.send(input("Tea 6"))
            XCTFail("Accepted a stale composer send")
        } catch LedgerError.conflict {}
        do {
            _ = try await store.selectChat(UUID())
            XCTFail("Selected a nonexistent chat")
        } catch LedgerError.conflict {}
        let unchanged = try await store.snapshot()
        XCTAssertEqual(unchanged, empty)
        let third = try await store.newChat(keepingDrafts: [other])
        XCTAssertNotEqual(third.activeChatID, other)
        XCTAssertEqual(third.chats.count, 3)
    }

    func testLateSuggestionAndFirstCurrencyStayWithTheirOwnChats() async throws {
        let store = try LedgerStore(url: location())
        let sentence = input("Just spent 4.75 on a latte.")
        let checking = try await store.send(sentence, suggest: true)
        let token = try XCTUnwrap(checking.messages.first?.suggestionAttempt)
        let second = try await store.newChat().activeChatID
        _ = try await store.send(input("Bread 4", chat: second))
        _ = try await store.confirmCurrency(usd)
        let model = V13Prediction(ready: true, event: true, readyScore: 0.96, intent: "purchase",
                                  item: .init(start: 21, end: 26), paid: .init(start: 11, end: 15))
        let finished = try await store.finishSuggestion(sentence.id, attempt: token, prediction: model)
        XCTAssertEqual(finished.activeChatID, second)
        XCTAssertEqual(finished.currentChatMessages.map(\.input.text), ["Bread 4"])
        XCTAssertEqual(finished.purchases.map(\.amountMinor), [400])
        let back = try await store.selectChat(original)
        let draft = try XCTUnwrap(back.currentChatMessages.first?.proposal)
        XCTAssertEqual(draft.currency, usd)
        let confirmed = try await store.confirmProposal(draft)
        XCTAssertEqual(confirmed.purchases.map(\.amountMinor).sorted(), [400, 475])
    }
}
#endif
