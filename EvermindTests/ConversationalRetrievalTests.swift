#if canImport(SQLite3)
import Foundation
import XCTest
@testable import Evermind

final class ConversationalRetrievalTests: XCTestCase {
    private let day = "2026-06-18"
    private let format = AmountFormat(locale: Locale(identifier: "en_US"))
    private let usd = LedgerCurrency(code: "USD", scale: 2)

    private func location() -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory.appendingPathComponent("dialogue.sqlite")
    }

    private func input(_ text: String, chat: UUID = LedgerChat.originalID) -> ChatInput {
        ChatInput(text: text, day: day, format: format, currency: usd, chatID: chat)
    }

    private func seed(_ url: URL) async throws -> LedgerStore {
        let store = try LedgerStore(url: url)
        _ = try await store.send(.init(text: "Coffee 7, Tea 3", day: "2026-06-17", format: format))
        _ = try await store.confirmCurrency(usd)
        _ = try await store.send(input("Coffee 5, Tea 2"))
        return store
    }

    func testOnlyThePrecedingTurnInThisChatCanSupplyConstraints() async throws {
        let url = location()
        let store = try await seed(url)
        let initial = try await store.send(input("How much did I pay for coffee yesterday?"))
        let other = try await store.newChat().activeChatID
        let noContext = try await store.send(input("And today?", chat: other))
        XCTAssertEqual(noContext.currentChatMessages.last?.query, .clarification)
        _ = try await store.send(input("How much did I pay for tea today?", chat: other))
        await store.close()
        let reopened = try LedgerStore(url: url)
        _ = try await reopened.selectChat(LedgerChat.originalID)
        let count = input("How many times?")
        _ = try await reopened.send(count)
        let report = try await reopened.answer(for: count.id)
        XCTAssertEqual(report?.query.scope, initial.currentChatMessages.last?.query?.scope)
        XCTAssertEqual(report?.query.metric, .count)
        XCTAssertEqual(report?.purchases.map(\.amountMinor), [700])
        let new = try await reopened.send(input("How much did I spend today?"))
        XCTAssertEqual(new.currentChatMessages.last?.query?.items, .all)
        _ = try await reopened.send(input("Tea 6"))
        let afterPurchase = try await reopened.send(input("How many times?"))
        XCTAssertEqual(afterPurchase.currentChatMessages.last?.query, .clarification)
        XCTAssertEqual(afterPurchase.purchases.count, 5)
    }

    func testRetryCannotBorrowFromLaterQuestions() async throws {
        let store = try await seed(location())
        _ = try await store.send(input("How much did I spend on coffee today?"))
        let delayed = input("And yesterday?")
        try await store.capture(delayed)
        _ = try await store.send(input("What was my largest tea purchase?"))
        _ = try await store.send(delayed)
        let saved = try await store.answer(for: delayed.id)
        XCTAssertEqual(saved?.query, .init(items: .named(["coffee"]), from: "2026-06-17", until: day))
        XCTAssertEqual(saved?.totals, [usd: 700])
        _ = try await store.send(delayed)
        let same = try await store.answer(for: delayed.id)
        XCTAssertEqual(saved, same)
    }

    func testBothSidesSurviveEditUndoAndReopen() async throws {
        let url = location()
        let store = try await seed(url)
        _ = try await store.send(input("How much did I spend on coffee today?"))
        let follow = input("Compare that with yesterday")
        let state = try await store.send(follow)
        let coffee = state.purchases.filter { $0.item == "Coffee" }
        let original = try XCTUnwrap(coffee.first { $0.paidDay == day })
        let draft = PurchaseDraft(id: UUID(), item: original.item, amount: "9", format: format, paidDay: day)
        _ = try await store.edit(draft, replacing: original)
        _ = try await store.undo(XCTUnwrap(coffee.first { $0.paidDay != day }), operationID: UUID())
        await store.close()
        let reopened = try LedgerStore(url: url)
        let report = try await reopened.answer(for: follow.id)
        let old = try XCTUnwrap(report)
        XCTAssertEqual(old.amounts, [usd: 500])
        XCTAssertEqual(old.comparison?.amounts, [usd: 700])
        XCTAssertEqual(old.differences, [usd: -200])
        XCTAssertEqual(old.checkpoint, old.comparison?.checkpoint)
        let current = try await reopened.spending(old.query)
        XCTAssertEqual(current.amounts, [usd: 900])
        XCTAssertEqual(current.comparison?.missing, ["coffee"])
        XCTAssertTrue(current.differences.isEmpty)
        let ambiguous = try await reopened.send(input("What about that?"))
        XCTAssertEqual(ambiguous.currentChatMessages.last?.query, .clarification)
    }

    func testDateFragmentsAreNeverAmountsOrDrafts() async throws {
        let store = try await seed(location())
        let initial = try await store.send(input("Show my coffee purchases"))
        for (message, date) in [("June 2025", "2025-06-01"), ("March 8", "2026-03-08"),
                                 ("for the last 7 days", "2026-06-12"), ("Dec 12", nil),
                                 ("June 31", nil), ("May 99", nil), ("Did I pay 2000 for milk?", nil)] {
            let after = try await store.send(input(message), suggest: true)
            let last = try XCTUnwrap(after.currentChatMessages.last)
            XCTAssertEqual(initial.purchases, after.purchases, message)
            XCTAssertTrue(last.parts.isEmpty)
            XCTAssertNil(last.suggestionAttempt)
            XCTAssertNil(last.proposal)
            if let date {
                XCTAssertEqual(last.query?.from, date, message)
                XCTAssertEqual(last.query?.metric, .list)
                XCTAssertEqual(last.query?.namedItems, ["coffee"])
            } else { XCTAssertEqual(last.query, .clarification, message) }
        }
    }

    func testQuestionAndEntryWordsDoNotEraseNamesOrMakeAPurchase() throws {
        let previous = SpendingQuery(items: .named(["coffee"]), metric: .latest)
        let known: Set<String> = ["first aid", "take out"]
        for label in ["first aid", "take out", "work", "coffee beans"] {
            let question = input("How much did I spend on \(label) last week?")
            XCTAssertEqual(ConversationParser.route(question, known: known, previous: previous),
                           .query(.init(items: .named([label]), from: "2026-06-08", until: "2026-06-15")))
        }
        for entry in ["First aid 10", "Take out ?", "Tea 7, Bread ?", "Yogurt 150"] {
            guard case .entries = ConversationParser.route(input(entry), known: known, previous: previous)
            else { return XCTFail(entry) }
        }
        XCTAssertEqual(ConversationParser.route(input("I paid 4 for tea"), known: known, previous: previous), .interpret)
        XCTAssertEqual(ConversationParser.route(input("150"), known: known, previous: previous), .number)
        for message in ["How many kilos of flour did I buy?", "How many litres did that get me?",
                        "Who paid for the first purchase?", "How much did I spend on tea in December?", "What did we pay for tea?",
                        "What was the average and largest payment?", "How much did I pay at work?",
                        "What did I spend on tea after lunch?", "Did I spend 12 on tea?",
                        "What did I spend on coffee and?", "How much did I spend in June 2030?",
                        "How much did I spend on tea between June 1 and June 31?",
                        "Show my expenses between Monday and", "Compare the highest tea and coffee payments"] {
            XCTAssertEqual(ConversationParser.route(input(message), known: known, previous: previous),
                           .query(.clarification), message)
        }
    }

    func testStandaloneQuestionsPreserveNamesAndRequestedOperation() {
        func check(_ text: String, _ expected: SpendingQuery) {
            XCTAssertEqual(ConversationParser.route(input(text), known: ["milk powder", "disney plus", "online classes"], previous: nil),
                           .query(expected), text)
        }
        check("Show my payments for bus and train together this month.",
              .init(items: .named(["bus", "train"]), from: "2026-06-01", until: "2026-06-19", metric: .list))
        check("How much did I spend on tea plus coffee?", .init(items: .named(["tea", "coffee"])))
        check("How much did I spend on online classes?", .init(items: .named(["online classes"])))
        check("How much did I spend on disney plus?", .init(items: .named(["disney plus"])))
        check("How much did I spend in total this week across everything?",
              .init(items: .all, from: "2026-06-15", until: "2026-06-19"))
        check("Compare tea and coffee totals for this month.",
              .init(items: .named(["tea"]), from: "2026-06-01", until: "2026-06-19", metric: .compare,
                    against: .init(items: .named(["coffee"]), from: "2026-06-01", until: "2026-06-19")))
        check("Did I ever record buying milk powder?", .init(items: .named(["milk powder"]), metric: .exists))
        check("What was my most recent payment for coffee?", .init(items: .named(["coffee"]), metric: .latest))
        for phrase in ["How much did I spend recently?", "What have I paid for coffee lately?",
                       "Did I buy a charger online this month?", "Show tea and coffee separately",
                       "How much for tea plus?", "How much for tea plus plus coffee?"] {
            check(phrase, .clarification)
        }
    }

    func testCalendarSpansAndExplicitAllTimeDoNotLeakBetweenOperands() {
        let today = SpendingQuery(items: .named(["tea"]), from: day, until: "2026-06-19")
        let all = SpendingQuery(items: .named(["coffee"]))
        for (text, first, second) in [("Compare tea today vs coffee all time", today, all),
                                      ("Compare coffee all time vs tea today", all, today)] {
            let expected = SpendingQuery(items: first.items, from: first.from, until: first.until,
                                         metric: .compare, against: second.scope)
            XCTAssertEqual(ConversationParser.parse(input(text)), .query(expected))
        }
        let range = SpendingQuery(items: .named(["tea"]), from: "2026-03-03", until: "2026-03-09")
        for phrase in ["from March 3 to 8", "between 2026-03-03 and 2026-03-08", "March 3 to 8, 2026"] {
            XCTAssertEqual(ConversationParser.parse(input("How much did I spend on tea \(phrase)?")), .query(range))
        }
    }
}
#endif
