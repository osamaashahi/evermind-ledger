import Foundation
import XCTest
@testable import Evermind

final class V13SuggestionTests: XCTestCase {
    private func input(_ text: String, locale: String = "en_US") -> ChatInput {
        ChatInput(text: text, format: AmountFormat(locale: Locale(identifier: locale)),
                  currency: LedgerCurrency(code: "USD", scale: 2))
    }

    private func output(_ item: Range<Int> = 21..<26, _ amount: Range<Int> = 11..<15,
                        ready: Bool = true, event: Bool = true, intent: String = "purchase",
                        score: Double = 0.97) -> V13Prediction {
        V13Prediction(ready: ready, event: event, readyScore: score, intent: intent,
                      item: .init(start: item.lowerBound, end: item.upperBound),
                      paid: .init(start: amount.lowerBound, end: amount.upperBound))
    }

    func testOffsetsAreExactAndPriceCannotBeTruncated() throws {
        let source = input("Just spent 4.75 on a latte.")
        XCTAssertTrue(V13Prediction.canSuggest(source))
        XCTAssertEqual(output().verifiedEntry(for: source),
                       ChatEntry(item: "latte", amount: "4.75", itemRange: 21..<26, amountRange: 11..<15))
        for bad in [output(22..<26), output(21..<24), output(21..<26, 11..<12), output(11..<15),
                    output(-1..<3), output(0..<Int.max), output(ready: false), output(event: false),
                    output(intent: "other_payer"), output(intent: "abstain"), output(score: 0.1),
                    output(score: .nan), output(score: .infinity)] {
            XCTAssertNil(bad.verifiedEntry(for: source))
        }
    }

    func testScalarOffsetsRespectGraphemeBoundariesAndCapturedLocale() throws {
        let source = input("Got cafe\u{301} for 2,50.", locale: "de_DE")
        let entry = try XCTUnwrap(output(4..<9, 14..<18).verifiedEntry(for: source))
        XCTAssertEqual(entry.item, "café")
        XCTAssertEqual(entry.itemRange, 4..<10)
        XCTAssertEqual(entry.amountRange, 15..<19)
        XCTAssertNil(output(4..<8, 14..<18).verifiedEntry(for: source))
        XCTAssertFalse(V13Prediction.canSuggest(input(source.text)))
    }

    func testNeverReplaceDirectActionsOrDropAClause() {
        for text in ["Coffee 4", "bus pass 4", "Milk 200, Bread ?", "I paid 8 for coffee.",
                     "Paid 200 for milk and bought bread too.", "Bought milk for 220 and bread for 150",
                     "Bought eggs and bought jam for 3.", "I bought two cartons for 30.", "two coffees 8",
                     "8", "/today", "How much did I spend on coffee?", "Sam paid 60 for dinner",
                     "They quoted 45 for a repair.", "Got a refund of 20", "I never paid 8 for coffee",
                     "Got tea and cake for 4", "Got tea for 3 per cup", "Got tea for -3",
                     "Got tea for 1,50", "Got tea for 3.007", "Got tea for $4", "Got tea for 3 EUR",
                     "Got tea for 3 yesterday", "Got tea for 3\nBread", "I got 2 cups for 9"] {
            XCTAssertFalse(V13Prediction.canSuggest(input(text)), text)
        }
    }
}
