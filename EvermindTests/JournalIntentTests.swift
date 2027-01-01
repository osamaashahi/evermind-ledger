import Foundation
import XCTest
@testable import Evermind

final class JournalIntentTests: XCTestCase {
    private let day = "2026-06-18"
    private let known: Set<String> = ["milk", "tea", "coffee", "oranges", "vitamin b12", "floor mop", "wi-fi"]

    private func input(_ text: String, locale: String = "en_US") -> ChatInput {
        ChatInput(text: text, day: day, format: AmountFormat(locale: Locale(identifier: locale)),
                  currency: LedgerCurrency(code: "USD", scale: 2))
    }

    private func lookup(_ text: String) -> SpendingQuery {
        JournalIntent.lookup(input(text), known: known, firstWeekday: 2)
    }

    func testCommonPurchasesAndUnknownAmountsDoNotAskForIntent() {
        for text in ["Milk", "Tea ?", "Tea 9", "Milk, Bread 150", "Bread 5,\nMilk 6", "100", "6 oranges for 170",
                     "Paid 200 USD for milk", "Bought 6 oranges for 170", "Can opener 12", "Show tickets 50",
                     "Sun cream 12", "floor mop 15", "Coffee 5.", "Milk 0,500", "0,500", "Milk 1.239", "Milk 2026",
                     "Coffee 5 today", "I paid 8 for chai today", "Electricity 433 units for 17320", "Milk 5, Bread !!!",
                     "Milk 5, ???", "Milk 5\n???"] {
            XCTAssertEqual(JournalIntent.resolve(input(text), known: known), .expense, text)
        }
        XCTAssertEqual(JournalIntent.resolve(input("Can opener 12"), known: ["can opener"]), .expense)
        XCTAssertEqual(JournalIntent.resolve(input("Milk 0.500", locale: "de_DE"), known: []), .expense)
        XCTAssertEqual(JournalIntent.resolve(input("Milk 1,50", locale: "fr_FR"), known: []), .expense)
        XCTAssertEqual(JournalIntent.expenseName(input("Can opener 12"), known: known), "Can opener")
        XCTAssertEqual(JournalIntent.expenseName(input("Tea 8, Milk 12"), known: known), "")
        XCTAssertEqual(JournalIntent.expenseName(input("50"), known: known), "")
    }

    func testQuestionsFollowTheReadOnlyPathEvenWhenUnanswerable() {
        for text in ["How much did I spend today?", "total on milk last week", "milk last month", "Tea?",
                     "Last price of milk", "Price of tea", "milk last price", "milk price", "coffee today?",
                     "Did I pay 75 for milk?", "Can I buy 3 coffees?", "What did I spend on coffee today?",
                     "Show my purchases today", "today", "this week", "How much?", "Where did I get milk?",
                     "Is 6 oranges for 170 cheaper?", "Compare 6 oranges for 170", "Are eggs getting more expensive?",
                     "Compare month to date with last month", "Search for coffee", "look up milk", "milk last year", "groceries category today",
                     "milk last 7 days", "How much did I spend on groceries?", "/today"] {
            XCTAssertEqual(JournalIntent.resolve(input(text), known: known), .question, text)
        }
        XCTAssertEqual(lookup("Tea?"), .init(items: .named(["Tea"])))
        XCTAssertEqual(lookup("Milk"), .init(items: .named(["Milk"])))
        XCTAssertEqual(lookup("Tea 50"), .clarification)
        XCTAssertEqual(lookup("Where did I get milk?"), .clarification)
        XCTAssertEqual(lookup("How much?"), .clarification)
        XCTAssertEqual(lookup("Milk 0,500"), .clarification)
    }

    func testShortDayPhrasesOfferOneChoiceAndOnlyPrefillTheItem() {
        for (text, name) in [("Coffee today", "Coffee"), ("today coffee", "coffee"),
                             ("  Floor mop   today  ", "Floor mop"), ("Wi-Fi today", "Wi-Fi"),
                             ("Vitamin B12 today", "Vitamin B12")] {
            let request = input(text)
            XCTAssertEqual(JournalIntent.resolve(request, known: known), .ambiguous, text)
            XCTAssertEqual(JournalIntent.expenseName(request, known: known), name, text)
            XCTAssertEqual(lookup(text), .init(items: .named([name]), from: day, until: "2026-06-19"), text)
        }
        XCTAssertEqual(JournalIntent.resolve(input("Tea yesterday"), known: []), .ambiguous)
        XCTAssertEqual(lookup("Tea yesterday"), .init(items: .named(["Tea"]), from: "2026-06-17", until: day))
        XCTAssertEqual(JournalIntent.resolve(input("Coffee today"), known: []), .ambiguous)
        XCTAssertEqual(JournalIntent.resolve(input("Coffee today?"), known: []), .question)
    }

    func testQuestionsDoNotBecomeAmbiguousOrExpensesWhenKnown() {
        let names: Set<String> = ["how much did i spend", "how much did i spend today", "tea", "tea?", "coffee"]
        for text in ["How much did I spend today", "Tea?", "Coffee today?", "Tea 50?", "How much did I spend, ???"] {
            XCTAssertEqual(JournalIntent.resolve(input(text), known: names), .question, text)
            if case .entries = ConversationParser.journalRoute(input(text), known: names) { XCTFail(text) }
        }
        XCTAssertEqual(JournalIntent.resolve(input("Tea ?"), known: names), .expense)
    }

    func testAddExpenseUsesTheExplicitDayAndNeverChangesTheCapturedDay() {
        let recent = input("Tea yesterday")
        XCTAssertEqual(JournalIntent.expenseDay(recent, today: "2027-01-01"), "2026-12-31")
        XCTAssertEqual(JournalIntent.expenseDay(input("Yesterday Tea"), today: "2024-03-01"), "2024-02-29")
        XCTAssertEqual(JournalIntent.expenseDay(input("Tea today"), today: "2027-01-01"), "2027-01-01")
        XCTAssertEqual(JournalIntent.expenseDay(input("Tea"), today: "2027-01-01"), day)
        XCTAssertEqual(JournalIntent.expenseDay(input("Today or yesterday"), today: "2027-01-01"), day)
        XCTAssertEqual(recent.day, day)
    }

    func testPricePeriodAndCategorySearchKeepTheirScope() {
        for text in ["last price of milk", "price of milk", "milk price", "milk last price"] {
            XCTAssertEqual(lookup(text), .init(items: .named(["milk"]), metric: .latest), text)
        }
        XCTAssertEqual(lookup("last price of Vitamin B12"), .init(items: .named(["Vitamin B12"]), metric: .latest))
        XCTAssertEqual(lookup("total on milk last week"),
                       .init(items: .named(["milk"]), from: "2026-06-08", until: "2026-06-15"))
        XCTAssertEqual(lookup("milk last month"),
                       .init(items: .named(["milk"]), from: "2026-05-01", until: "2026-06-01"))
        XCTAssertEqual(lookup("milk last year"),
                       .init(items: .named(["milk"]), from: "2025-01-01", until: "2026-01-01"))
        XCTAssertEqual(lookup("milk last 7 days"),
                       .init(items: .named(["milk"]), from: "2026-06-12", until: "2026-06-19"))
        XCTAssertEqual(lookup("groceries last month"),
                       .init(items: .category(.groceries), from: "2026-05-01", until: "2026-06-01"))
        XCTAssertEqual(lookup("Search for coffee"), .init(items: .named(["coffee"]), metric: .list))
        for text in ["How much did I spend today?", "Compare tea vs coffee", "Are eggs getting more expensive?",
                     "How much did I spend on the car category?", "How much did I pay for Wi-Fi last time?"] {
            XCTAssertEqual(lookup(text), ConversationParser.lookup(input(text), known: known, firstWeekday: 2), text)
        }
    }
}
