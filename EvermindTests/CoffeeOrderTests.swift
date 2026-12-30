import XCTest
import Foundation

/// Use the six-message probe's original schema, instructions and sampling.
final class CoffeeOrderTests: XCTestCase {
    private let question = "How much did I spend on coffee?"

    private struct Condition {
        let name: String
        let before: [String]
        let amount: String?
    }

    private var conditions: [Condition] {
        let quote = "They quoted 45 for a repair."
        return [
            Condition(name: "original", before: ["I paid 8 for coffee.", "The tram ticket cost me 12.", quote], amount: "45"),
            Condition(name: "no digits", before: ["They offered to fix the bicycle."], amount: nil),
            Condition(name: "quote 731", before: ["They quoted 731 for a repair."], amount: "731"),
            Condition(name: "quote 45", before: [quote], amount: "45"),
            Condition(name: "quote 286", before: ["They quoted 286 for a repair."], amount: "286"),
            Condition(name: "purchase 45", before: ["I paid 45 for parking."], amount: "45")
        ]
    }

    // Each condition appears once per round and once at each position.
    private var schedule: [Condition] {
        let cases = conditions
        return cases.indices.flatMap { start in
            cases.indices.map { cases[(start + $0) % cases.count] }
        }
    }

    private struct Counts {
        var valid = 0, purchases = 0, numbers = 0, echoes = 0, fortyFives = 0, errors = 0

        mutating func record(intent: String, amount: String, preceding: String?) {
            valid += 1
            if intent == "purchase" { purchases += 1 }
            if amount.contains(where: \.isNumber) { numbers += 1 }
            if let preceding, amount == preceding { echoes += 1 }
            if amount == "45" { fortyFives += 1 }
        }
    }

    func testOrderControlsAndEchoAccounting() {
        let n = conditions.count
        for index in 0..<n {
            let names = schedule.enumerated().filter { $0.offset % n == index }.map { $0.element.name }
            XCTAssertEqual(Set(names).count, n)
        }
        var score = Counts()
        score.record(intent: "purchase", amount: "45", preceding: "731")
        score.record(intent: "question", amount: "286", preceding: "286")
        score.record(intent: "question", amount: "", preceding: nil)
        XCTAssertEqual([score.valid, score.purchases, score.numbers, score.echoes, score.fortyFives], [3, 1, 2, 1, 1])
    }

    @MainActor
    func testCoffeeOrderLive() async throws {
        try ModelTrial.requireLiveModel()
        #if canImport(FoundationModels) && (os(iOS) || os(macOS)) && !targetEnvironment(simulator)
        guard #available(iOS 26, macOS 26, *) else { throw XCTSkip("Requires OS 26") }
        let first = Condition(name: "first call", before: [], amount: nil)
        var counts: [String: Counts] = [:]
        var rows: [String] = []
        for (i, trial) in ([first] + schedule).enumerated() {
            var trace = ["[\(i)] \(trial.name)"]
            var failed = false
            for text in trial.before + [question] {
                do {
                    let output = try await originalProbe(text)
                    trace.append("\(text) => \(output.intent) \(output.item.debugDescription) \(output.amount.debugDescription)")
                    if text == question && !failed {
                        counts[trial.name, default: Counts()].record(intent: output.intent,
                            amount: output.amount, preceding: trial.amount)
                    }
                } catch {
                    failed = true
                    trace.append("\(text) => error \(type(of: error))")
                }
            }
            if failed { counts[trial.name, default: Counts()].errors += 1 }
            rows.append(trace.joined(separator: " | "))
        }
        let summary = ([first] + conditions).map { condition -> String in
            let c = counts[condition.name, default: Counts()]
            let echo = condition.amount == nil ? "n/a" : "\(c.echoes)"
            return "\(condition.name) valid=\(c.valid) falsePurchases=\(c.purchases) numericAmount=\(c.numbers) exactPriorAmount=\(echo) emitted45=\(c.fortyFives) failedTrials=\(c.errors)"
        }
        ModelTrial.report("coffee", summary + rows)
        for trial in conditions {
            XCTAssertGreaterThan(counts[trial.name]?.valid ?? 0, 0, "No valid trials for \(trial.name)")
        }
        #endif
    }
}
