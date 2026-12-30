import Foundation
import XCTest
@testable import Evermind

/// Deliberately ignore cancellation, just as a slow provider might. Test code
/// releases each call independently, so an old attempt can finish last.
private actor HeldInterpreter: ExpenseInterpreter {
    private var waiting: [Int: CheckedContinuation<[ChatEntry], Error>] = [:]
    private(set) var inputs: [ChatInput] = []
    private(set) var cancelled: Set<Int> = []
    private(set) var returned: Set<Int> = []

    func interpret(_ input: ChatInput) async throws -> [ChatEntry] {
        let index = inputs.count
        inputs.append(input)
        defer {
            if Task.isCancelled { cancelled.insert(index) }
            returned.insert(index)
        }
        return try await withCheckedThrowingContinuation { waiting[index] = $0 }
    }

    func release(_ index: Int, entries: [ChatEntry]) {
        waiting.removeValue(forKey: index)?.resume(returning: entries)
    }

    func refuse(_ index: Int) {
        waiting.removeValue(forKey: index)?.resume(throwing: InterpretationError.unavailable)
    }

    func stop() {
        for continuation in waiting.values { continuation.resume(throwing: CancellationError()) }
        waiting.removeAll()
    }
}

final class InterpretationSessionTests: XCTestCase {
    private let format = AmountFormat(locale: Locale(identifier: "en_US"))
    private let day = "2026-02-01"
    private let euro = LedgerCurrency(code: "EUR", scale: 2)
    private let purchase = ChatEntry(item: "milk", amount: "200", itemRange: 15..<19, amountRange: 7..<10)

    private var milk: ChatInput {
        ChatInput(text: "I paid 200 for milk.", day: day, format: format)
    }

    @MainActor
    private func fixture(timeout: Duration = .seconds(15)) async throws -> (LedgerSession, HeldInterpreter, URL) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let file = folder.appendingPathComponent("payments.sqlite")
        let model = HeldInterpreter()
        addTeardownBlock {
            await model.stop()
            try? FileManager.default.removeItem(at: folder)
        }
        let session = LedgerSession(evaluationInterpreter: model, timeout: timeout) { try LedgerStore(url: file) }
        await session.load()
        XCTAssertNotNil(session.snapshot)
        return (session, model, file)
    }

    /// Observe real state changes instead of sleeping for an assumed inference
    /// latency. A broken scheduling path should fail the test, never hang it.
    @MainActor
    private func waitUntil(file: StaticString = #filePath, line: UInt = #line,
                           _ ready: () async -> Bool) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(5))
        while !(await ready()) {
            guard clock.now < deadline else {
                XCTFail("Expected state transition did not occur", file: file, line: line)
                throw CancellationError()
            }
            try await Task.sleep(for: .milliseconds(2))
        }
    }

    /// Exercise the persisted token even if the UI has already ignored the
    /// cancelled task. This uses another connection to the real SQLite file.
    @MainActor
    private func replay(_ attempt: UUID, for input: ChatInput, file: URL, session: LedgerSession) async throws {
        let expected = try XCTUnwrap(session.snapshot)
        let observer = try LedgerStore(url: file)
        let actual = try await observer.finishInterpretation(input.id, attempt: attempt, entries: [purchase])
        await observer.close()
        XCTAssertEqual(actual, expected)
        XCTAssertEqual(session.snapshot, expected)
    }

    @MainActor
    func testDelayedPurchaseUpdatesLedgerButPreservesEarlierAnswer() async throws {
        let (session, model, file) = try await fixture()
        defer { session.lock() }
        let input = milk
        try await session.apply(.send(input))
        try await waitUntil { await model.inputs == [input] }
        let token = try XCTUnwrap(session.snapshot?.messages.first?.attempt)
        XCTAssertFalse(session.isBusy)

        try await session.apply(.send(ChatInput(text: "Tea 150", day: day, format: format)))
        try await session.apply(.confirm(euro))
        let request = ChatInput(text: "/today", day: day, format: format, currency: euro)
        try await session.apply(.send(request))
        let question = try XCTUnwrap(session.snapshot?.messages.last?.query)
        let partial = try await session.answer(for: request.id)
        XCTAssertEqual(partial?.totals, [euro: 15_000])
        XCTAssertEqual(partial?.unfinishedCount, 1)

        await model.release(0, entries: [purchase])
        try await waitUntil { session.snapshot?.messages.first?.state == .posted }
        let original = try await session.answer(for: request.id)
        XCTAssertEqual(original, partial)
        let complete = try await session.spending(question)
        XCTAssertTrue(complete.isComplete)
        XCTAssertEqual(complete.totals, [euro: 35_000])
        XCTAssertEqual(complete.purchases.count, 2)
        let milkRow = try XCTUnwrap(complete.purchases.first { $0.item == "milk" })
        let history = try await session.source(for: milkRow)
        XCTAssertEqual(history.first?.originalText, input.text)
        try await session.apply(.send(input))
        try await replay(token, for: input, file: file, session: session)
        let calls = await model.inputs
        XCTAssertEqual(calls, [input])
    }

    @MainActor
    func testTimeoutThenManualSaveOrDiscardIgnoresLateSuccess() async throws {
        for saveManually in [true, false] {
            let (session, model, file) = try await fixture(timeout: .milliseconds(100))
            defer { session.lock() }
            let input = milk
            try await session.apply(.send(input))
            let token = try XCTUnwrap(session.snapshot?.messages.first?.attempt)
            try await waitUntil { await model.inputs == [input] }
            try await waitUntil { session.snapshot?.messages.first?.state == .review }
            XCTAssertNil(session.snapshot?.messages.first?.attempt)
            XCTAssertEqual(session.snapshot?.messages.first?.input, input)
            if saveManually {
                let draft = PurchaseDraft(id: UUID(), item: "Milk", amount: "180", format: format, paidDay: day)
                try await session.apply(.review(input.id, [.priced(draft)]))
                try await session.apply(.confirm(euro))
            } else {
                try await session.apply(.discardChat(input.id))
            }
            await model.release(0, entries: [purchase])
            try await waitUntil { await model.returned.contains(0) }
            try await replay(token, for: input, file: file, session: session)
            XCTAssertEqual(session.snapshot?.pendingCount, 0)
            XCTAssertEqual(session.snapshot?.purchases.map(\.amountMinor), saveManually ? [18_000] : [])
        }
    }

    @MainActor
    func testTimeoutThenFreshAttemptCanSucceedOnlyOnce() async throws {
        let (session, model, file) = try await fixture(timeout: .milliseconds(250))
        defer { session.lock() }
        let input = milk
        try await session.apply(.send(input))
        let first = try XCTUnwrap(session.snapshot?.messages.first?.attempt)
        try await waitUntil { await model.inputs == [input] }
        try await waitUntil { session.snapshot?.messages.first?.state == .review }
        try await session.apply(.retryChat(input.id))
        let second = try XCTUnwrap(session.snapshot?.messages.first?.attempt)
        XCTAssertNotEqual(first, second)
        try await waitUntil { await model.inputs == [input, input] }
        await model.release(1, entries: [purchase])
        try await waitUntil { session.snapshot?.messages.first?.state == .posted }
        try await session.apply(.confirm(euro))
        await model.release(0, entries: [purchase])
        try await waitUntil { await model.returned.count == 2 }
        try await replay(first, for: input, file: file, session: session)
        try await replay(second, for: input, file: file, session: session)
        XCTAssertEqual(session.snapshot?.purchases.map(\.amountMinor), [20_000])
    }

    @MainActor
    func testLockAndReopenInvalidateUnfinishedAttemptWithoutResending() async throws {
        let (session, model, file) = try await fixture()
        defer { session.lock() }
        let input = milk
        try await session.apply(.send(input))
        try await waitUntil { await model.inputs == [input] }
        let token = try XCTUnwrap(session.snapshot?.messages.first?.attempt)
        session.lock()
        XCTAssertNil(session.snapshot)
        await session.load()
        XCTAssertEqual(session.snapshot?.messages.first?.state, .review)
        XCTAssertEqual(session.snapshot?.messages.first?.input, input)
        await model.release(0, entries: [purchase])
        try await waitUntil { await model.returned.contains(0) }
        try await replay(token, for: input, file: file, session: session)
        XCTAssertEqual(session.snapshot?.pending, [])
        XCTAssertEqual(session.snapshot?.purchases, [])
        let calls = await model.inputs
        XCTAssertEqual(calls, [input])
    }

    @MainActor
    func testRefusalKeepsExactInputAndDiscardCancelsOnlyItsOwnAttempt() async throws {
        let (session, model, file) = try await fixture()
        defer { session.lock() }
        let first = milk
        let second = ChatInput(text: "Spent 340 on onions.", day: day, format: format)
        try await session.apply(.send(first))
        try await waitUntil { await model.inputs == [first] }
        let token = try XCTUnwrap(session.snapshot?.messages.first?.attempt)
        try await session.apply(.send(second))
        try await waitUntil { await model.inputs == [first, second] }
        try await session.apply(.discardChat(first.id))
        XCTAssertEqual(session.snapshot?.messages.last?.state, .processing)
        await model.release(0, entries: [purchase])
        await model.refuse(1)
        try await waitUntil { session.snapshot?.messages.last?.state == .review }
        try await replay(token, for: first, file: file, session: session)
        XCTAssertEqual(session.snapshot?.messages.first?.state, .discarded)
        XCTAssertEqual(session.snapshot?.messages.last?.input, second)
        XCTAssertEqual(session.snapshot?.pendingCount, 1)
        XCTAssertEqual(session.snapshot?.pending, [])
        XCTAssertEqual(session.snapshot?.purchases, [])
    }

    @MainActor
    func testTimeoutCancelsProviderEvenWhenWritingReviewFails() async throws {
        let (session, model, file) = try await fixture(timeout: .milliseconds(250))
        defer { session.lock() }
        let observer = try SQLiteDatabase.open(at: file)
        defer { observer.close() }
        try observer.script("""
            CREATE TRIGGER reject_timeout BEFORE UPDATE ON chat_messages WHEN NEW.state='review'
            BEGIN SELECT RAISE(ABORT,'failed timeout write'); END;
            """)
        let input = milk
        try await session.apply(.send(input))
        try await waitUntil { session.backgroundFailure != nil }
        try observer.script("DROP TRIGGER reject_timeout")
        await model.release(0, entries: [purchase])
        try await waitUntil { await model.returned.contains(0) }
        let cancelled = await model.cancelled
        XCTAssertTrue(cancelled.contains(0))
        try await session.apply(.discardChat(input.id))
        XCTAssertEqual(session.snapshot?.pendingCount, 0)
        XCTAssertEqual(session.snapshot?.purchases, [])
    }

    @MainActor
    func testForgedResultCannotSaveAPartialPurchase() async throws {
        let (session, model, _) = try await fixture()
        defer { session.lock() }
        let input = ChatInput(text: "Paid 200 for milk and bought bread too.", day: day, format: format)
        try await session.apply(.send(input))
        try await waitUntil { await model.inputs == [input] }
        let incomplete = ChatEntry(item: "milk", amount: "200", itemRange: 13..<17, amountRange: 5..<8)
        await model.release(0, entries: [incomplete])
        try await waitUntil { session.snapshot?.messages.first?.state == .review }
        XCTAssertEqual(session.snapshot?.messages.first?.input, input)
        XCTAssertEqual(session.snapshot?.messages.first?.parts, [])
        XCTAssertEqual(session.snapshot?.pending, [])
        XCTAssertEqual(session.snapshot?.purchases, [])
    }
}
