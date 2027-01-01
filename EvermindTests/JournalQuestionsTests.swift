import Foundation
import XCTest
@testable import Evermind

final class JournalQuestionsTests: XCTestCase {
    private func ask(_ text: String, labels: Set<String>) -> SpendingQuery {
        let input = ChatInput(text: text, day: "2026-06-18", format: AmountFormat(locale: Locale(identifier: "en_US")))
        let answer = ConversationParser.lookup(input, known: labels, firstWeekday: 2)
        XCTAssertEqual(ConversationParser.journalRoute(input, known: labels, firstWeekday: 2), .query(answer), text)
        return answer
    }

    func testDescriptorsRequireAUniqueExistingLabelAndExactNamesWin() {
        for (phrase, base) in [("coffee order", "coffee"), ("train ride", "train"), ("rent charge", "rent")] {
            let question = "Show each \(phrase) this month"
            let answer = ask(question, labels: [base])
            XCTAssertEqual(answer, .init(items: .named([base]), from: "2026-06-01", until: "2026-06-19", metric: .list))
            XCTAssertEqual(ask(question, labels: [base, phrase]).items, .named([phrase]))
            XCTAssertEqual(ask(question, labels: ["tea"]), .clarification)
        }
        XCTAssertEqual(ask("How much did I spend on my phone bill?", labels: ["phone", "phone bill"]).items,
                       .named(["phone bill"]))
        XCTAssertEqual(ask("How many times did I order coffee?", labels: ["coffee"]),
                       .init(items: .named(["coffee"]), metric: .count))
        XCTAssertEqual(ask("How many times did I order coffee order?", labels: ["order coffee", "coffee order"]),
                       .clarification)
    }

    func testComparisonsResolveBothSidesAndKeepTheSelectedPeriod() {
        let labels: Set<String> = ["bus", "taxi"]
        XCTAssertEqual(ask("Was spending higher on bus rides or taxi rides this week?", labels: labels),
                       .init(items: .named(["bus"]), from: "2026-06-15", until: "2026-06-19", metric: .compare,
                             against: .init(items: .named(["taxi"]), from: "2026-06-15", until: "2026-06-19")))
        XCTAssertEqual(ask("Was spending lower today or yesterday?", labels: labels),
                       .init(items: .all, from: "2026-06-18", until: "2026-06-19", metric: .compare,
                             against: .init(items: .all, from: "2026-06-17", until: "2026-06-18")))
        XCTAssertEqual(ask("Was spending higher on bus rides or train rides?", labels: labels), .clarification)
    }

    func testPurchaseExpressionsNeverInventAMerchantOrDropAFilter() {
        let labels: Set<String> = ["cinema", "coffee", "rent"]
        XCTAssertEqual(ask("How many separate payments did I make at the cinema?", labels: labels),
                       .init(items: .named(["cinema"]), metric: .count))
        XCTAssertEqual(ask("What is my average payment for rent per bill?", labels: labels),
                       .init(items: .named(["rent"]), metric: .average))
        XCTAssertEqual(ask("Show a breakdown by payment today", labels: labels),
                       .init(items: .all, from: "2026-06-18", until: "2026-06-19", metric: .list))
        XCTAssertEqual(ask("List individual charges for rent and coffee", labels: labels),
                       .init(items: .named(["rent", "coffee"]), metric: .list))
        for phrase in ["How much did I spend at the cafe?", "What did I pay for coffee at the cinema?",
                       "Show a breakdown by merchant", "How much did I spend at work?"] {
            XCTAssertEqual(ask(phrase, labels: labels), .clarification, phrase)
        }
    }
}
