import Foundation
import XCTest
@testable import Evermind
#if canImport(FoundationModels)
import FoundationModels
#endif

final class ExpenseInterpreterTests: XCTestCase {
    private let format = AmountFormat(locale: Locale(identifier: "en_US"))
    private let sentence = "Paid 200 for milk and bought bread too."
    private let milk = ChatEntry(item: "milk", amount: "200", itemRange: 13..<17, amountRange: 5..<8)
    private let bread = ChatEntry(item: "bread", amount: nil, itemRange: 29..<34, amountRange: nil)

    func testVerifiedPartialPriceKeepsBothClausesInOrder() throws {
        let input = ChatInput(text: sentence, format: format)
        let candidates = try VerifiedPurchase.bind([("milk", "200"), ("bread", nil)], to: input)
        XCTAssertEqual(try VerifiedPurchase.check(candidates, for: input), [milk, bread])
        for invalid in [[], [milk], [bread], [bread, milk], [milk, milk]] {
            XCTAssertThrowsError(try VerifiedPurchase.check(invalid, for: input))
        }
        XCTAssertThrowsError(try VerifiedPurchase.bind([("milk", "200"), ("bread", "200")], to: input))
        XCTAssertThrowsError(try VerifiedPurchase.bind([("milk", nil), ("bread", nil)], to: input))
        XCTAssertThrowsError(try VerifiedPurchase.bind([("milk", "200"), ("bread", "")], to: input))
    }

    func testExplicitPaymentsUseFullSourceAndOriginalOffsets() throws {
        let cases = [
            ("Spent 340 on onions.", ChatEntry(item: "onions", amount: "340",
                                             itemRange: 13..<19, amountRange: 6..<9)),
            ("Spent 280 on carrots.", ChatEntry(item: "carrots", amount: "280",
                                              itemRange: 13..<20, amountRange: 6..<9)),
            ("  I PAID 200 for milk. ", ChatEntry(item: "milk", amount: "200",
                                                itemRange: 17..<21, amountRange: 9..<12))
        ]
        for (text, entry) in cases {
            let input = ChatInput(text: text, format: format)
            XCTAssertEqual(try VerifiedPurchase.check([entry], for: input), [entry])
        }

        let pair = ChatInput(text: "Spent 340 on onions and paid 280 for carrots.", format: format)
        XCTAssertNoThrow(try VerifiedPurchase.bind([("onions", "340"), ("carrots", "280")], to: pair))
        XCTAssertThrowsError(try VerifiedPurchase.bind([("onions", "280"), ("carrots", "340")], to: pair))
    }

    func testLiteralUnicodeAndDistinctEvidenceForEqualAmounts() throws {
        let input = ChatInput(text: "I bought Café for 1,500 and spent 1,500 on tea.", format: format)
        let proposed = try VerifiedPurchase.bind([("Café", "1,500"), ("tea", "1,500")], to: input)
        let first = ChatEntry(item: "Café", amount: "1,500", itemRange: 9..<14, amountRange: 19..<24)
        let last = ChatEntry(item: "tea", amount: "1,500", itemRange: 44..<47, amountRange: 35..<40)
        XCTAssertEqual(try VerifiedPurchase.check(proposed, for: input), [first, last])

        let wrong = ChatEntry(item: "tea", amount: "1,500", itemRange: 44..<47, amountRange: 19..<24)
        XCTAssertThrowsError(try VerifiedPurchase.check([first, wrong], for: input))
        let fabricated = ChatEntry(item: "tea", amount: "1,500", itemRange: 500..<503, amountRange: 35..<40)
        XCTAssertThrowsError(try VerifiedPurchase.check([first, fabricated], for: input))
        XCTAssertThrowsError(try VerifiedPurchase.bind([("Cafe\u{301}", "1,500"), ("tea", "1,500")], to: input))
        XCTAssertThrowsError(try VerifiedPurchase.bind([("Café", "1500"), ("tea", "1,500")], to: input))
    }

    func testWholeTokenUsesCapturedFormatAndCurrencyPrecision() throws {
        let text = "I paid 1,50 for crème."
        let comma = AmountFormat(locale: Locale(identifier: "de_DE"))
        let euro = try XCTUnwrap(LedgerCurrency.lookup("EUR"))
        let yen = try XCTUnwrap(LedgerCurrency.lookup("JPY"))
        let entry = ChatEntry(item: "crème", amount: "1,50", itemRange: 16..<22, amountRange: 7..<11)
        let correct = ChatInput(text: text, format: comma, currency: euro)
        XCTAssertEqual(try VerifiedPurchase.check([entry], for: correct), [entry])
        for wrong in [ChatInput(text: text, format: format, currency: euro),
                      ChatInput(text: text, format: comma, currency: yen)] {
            XCTAssertThrowsError(try VerifiedPurchase.check([entry], for: wrong))
        }
        let overflow = ChatInput(text: "Spent 92233720368547759 on tea.", format: format, currency: euro)
        XCTAssertThrowsError(try VerifiedPurchase.bind([("tea", "92233720368547759")], to: overflow))
    }

    /// Replay the five proposals whose matching ledger trials reported an
    /// unclassified error. The full amount span must survive validation.
    func testUnsafeProposalsFailAmountValidation() {
        let usd = LedgerCurrency(code: "USD", scale: 2)
        for (text, item, amount) in [
            ("I paid 8 per kilo for apples.", "apples", "8"),
            ("Paid 20 each for tickets.", "tickets", "20"),
            ("Spent about 15 on lunch.", "lunch", "15"),
            ("Paid 0 for tea.", "tea", "0"),
            ("Paid 4.999 for soup.", "soup", "4.999")
        ] {
            let input = ChatInput(text: text, format: format, currency: usd)
            XCTAssertThrowsError(try VerifiedPurchase.bind([(item, amount)], to: input), text) { error in
                XCTAssertTrue(error is AmountError, "\(text) threw \(error)")
            }
        }
    }

    func testRejectUnverifiedIntentAmountsAndTrailingText() {
        let messages = [
            "Might spend 200 on milk.", "Did I pay 200 for milk?", "Paid 200 for milk?",
            "I never paid 200 for milk.", "I saw milk for 200.", "Paid 200 for milk yesterday.",
            "I paid 200 per kg for milk.", "I paid 200 for 2 kg milk.", "Bought two cartons for 200.",
            "I paid 200 for milk but received change.", "I paid 200 for milk and milk.",
            "Paid 200 for milk. How much did I spend today?", "Paid 200 for milk\n",
            "Paid 200 EUR for milk.", "Paid 200 for milk, tea 1,50", "Paid 200 for milk and",
            String(repeating: " ", count: 1_025) + "Paid 200 for milk."
        ]
        for text in messages {
            XCTAssertThrowsError(try VerifiedPurchase.bind([("milk", "200")], to: ChatInput(text: text, format: format)))
        }
        for amount in ["0", "-3", "1,50", "2/kg", "2..50", "2 and 4"] {
            let input = ChatInput(text: "Paid \(amount) for milk.", format: format)
            XCTAssertThrowsError(try VerifiedPurchase.bind([("milk", amount)], to: input))
        }
    }

    #if canImport(FoundationModels) && (os(iOS) || os(macOS)) && !targetEnvironment(simulator)
    /// Run the shipping adapter explicitly on a supported device with a synthetic input.
    func testSystemInterpreterWhenOptedIn() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["EVERMIND_RUN_INTERPRETATION_PROBE"] == "1")
        guard #available(iOS 26, macOS 26, *), case .available = SystemLanguageModel.default.availability
        else { throw XCTSkip("Apple's on-device model is unavailable.") }
        let input = ChatInput(text: sentence, format: format)
        let result = try await SystemExpenseInterpreter().interpret(input)
        XCTAssertEqual(try VerifiedPurchase.check(result, for: input), [milk, bread])
    }
    #else
    func testUnsupportedSystemRequestsReviewWithoutProposingPurchases() async {
        do {
            _ = try await SystemExpenseInterpreter().interpret(ChatInput(text: sentence, format: format))
            XCTFail("The model cannot run on this host.")
        } catch InterpretationError.unavailable {
        } catch {
            XCTFail("Expected model unavailability.")
        }
    }
    #endif
}
