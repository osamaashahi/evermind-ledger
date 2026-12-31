import Foundation
@testable import QueryLedger

enum Variant: String, CaseIterable {
    case current, learned, hybrid, verified, joint, raw, guardedRaw, forget, recover, correct
    static let original: [Variant] = [.current, .learned, .hybrid]
}

func parse(_ input: ChatInput, history: History, known: Set<String>) -> Frame? {
    let intent = ConversationParser.route(input, known: known, previous: history.last?.query, earlier: history.earlier?.query)
    guard case .query(let query) = intent else { return nil }
    return Frame(query)
}

extension QueryModel {
    /// This is a question-only experiment. There is no entry or write action.
    func predict(_ input: ChatInput, history: History, lexicon: Lexicon, variant: Variant,
                 verifier: Verifier? = nil, joint: JointQuery? = nil) -> Frame? {
        if variant == .joint {
            guard let joint else { preconditionFailure("Q3 weights required") }
            return joint.predict(input, history: history, lexicon: lexicon)
        }
        if variant == .verified {
            guard let verifier else { preconditionFailure("Q2 weights required") }
            return verifier.decide(VerificationCase(input, history: history, lexicon: lexicon, model: self))
        }
        let reference = variant == .learned ? nil : parse(input, history: history, known: lexicon.known)
        if variant == .current || (variant == .hybrid && input.text.hasPrefix("/")) { return reference }
        let e = Evidence(input: input, lexicon: lexicon, history: history, reference: reference)
        let ranking = rank(e)
        if variant == .learned { return ranking.best }
        return combine(ranking, evidence: e)
    }

    func combine(_ ranking: Ranking, evidence e: Evidence) -> Frame {
        let predicted = ranking.best
        if e.unsafe { return .clarify }
        if let native = e.reference, native != .clarify {
            if !e.unseenReference { return native }
            // Preserve explicit missing items. A model cannot silently turn
            // an unmatched name into an all-items or partial answer.
            let names = native.primary.names + (native.other?.names ?? [])
            let isolated = names.contains { name in
                !e.mentions.contains { id in name.contains(id) || id.contains(name) }
            }
            let referential = !Set(e.tokens).isDisjoint(with: ["those", "them", "these", "that", "same", "both"])
            if isolated && (!referential || e.history.last == nil) { return native }
            if predicted.op == native.op && !predicted.primary.names.isEmpty { return predicted }
            return native
        }
        if ranking.margin < 0.5 { return .clarify }
        return predicted
    }
}
