import Foundation
@testable import QueryLedger

struct JointQuery {
    static let path = "\(output)/q3"
    let model: QueryModel
    let prior: QueryModel
    let verifier: Verifier

    init(_ file: String) throws {
        model = try QueryModel.load(file, expected: 3)
        prior = try QueryModel.load("\(root)/weights.json")
        verifier = try Verifier.load("\(root)/Q2/weights.json")
    }

    static func fit(to file: String) throws {
        let training = try Corpus.train.read(from: "\(path)/train.tsv")
        let model = QueryModel.fit(training, lexicon: CrossFit.vocabulary, epochs: 16, joint: true)
        try model.save(file)
    }

    func decide(_ space: JointSpace, ranking: Ranking) -> Frame {
        let e = space.evidence
        if space.input.text.hasPrefix("/") { return e.reference ?? .clarify }
        guard !space.unsupported else { return .clarify }
        let example = VerificationCase(space.input, history: e.history, lexicon: space.lexicon, model: prior)
        let adviser = verifier.decide(example)
        let global = space.global
        if let native = e.reference, native != .clarify, e.unseenReference {
            let names = Set(native.primary.names + (native.other?.names ?? []))
            let mixed = example.coordinatedItems && !names.isDisjoint(with: e.mentions)
                && !names.isSubset(of: e.mentions)
            if mixed || (!global && e.history.last == nil && e.mentions.isEmpty && adviser == native) {
                return adviser == native ? native : .clarify
            }
        }
        // Both models operate on the same predicted history. Q2 cannot
        // override a newly resolved period with an obsolete selection.
        let constrained = !space.constraints.isEmpty || example.hints.contains("ownership")
        let proposal = ranking.best
        let explicitWindow = e.dates != example.evidence.dates && !e.dates.isEmpty
        let reset = e.dates == [.all] && e.history.last != nil
        if (explicitWindow || reset) && proposal != .clarify && e.dates.contains(proposal.primary.dates)
            && space.constraints.isSubset(of: ["negation"]) { return proposal }
        if global && e.mentions.isEmpty && proposal.primary.names.isEmpty &&
            !adviser.primary.names.isEmpty && !constrained { return proposal }
        if !constrained, let aligned = space.aligned(in: ranking) { return aligned }
        if proposal == adviser { return proposal }
        if space.hasStandaloneRequest && proposal != .clarify { return proposal }
        if constrained { return adviser }
        guard let index = ranking.frames.firstIndex(of: adviser) else { return proposal }
        let advantage = ranking.scores[ranking.bestIndex] - ranking.scores[index]
        if proposal == .clarify {
            return e.history.last == nil && advantage > 4 ? .clarify : adviser
        }
        let novel = !example.candidates.contains(proposal)
        return novel || advantage > 4 ? proposal : adviser
    }

    func predict(_ input: ChatInput, history: History, lexicon: Lexicon) -> Frame {
        let space = JointSpace(input, history: history, lexicon: lexicon)
        return decide(space, ranking: model.rank(space))
    }

    func validate() throws {
        try check()
        let tuning = try Corpus.train.read(from: "\(Self.path)/tune.tsv")
        let lexicon = CrossFit.vocabulary
        var counts = Metrics(), rawCounts = Metrics(), priorCounts = Metrics()
        var absent = 0, total = 0, correct = 0
        for dialogue in tuning {
            var history = History(), rawHistory = History(), priorHistory = History()
            for (i, turn) in dialogue.enumerated() {
                let space = JointSpace(turn.input, history: history, lexicon: lexicon)
                let ranking = model.rank(space)
                let answer = decide(space, ranking: ranking)
                let rawSpace = JointSpace(turn.input, history: rawHistory, lexicon: lexicon)
                let raw = model.rank(rawSpace).best
                let previous = verifier.decide(VerificationCase(turn.input, history: priorHistory, lexicon: lexicon, model: prior))
                history.append(answer, mentions: space.evidence.mentions)
                priorHistory.append(previous)
                rawHistory.append(raw, mentions: rawSpace.evidence.mentions)
                counts.record(expected: turn.answer, actual: answer, baseline: previous, first: i == 0)
                rawCounts.record(expected: turn.answer, actual: raw, baseline: previous, first: i == 0)
                priorCounts.record(expected: turn.answer, actual: previous, baseline: previous, first: i == 0)
                total += 1
                if !ranking.frames.contains(turn.answer) { absent += 1 }
                if answer == turn.answer { correct += 1 }
                else if ProcessInfo.processInfo.environment["QUERY_DETAILS"] == "1" {
                    let native = space.evidence.reference?.description ?? "nil"
                    let diff = String(format: "%.1f", ranking.margin)
                    print("error \(turn.input.text) | \(turn.answer) vs \(answer) " +
                          "| raw \(ranking.best) gap=\(diff) native=\(native) \(space.constraints.sorted())")
                }
            }
        }
        print("Q3 validation \(correct)/\(total) unreachable=\(absent)")
        print("policy\t" + Metrics.header)
        print("Q2\t" + priorCounts.row)
        print("raw\t" + rawCounts.row)
        print("Q3\t" + counts.row)
    }
}
