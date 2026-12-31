import Foundation
@testable import QueryLedger

/// Small counterfactual checks for guardrails outside the scored fixtures.
extension Verifier {
    func check(_ model: QueryModel) throws {
        func request(_ text: String, names: [String], history: History = History()) -> VerificationCase {
            let input = ChatInput(text: text, day: "2024-03-01", format: Corpus.format, currency: Corpus.currency)
            return VerificationCase(input, history: history, lexicon: Lexicon(names), model: model)
        }
        let yesterday = Window(start: "2024-02-29", end: "2024-03-01")
        for name in ["envelopes", "sketch book"] {
            let opening = request("How much did I spend on \(name) yesterday?", names: [name])
            let result = decide(opening)
            guard result == Frame(.total, Selection([name], yesterday)) else {
                throw LabError.invalid("Unseen label or leap-day failure")
            }
            var history = History()
            history.append(result)
            let follow = request("How many payments?", names: [name], history: history)
            guard decide(follow) == Frame(.count, result.primary) else {
                throw LabError.invalid("Lost follow-up scope")
            }
            history.append(.clarify)
            guard decide(request("What about those?", names: [name], history: history)) == .clarify else {
                throw LabError.invalid("Stale context after clarification")
            }
            let partial = decide(request("How much did I spend on \(name) and saffron?", names: [name]))
            guard partial == .clarify || partial == Frame(.total, Selection([name, "saffron"], .all)) else {
                throw LabError.invalid("Silently dropped a missing label")
            }
            guard decide(request("How much did I spend on \(name) over 47?", names: [name])) == .clarify else {
                throw LabError.invalid("Dropped a numeric constraint")
            }
        }
        let command = request("/spent fountain pen", names: [])
        guard decide(command) == Frame(.total, Selection(["fountain pen"], .all)) else {
            throw LabError.invalid("Command scope changed")
        }
        print("Q2 counterfactual scope checks passed.")
    }
}
