import Foundation
@testable import QueryLedger

struct Verifier: Codable {
    let version: Int
    let support: BinaryVerifier
    let correctness: BinaryVerifier

    static func load(_ path: String) throws -> Self {
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        let verifier = try JSONDecoder().decode(Self.self, from: data)
        guard verifier.version == 2, [verifier.support, verifier.correctness].allSatisfy({
            $0.weights["bias"] != nil && $0.weights.values.allSatisfy(\.isFinite)
        }) else { throw LabError.invalid("Invalid verifier weights") }
        return verifier
    }

    func save(_ path: String) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(self).write(to: URL(fileURLWithPath: path), options: .atomic)
    }

    /// First decide if the ledger can answer the question. Then check the
    /// proposed operation and both operands, including context inheritance.
    func decide(_ example: VerificationCase) -> Frame {
        if example.isCommand { return example.evidence.reference ?? .clarify }
        let e = example.evidence
        if example.hints.contains("issue.noAntecedent") || example.hints.contains("issue.unboundNumber") {
            return .clarify
        }
        let required = example.hints.contains("constraint") ? 0.5 : 0.0
        guard support.logit(example.hints) >= required else { return .clarify }
        if let native = e.reference, native != .clarify, e.unseenReference {
            // A scope with an explicitly named but missing item must retain it,
            // so that the ledger can disclose the gap in its evidence.
            let names = Set(native.primary.names + (native.other?.names ?? []))
            let mixed = example.coordinatedItems && !names.isDisjoint(with: e.mentions)
                && !names.isSubset(of: e.mentions)
            if mixed || (e.history.last == nil && e.mentions.isEmpty) { return native }
        }
        var best = Frame.clarify
        var threshold = -1.5
        for option in example.candidates {
            let score = correctness.logit(example.features(for: option))
            if score > threshold {
                best = option
                threshold = score
            }
        }
        return best
    }

    static func fit(_ frozen: QueryModel) throws -> Self {
        var answerable = [BinaryVerifier.Sample](), quality = [BinaryVerifier.Sample]()
        var turns = 0, wrong = 0, missed = 0

        func record(_ dialogues: [[Turn]], with model: QueryModel, importance: Double) {
            for dialogue in dialogues {
                var history = History(), raw = History()
                for turn in dialogue {
                    // Replay both downstream histories when an error changes
                    // the context. A target can only label the finished cases.
                    let main = VerificationCase(turn.input, history: history, lexicon: CrossFit.vocabulary, model: model)
                    var cases = [main]
                    if history.last != raw.last || history.earlier != raw.earlier {
                        cases.append(VerificationCase(turn.input, history: raw, lexicon: CrossFit.vocabulary, model: model))
                    }
                    history.append(main.hybrid)
                    raw.append(cases.last?.rank.best)
                    turns += 1
                    if main.hybrid != turn.answer {
                        if main.hybrid == .clarify { missed += 1 } else { wrong += 1 }
                    }
                    let weight = importance / Double(cases.count)
                    for example in cases {
                        answerable.append(.init(features: example.hints, positive: turn.answer != .clarify,
                                                weight: weight))
                        if turn.answer == .clarify { continue }
                        for proposed in example.candidates {
                            quality.append(.init(features: example.features(for: proposed), positive: proposed == turn.answer,
                                                 weight: weight))
                        }
                    }
                }
            }
        }

        for i in CrossFit.folds {
            let copy = try QueryModel.load("\(CrossFit.path)/fold\(i).json")
            record(try CrossFit.load("predict\(i)"), with: copy, importance: 1)
        }
        print("cross-fit turns=\(turns) wrong=\(wrong) missed=\(missed)")
        record(try CrossFit.load("extra"), with: frozen, importance: 1.5)
        print("including supplement turns=\(turns) wrong=\(wrong) missed=\(missed)")
        return try Self(version: 2, support: BinaryVerifier.fit(answerable, penalty: 0.65),
                        correctness: BinaryVerifier.fit(quality, penalty: 1.6))
    }

    func validate(_ model: QueryModel) throws {
        let dialogues = try CrossFit.load("tune")
        var exact = 0, wrong = 0, missed = 0, correctQA = 0, supported = 0, total = 0
        var counts = Metrics()
        for dialogue in dialogues {
            var history = History(), control = History()
            for (i, turn) in dialogue.enumerated() {
                let base = model.predict(turn.input, history: control, lexicon: CrossFit.vocabulary, variant: .hybrid)
                let example = VerificationCase(turn.input, history: history, lexicon: CrossFit.vocabulary, model: model)
                let predicted = decide(example)
                history.append(predicted)
                control.append(base)
                total += 1
                counts.record(expected: turn.answer, actual: predicted, baseline: base, first: i == 0)
                if turn.answer != .clarify { supported += 1 }
                if predicted == turn.answer {
                    exact += 1
                    if predicted != .clarify { correctQA += 1 }
                } else {
                    if predicted == .clarify { missed += 1 } else { wrong += 1 }
                    if ProcessInfo.processInfo.environment["QUERY_DETAILS"] == "1" {
                        let scores = example.candidates.map { option in
                            let score = correctness.logit(example.features(for: option))
                            return "\(option):" + String(format: "%.1f", score)
                        }
                        let logit = String(format: "%.1f", support.logit(example.hints))
                        print("error \(turn.input.text) | \(turn.answer) vs \(predicted) | \(logit) \(scores)")
                    }
                }
            }
        }
        print("Q2 validation exact=\(exact)/\(total) wrong=\(wrong) missed=\(missed) " +
              "precision=\(correctQA)/\(correctQA + wrong) recall=\(correctQA)/\(supported)")
        print(Metrics.header)
        print(counts.row)
    }
}
