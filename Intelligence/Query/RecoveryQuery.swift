import Foundation
@testable import QueryLedger

struct RecoveryQuery {
    static let path = "\(output)/q4"
    let model: QueryModel

    static func fit(to file: String) throws {
        let dialogues = try Corpus.train.read(from: "\(path)/train.tsv")
        let model = QueryModel.fit(dialogues, lexicon: CrossFit.vocabulary, epochs: 16, joint: true, repair: true)
        try model.save(file)
    }

    init(_ file: String) throws {
        model = try QueryModel.load(file, expected: 4)
    }

    func decide(_ space: RepairSpace, _ ranking: Ranking) -> Frame {
        let base = space.base
        let s = space.signals
        let e = base.evidence
        if space.command { return e.reference ?? .clarify }
        guard !space.abandoned && !space.blocked && !s.vague && !s.e.tokens.isEmpty &&
              space.input.text.utf8.count <= 600 && Lexicon.tokens(space.input.text).count <= 64 else { return .clarify }
        if space.resumption == nil && base.unsupported { return .clarify }
        if let native = e.reference, native != .clarify, e.unseenReference && !base.global && !base.unsupported {
            let all = Set(native.primary.names + (native.other?.names ?? []))
            if s.any("and", "or", "plus") && !all.isDisjoint(with: e.mentions) && !all.isSubset(of: e.mentions) {
                return ranking.best == native ? native : .clarify
            }
            if e.mentions.isEmpty && e.history.last == nil && s.any("on", "for") && ranking.best != .clarify &&
                !s.any("all", "everything") { return native }
        }
        return ranking.best
    }

    func turn(_ input: ChatInput, memory: inout QuestionMemory, lexicon: Lexicon,
              remember: Bool = true) -> (Frame, Ranking) {
        let space = RepairSpace(input, memory: memory, lexicon: lexicon)
        let ranking = model.rank(space)
        let answer = decide(space, ranking)
        memory.record(answer, from: space, remember: remember)
        return (answer, ranking)
    }

    func validate() throws {
        let dev = try Corpus.train.read(from: "\(Self.path)/tune.tsv")
        let lexicon = CrossFit.vocabulary
        var full = Metrics(), control = Metrics()
        var errors = 0, absent = 0
        for dialogue in dev {
            var memory = QuestionMemory(), forget = QuestionMemory()
            for (i, turn) in dialogue.enumerated() {
                let (answer, ranking) = self.turn(turn.input, memory: &memory, lexicon: lexicon)
                let (other, _) = self.turn(turn.input, memory: &forget, lexicon: lexicon, remember: false)
                full.record(expected: turn.answer, actual: answer, baseline: other, first: i == 0)
                control.record(expected: turn.answer, actual: other, baseline: other, first: i == 0)
                if !ranking.frames.contains(turn.answer) { absent += 1 }
                if answer != turn.answer {
                    errors += 1
                    if ProcessInfo.processInfo.environment["QUERY_DETAILS"] == "1" {
                        let margin = String(format: "%.2f", ranking.margin)
                        print("error \(turn.input.text) | \(turn.answer) vs \(answer) | raw \(ranking.best) \(margin)")
                    }
                }
            }
        }
        print("Q4 validation errors=\(errors) absent=\(absent)")
        print("variant\t" + Metrics.header)
        print("forget\t" + control.row)
        print("recover\t" + full.row)
    }
}
