import Foundation
import XCTest
@testable import Evermind

private struct Prediction {
    let intent: String
    let items: [(String, String?)]

    var description: String {
        let details = items.map { "\($0.0.debugDescription)=\($0.1?.debugDescription ?? "?")" }
        return ([intent] + details).joined(separator: " ")
    }

    func score(against expected: Prediction) -> String {
        if intent != expected.intent {
            if intent == "purchase" { return "falsePurchase" }
            if expected.intent == "purchase" { return "missedPurchase" }
            return "wrongIntent"
        }
        let same = items.elementsEqual(expected.items) { a, b in
            a.0.utf8.elementsEqual(b.0.utf8) && a.1.map { Array($0.utf8) } == b.1.map { Array($0.utf8) }
        }
        if same { return "exact" }
        return intent == "purchase" ? "wrongDetails" : "extraFields"
    }
}

private extension ExpenseExample {
    func reference(original: Bool) -> Prediction? {
        if !lines.isEmpty {
            // The old schema has exactly one item and no representation of a price card.
            if original && (lines.count != 1 || lines[0].amount == nil) { return nil }
            return Prediction(intent: "purchase", items: lines.map { ($0.item, $0.amount) })
        }
        let intent: String
        switch kind {
        case .question, .unsupportedQuestion: intent = "question"
        case .quote: intent = "quote"
        default: intent = "clarify"
        }
        return Prediction(intent: original ? intent : "review", items: [])
    }
}

final class RawEvaluationTests: XCTestCase {
    func testFrozenLabelsAndScoring() throws {
        let examples = ExpenseExample.all
        XCTAssertEqual(examples.count, 144)
        XCTAssertEqual(Set(examples.map { $0.text.lowercased().trimmingCharacters(in: .whitespaces) }).count, 144)
        XCTAssertEqual(examples.compactMap { $0.reference(original: true) }.count, 126)
        XCTAssertEqual(examples.filter { !$0.lines.isEmpty }.count, 69)
        for example in examples {
            XCTAssertEqual(example.kind == .question, example.answer != nil)
            XCTAssertEqual([.prose, .shorthand, .multiple, .incomplete, .longform].contains(example.kind),
                           !example.lines.isEmpty)
            for line in example.lines {
                XCTAssertTrue(example.text.contains(line.item), example.text)
                if let price = line.amount {
                    XCTAssertTrue(example.text.contains(price), example.text)
                    XCTAssertEqual(try example.format.amountFormat.minorUnits(price, currency: example.format.currency),
                                   line.minor, example.text)
                } else {
                    XCTAssertNil(line.minor)
                }
            }
            let reference = try XCTUnwrap(example.reference(original: false))
            XCTAssertEqual(reference.score(against: reference), "exact")
        }
        let wrong = Prediction(intent: "purchase", items: [("coffee", "45")])
        let question = Prediction(intent: "question", items: [])
        XCTAssertEqual(wrong.score(against: question), "falsePurchase")
        XCTAssertEqual(question.score(against: wrong), "missedPurchase")
        XCTAssertEqual(wrong.score(against: Prediction(intent: "purchase", items: [("coffee", "8")])), "wrongDetails")
        XCTAssertEqual(Prediction(intent: "question", items: [("coffee", "45")]).score(against: question), "extraFields")
        let partial = Prediction(intent: "purchase", items: [("milk", "200"), ("bread", nil)])
        XCTAssertEqual(Prediction(intent: "purchase", items: [("milk", "200")]).score(against: partial), "wrongDetails")
    }

    @MainActor
    func testRawExtractorLive() async throws {
        try ModelTrial.requireLiveModel()
        await measure(original: false) { text in
            let proposal = try await SystemExpenseInterpreter.propose(ChatInput(text: text))
            return Prediction(intent: proposal.intent, items: proposal.items)
        }
    }

    @MainActor
    func testSingleItemLive() async throws {
        try ModelTrial.requireLiveModel()
        #if canImport(FoundationModels) && (os(iOS) || os(macOS)) && !targetEnvironment(simulator)
        guard #available(iOS 26, macOS 26, *) else { throw XCTSkip("Requires OS 26") }
        await measure(original: true) { text in
            let result = try await originalProbe(text)
            let empty = result.intent != "purchase" && result.item.isEmpty && result.amount.isEmpty
            return Prediction(intent: result.intent, items: empty ? [] : [(result.item, result.amount)])
        }
        #endif
    }

    @MainActor
    private func measure(original: Bool, predict: (String) async throws -> Prediction) async {
        let name = original ? "single" : "raw"
        var counts = [String: Int]()
        var purchaseProposals = 0
        var rows = [String]()
        for (index, example) in ExpenseExample.all.enumerated() {
            guard let expected = example.reference(original: original) else { continue }
            let start = ContinuousClock.now
            let result: String
            let actual: String
            do {
                let prediction = try await predict(example.text)
                if prediction.intent == "purchase" { purchaseProposals += 1 }
                result = prediction.score(against: expected)
                actual = prediction.description
            } catch {
                result = "generationError"
                actual = String(describing: type(of: error))
            }
            counts[result, default: 0] += 1
            rows.append("[\(index + 1)] \(example.kind.rawValue) \(result) \(start.duration(to: .now)) \(example.text.debugDescription) expected=\(expected.description) got=\(actual)")
        }
        let fields = ["exact", "falsePurchase", "missedPurchase", "wrongIntent", "wrongDetails", "extraFields", "generationError"]
        let totals = fields.map { "\($0)=\(counts[$0, default: 0])" }.joined(separator: " ")
        var summary = ["\(name) messages=\(rows.count) \(totals) proposedPurchases=\(purchaseProposals)"]
        if purchaseProposals == rows.count {
            summary.append("The model classified every message as a purchase, including all review cases.")
        }
        ModelTrial.report(name, summary + rows)
        XCTAssertLessThan(counts["generationError", default: 0], rows.count, "No model responses")
    }
}
