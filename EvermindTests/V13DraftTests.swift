import Foundation
import XCTest
@testable import Evermind

private actor RecordingModel: SuggestionModel {
    var calls: [String] = []
    let result: V13Prediction
    let delay: Duration

    init(_ result: V13Prediction, delay: Duration = .zero) {
        self.result = result
        self.delay = delay
    }

    func predict(_ text: String) async throws -> V13Prediction {
        calls.append(text)
        // Deliberately return even if the timeout or a user action cancels us.
        try? await Task.sleep(for: delay)
        return result
    }
}

final class V13DraftTests: XCTestCase {
    private let format = AmountFormat(locale: Locale(identifier: "en_US"))
    private let usd = LedgerCurrency(code: "USD", scale: 2)
    private let sentence = "Just spent 4.75 on a latte."
    private let prediction = V13Prediction(ready: true, event: true, readyScore: 0.9664286129248263,
        intent: "purchase", item: .init(start: 21, end: 26), paid: .init(start: 11, end: 15))

    private func location() -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder.appendingPathComponent("v13.sqlite")
    }

    func testV3UpgradeRollsBackAndPreservesTheConversation() async throws {
        let file = location()
        let old = Array(LedgerSchema.migrations.prefix(2))
        let db = try SQLiteDatabase.open(at: file, migrations: old)
        let original = ChatInput(text: sentence, format: format)
        let json = String(decoding: try JSONEncoder().encode(original), as: UTF8.self)
        try db.insert("""
            INSERT INTO chat_messages(id,input,received_ms,time_zone,state) VALUES (?,?,1,'UTC','review')
            """, [.id(original.id), .text(json)])
        db.close()
        XCTAssertThrowsError(try SQLiteDatabase.open(at: file, beforeCommit: { throw LedgerError.unavailable }))
        let rollback = try SQLiteDatabase.open(at: file, migrations: old)
        XCTAssertEqual(try rollback.integer("PRAGMA user_version"), 3)
        XCTAssertEqual(try rollback.strings("SELECT input FROM chat_messages"), [json])
        rollback.close()
        let store = try LedgerStore(url: file)
        let migrated = try await store.recoverConversation()
        XCTAssertEqual(migrated.messages.first?.input, original)
        XCTAssertNil(migrated.messages.first?.suggestionAttempt)
        XCTAssertNil(migrated.messages.first?.prediction)
    }

    func testSuggestionPersistsWithoutReceiptsUntilExplicitConfirmation() async throws {
        let file = location()
        let store = try LedgerStore(url: file)
        let input = ChatInput(text: sentence, format: format)
        let submitted = try await store.send(input, suggest: true)
        let attempt = try XCTUnwrap(submitted.messages.first?.suggestionAttempt)
        XCTAssertNil(submitted.messages.first?.attempt)
        let sent = try await store.finishSuggestion(input.id, attempt: attempt, prediction: prediction)
        let draft = try XCTUnwrap(sent.messages.first?.proposal)
        XCTAssertTrue(draft.modelSuggested)
        XCTAssertTrue(sent.purchases.isEmpty)
        XCTAssertTrue(sent.pending.isEmpty)
        XCTAssertTrue(sent.messages.first?.parts.isEmpty == true)
        await store.close()
        let reader = try SQLiteDatabase.open(at: file)
        XCTAssertEqual(try reader.integer("SELECT count(*) FROM receipts"), 0)
        reader.close()
        let reopened = try LedgerStore(url: file)
        let recovered = try await reopened.recoverConversation()
        XCTAssertEqual(recovered, sent)
        let approved = try await reopened.confirmProposal(draft)
        XCTAssertNil(approved.messages.first?.prediction)
        XCTAssertEqual(approved.pending.map(\.item), ["latte"])
        XCTAssertTrue(approved.purchases.isEmpty)
        let saved = try await reopened.confirmCurrency(usd)
        XCTAssertEqual(saved.purchases.map(\.amountMinor), [475])
        let source = try await reopened.source(for: XCTUnwrap(saved.purchases.first))
        XCTAssertEqual(source.first?.originalText, sentence)
        do {
            _ = try await reopened.confirmProposal(draft)
            XCTFail("Duplicate confirmation succeeded")
        } catch LedgerError.conflict {}
        let replay = try await reopened.finishSuggestion(input.id, attempt: attempt, prediction: prediction)
        XCTAssertEqual(replay, saved)
    }

    func testCurrencyChosenWhileCheckingCanInvalidateThePrice() async throws {
        let store = try LedgerStore(url: location())
        let input = ChatInput(text: sentence, format: format)
        let first = try await store.send(input, suggest: true)
        let attempt = try XCTUnwrap(first.messages.first?.suggestionAttempt)
        _ = try await store.send(ChatInput(text: "Milk 10", format: format))
        _ = try await store.confirmCurrency(LedgerCurrency(code: "JPY", scale: 0))
        let arrived = try await store.finishSuggestion(input.id, attempt: attempt, prediction: prediction)
        XCTAssertEqual(arrived.messages.first?.state, .review)
        XCTAssertNil(arrived.messages.first?.proposal)
        XCTAssertNil(arrived.messages.first?.suggestionAttempt)
        XCTAssertEqual(arrived.purchases.map(\.amountMinor), [10])
        XCTAssertTrue(arrived.pending.isEmpty)
    }

    func testLateResultCannotReplaceManualCorrectionOrDismissalOrRecoveredInput() async throws {
        for action in ["correct", "dismiss", "recover"] {
            let store = try LedgerStore(url: location())
            let input = ChatInput(text: sentence, format: format)
            let start = try await store.send(input, suggest: true)
            let token = try XCTUnwrap(start.messages.first?.suggestionAttempt)
            let after: LedgerSnapshot
            switch action {
            case "correct":
                let edit = PurchaseDraft(id: UUID(), item: "coffee", amount: "5", format: format, paidDay: input.day)
                after = try await store.review(input.id, items: [.priced(edit)])
                XCTAssertEqual(after.pending.map(\.amount), ["5"])
            case "dismiss": after = try await store.discardMessage(input.id)
            default: after = try await store.recoverConversation()
            }
            XCTAssertNil(after.messages.first?.suggestionAttempt)
            let late = try await store.finishSuggestion(input.id, attempt: token, prediction: prediction)
            XCTAssertEqual(late, after)
            XCTAssertNil(late.messages.first?.proposal)
        }
    }

    @MainActor
    func testSessionSendsOnlyUnresolvedTextAndNeverBlocksOtherWork() async throws {
        let file = location()
        let model = RecordingModel(prediction, delay: .milliseconds(150))
        let session = LedgerSession(suggestionModel: model) { try LedgerStore(url: file) }
        await session.load()
        let first = ChatInput(text: sentence, format: format)
        try await session.apply(.send(first))
        XCTAssertNotNil(session.snapshot?.messages.first?.suggestionAttempt)
        try await session.apply(.send(first))
        for text in ["Milk 8", "Bought milk for 220 and bread for 150", "How much did I spend today?",
                     "Sam paid 60 for dinner", "45", "I bought two cartons for 30."] {
            try await session.apply(.send(ChatInput(text: text, format: format)))
        }
        try await session.apply(.confirm(usd))
        for _ in 0..<100 where session.snapshot?.messages.first?.suggestionAttempt != nil {
            try await Task.sleep(for: .milliseconds(20))
        }
        let calls = await model.calls
        XCTAssertEqual(calls, [sentence])
        let draft = try XCTUnwrap(session.snapshot?.messages.first?.proposal)
        XCTAssertTrue(draft.modelSuggested)
        XCTAssertEqual(draft.currency, usd)
        XCTAssertEqual(session.snapshot?.purchases.map(\.amountMinor), [800])
        try await session.apply(.confirmProposal(draft))
        XCTAssertEqual(session.snapshot?.purchases.map(\.amountMinor).sorted(), [475, 800])
        session.lock()
    }

    @MainActor
    func testTimeoutFallsBackToManualReview() async throws {
        let file = location()
        let model = RecordingModel(prediction, delay: .seconds(10))
        let session = LedgerSession(suggestionModel: model, timeout: .milliseconds(30)) { try LedgerStore(url: file) }
        await session.load()
        try await session.apply(.send(ChatInput(text: sentence, format: format)))
        for _ in 0..<100 where session.snapshot?.messages.first?.suggestionAttempt != nil {
            try await Task.sleep(for: .milliseconds(20))
        }
        let message = try XCTUnwrap(session.snapshot?.messages.first)
        XCTAssertEqual(message.state, .review)
        XCTAssertNil(message.suggestionAttempt)
        XCTAssertNil(message.proposal)
        XCTAssertTrue(message.parts.isEmpty)
        session.lock()
    }
}
