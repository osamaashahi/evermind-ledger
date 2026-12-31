import Foundation
@testable import QueryLedger

/// Post-benchmark diagnostic. Compare the new scorer and Q2 with
/// and without Q3's unsupported-request checks. These routes
/// replay decisions in memory and never participate in training or selection.
extension JointQuery {
    func study() throws {
        let published = try String(contentsOfFile: "\(Self.path)/results.tsv", encoding: .utf8)
            .split(separator: "\n").map { $0.components(separatedBy: "\t") }
        let sets = Corpus.benchmarks + [.Independent, .Novel, .Public]
        var rows = ["corpus\tvariant\t" + Metrics.header]
        for set in sets {
            let lexicon = Lexicon(set.labels)
            var verified = Metrics(), joint = Metrics(), raw = Metrics(), guarded = Metrics(), guardedRaw = Metrics()
            for dialogue in try set.read() {
                var previous = History(), combined = History(), standalone = History(), restricted = History()
                var checkedStandalone = History()
                for (i, turn) in dialogue.enumerated() {
                    let input = turn.input
                    let base = verifier.decide(VerificationCase(input, history: previous, lexicon: lexicon, model: prior))
                    let full = JointSpace(input, history: combined, lexicon: lexicon)
                    let result = decide(full, ranking: model.rank(full))
                    let space = JointSpace(input, history: standalone, lexicon: lexicon)
                    let ranker = model.rank(space).best
                    let limited = JointSpace(input, history: checkedStandalone, lexicon: lexicon)
                    let limitedRanker = !input.text.hasPrefix("/") && limited.unsupported
                        ? Frame.clarify : model.rank(limited).best
                    let check = JointSpace(input, history: restricted, lexicon: lexicon)
                    let filtered: Frame
                    if !input.text.hasPrefix("/") && check.unsupported {
                        filtered = .clarify
                    } else {
                        filtered = verifier.decide(VerificationCase(input, history: restricted, lexicon: lexicon, model: prior))
                    }
                    checkedStandalone.append(limitedRanker, mentions: limited.evidence.mentions)
                    previous.append(base)
                    combined.append(result, mentions: full.evidence.mentions)
                    standalone.append(ranker, mentions: space.evidence.mentions)
                    restricted.append(filtered, mentions: check.evidence.mentions)
                    verified.record(expected: turn.answer, actual: base, baseline: base, first: i == 0)
                    joint.record(expected: turn.answer, actual: result, baseline: base, first: i == 0)
                    raw.record(expected: turn.answer, actual: ranker, baseline: base, first: i == 0)
                    guardedRaw.record(expected: turn.answer, actual: limitedRanker, baseline: base, first: i == 0)
                    guarded.record(expected: turn.answer, actual: filtered, baseline: base, first: i == 0)
                }
            }
            for (name, score) in [("verified", verified), ("guarded", guarded), ("raw", raw),
                                  ("guardedRaw", guardedRaw), ("joint", joint)] {
                let row = "\(set.rawValue)\t\(name)\t" + score.row
                if name == "joint" || name == "verified" {
                    // The last two columns use Q2 here and the app in SQLite replay.
                    let expected = row.components(separatedBy: "\t").dropLast(2)
                    guard published.contains(where: { $0.dropLast(2).elementsEqual(expected) }) else {
                        throw LabError.invalid("Decision study diverged from replay in \(set.rawValue) \(name)")
                    }
                }
                rows.append(row)
            }
        }
        try (rows.joined(separator: "\n") + "\n").write(toFile: "\(Self.path)/ablations.tsv",
                                                       atomically: true, encoding: .utf8)
        print("Compared standalone scores and the effect of unsupported checks. Both controls agree with SQLite.")
    }
}
