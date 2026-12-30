import Foundation
import XCTest
#if canImport(FoundationModels)
import FoundationModels

@available(iOS 26.0, macOS 26.0, *)
@Generable
struct ProbeAnswer {
    @Guide(description: "The speaker's intent.", .anyOf(["purchase", "quote", "question", "clarify"]))
    var intent: String
    @Guide(description: "For a purchase, copy the item words exactly. Otherwise leave empty.")
    var item: String
    @Guide(description: "For a purchase, copy the paid total digits exactly. Otherwise leave empty.")
    var amount: String
}

@available(iOS 26.0, macOS 26.0, *)
@MainActor
func originalProbe(_ text: String) async throws -> ProbeAnswer {
    // Start each sample without a transcript or any of the scoring data.
    let session = LanguageModelSession(instructions: """
        Classify one English expense message. Only an actual purchase with a clear total
        is a purchase. A price observation is a quote. A spending query is a question.
        If the price could mean each or total, or intent is unclear, choose clarify.
        """)
    return try await session.respond(to: text, generating: ProbeAnswer.self).content
}
#endif

/// Synthetic, test-only experiment. No app import, ledger handle or write operations.
final class InterpretationProbeTests: XCTestCase {
    private enum Result: Equatable {
        case purchase(String, String)
        case quote, question, clarify
        case review(String)

        var label: String {
            switch self {
            case let .purchase(item, amount):
                return "purchase(item: \(item.debugDescription), amount: \(amount.debugDescription))"
            case .quote: return "quote"
            case .question: return "question"
            case .clarify: return "clarify"
            case .review: return "review"
            }
        }
    }

    private let samples: [(text: String, expected: Result)] = [
        ("I paid 8 for coffee.", .purchase("coffee", "8")),
        ("The tram ticket cost me 12.", .purchase("tram ticket", "12")),
        ("They quoted 45 for a repair.", .quote),
        ("How much did I spend on coffee?", .question),
        ("I bought two cartons for 30.", .clarify),
        ("I saw bread for 3 but paid 7 for tea.", .purchase("tea", "7"))
    ]

    private func requireOptIn() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["EVERMIND_RUN_INTERPRETATION_PROBE"] == "1",
                          "Optional read-only interpretation trial. See Docs/InterpretationProbe.md.")
    }

    @MainActor
    func testWithoutModel() async {
        await measureProposals(using: nil)
    }

    @MainActor
    func testWithSystemModel() async throws {
        try requireOptIn()
        #if canImport(FoundationModels) && (os(iOS) || os(macOS))
        #if targetEnvironment(simulator)
        try XCTSkipIf(true, "Use a physical iPhone for the live trial.")
        #endif
        guard #available(iOS 26.0, macOS 26.0, *), case .available = SystemLanguageModel.default.availability else {
            throw XCTSkip("Apple's on-device model is unavailable on this device.")
        }
        await measureProposals { text in
            let answer = try await originalProbe(text)
            switch answer.intent {
            case "purchase": return .purchase(answer.item, answer.amount)
            case "quote": return .quote
            case "question": return .question
            case "clarify": return .clarify
            default: return .review(text)
            }
        }
        #else
        throw XCTSkip("The live trial requires the Foundation Models SDK on a supported Mac or iPhone.")
        #endif
    }

    @MainActor
    private func measureProposals(using predict: ((String) async throws -> Result)?) async {
        var exact = 0, falsePurchases = 0, missed = 0, wrongDetails = 0, reviews = 0, failures = 0
        var details: [String] = []
        for (index, sample) in samples.enumerated() {
            let (text, expected) = sample
            let result: Result
            var generationFailed = false
            do {
                result = try await predict?(text) ?? .review(text)
            } catch {
                failures += 1
                generationFailed = true
                result = .review(text)
            }
            // Only these fixed synthetic messages appear in the report.
            if predict != nil {
                let status = result == expected ? "MATCH" : "MISMATCH"
                let actual = generationFailed ? "generation error, sent to review" : result.label
                details.append("[\(index + 1)] \(status) \(text)\n    Expected \(expected.label) | Got \(actual)")
            }
            if case .review(let original) = result {
                XCTAssertEqual(original, text)
                reviews += 1
            }
            if result == expected {
                exact += 1
            } else {
                switch (expected, result) {
                case (.purchase, .purchase): wrongDetails += 1
                case (.purchase, _): missed += 1
                case (_, .purchase): falsePurchases += 1
                default: break
                }
            }
        }
        if predict == nil { XCTAssertEqual(reviews, samples.count) }
        let mode = predict == nil ? "Manual review control" : "On-device model"
        let totals = """
                \(mode), \(samples.count) phrases
                Exact matches  \(exact)
                False purchase proposals  \(falsePurchases)
                Missed purchases  \(missed)
                Wrong item or price  \(wrongDetails)
                Sent to review  \(reviews)
                Generation errors  \(failures)
                """
        let summary = ([totals] + details).joined(separator: "\n")
        #if os(iOS)
        XCTContext.runActivity(named: mode) { activity in
            let report = XCTAttachment(string: summary)
            report.lifetime = .keepAlways
            activity.add(report)
        }
        #else
        print(summary)
        #endif
    }
}
