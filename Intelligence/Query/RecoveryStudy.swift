import Foundation
@testable import QueryLedger

extension Variant {
    var tracksOrder: Bool { self == .joint || self == .raw || self == .guardedRaw }
}

extension RecoveryQuery {
    /// Each route is run with its own state. The user input is the only
    /// information shared across routes, aside from ledger vocabulary.
    func predict(_ input: ChatInput, variant: Variant, history: History, memory: inout QuestionMemory,
                 lexicon: Lexicon, q3: JointQuery) -> Frame? {
        switch variant {
        case .recover, .forget:
            return turn(input, memory: &memory, lexicon: lexicon, remember: variant == .recover).0
        case .raw, .guardedRaw:
            let space = JointSpace(input, history: history, lexicon: lexicon)
            if variant == .guardedRaw && !input.text.hasPrefix("/") && space.unsupported { return .clarify }
            return q3.model.rank(space).best
        default:
            return q3.prior.predict(input, history: history, lexicon: lexicon, variant: variant,
                                    verifier: q3.verifier, joint: q3)
        }
    }

    func study(_ sets: [Corpus], q3: JointQuery) throws {
        try write(humanDiagnostic(q3: q3), as: "human-results")
        try audit(sets)
    }

    func humanDiagnostic(q3: JointQuery, correction: CorrectionQuery? = nil) throws -> [String] {
        // Separate diagnostic on linked, out-of-scope customer turns.
        // No agent messages, credit details or real transaction history.
        let human = try Corpus.Human.read()
        let names = Lexicon(Corpus.Human.labels)
        var report = ["route\tturns\tclarified\tunrouted\twrongAnswers\twrongFollowups\tbothClarified"]
        for route in Variant.allCases where route != .correct || correction != nil {
            var clarified = 0, silent = 0, wrong = 0, follow = 0, complete = 0
            for chat in human {
                var history = History(), memory = QuestionMemory()
                var exact = true
                guard chat.count == 2, chat.allSatisfy({ $0.answer == .clarify }) else {
                    throw LabError.invalid("Invalid banking diagnostic")
                }
                for (i, turn) in chat.enumerated() {
                    let actual: Frame?
                    if let correction, route == .correct {
                        actual = correction.turn(turn.input, memory: &memory, lexicon: names)
                    } else {
                        actual = predict(turn.input, variant: route, history: history, memory: &memory,
                                         lexicon: names, q3: q3)
                    }
                    if actual == .clarify { clarified += 1 }
                    else {
                        exact = false
                        if actual == nil { silent += 1 }
                        else { wrong += 1; if i > 0 { follow += 1 } }
                    }
                    let order = route.tracksOrder ? JointLanguage.mentions(turn.input, history, names) : []
                    history.append(actual, mentions: order)
                }
                if exact { complete += 1 }
            }
            report.append(([route.rawValue] + [clarified + silent + wrong, clarified, silent, wrong, follow, complete]
                .map(String.init)).joined(separator: "\t"))
        }
        return report
    }

    private func audit(_ sets: [Corpus]) throws {
        let details = try String(contentsOfFile: "\(Self.path)/results.tsv.turns", encoding: .utf8)
            .split(separator: "\n").map { $0.components(separatedBy: "\t") }
        var report = ["corpus\troute\tanswerable\tcorrect\tabsent\tdeclined\tmisranked\tunsupportedAnswered\tabsentBeforeError\tabsentAfterError"]
        for route in [Variant.forget, .recover] {
            let stored = details.filter { $0[1] == route.rawValue }
            var index = 0
            for set in sets {
                let names = Lexicon(set.labels)
                var good = 0, absent = 0, declined = 0, wrong = 0, unsafe = 0, downstream = 0
                for (d, chat) in try set.read().enumerated() {
                    var memory = QuestionMemory(), failed = false
                    for (position, item) in chat.enumerated() {
                        let (actual, ranking) = turn(item.input, memory: &memory, lexicon: names, remember: route == .recover)
                        let gold = item.answer
                        let items = actual.primary.names == gold.primary.names && actual.other?.names == gold.other?.names
                        let dates = actual.primary.dates == gold.primary.dates && actual.other?.dates == gold.other?.dates
                        guard index < stored.count, stored[index] == [
                            set.rawValue, route.rawValue, String(d), String(position), gold.op.rawValue,
                            actual.op.rawValue, actual == gold ? "1" : "0", items ? "1" : "0", dates ? "1" : "0"
                        ] else { throw LabError.invalid("Q4 search audit disagrees with SQLite replay") }
                        index += 1
                        if gold == .clarify {
                            if actual != .clarify { unsafe += 1 }
                        } else if actual == gold {
                            good += 1
                        } else if !ranking.frames.contains(gold) {
                            absent += 1
                            if failed { downstream += 1 }
                        } else if actual == .clarify { declined += 1 }
                        else { wrong += 1 }
                        if actual != gold { failed = true }
                    }
                }
                let n = good + absent + declined + wrong
                report.append(([set.rawValue, route.rawValue] +
                    [n, good, absent, declined, wrong, unsafe, absent - downstream, downstream].map(String.init))
                    .joined(separator: "\t"))
            }
            guard index == stored.count else { throw LabError.invalid("Incomplete audit") }
        }
        try write(report, as: "coverage")
    }

    private func write(_ rows: [String], as name: String) throws {
        try (rows.joined(separator: "\n") + "\n").write(toFile: "\(Self.path)/\(name).tsv",
                                                      atomically: true, encoding: .utf8)
    }
}

/// Post-scoring inspection only. Never feed the reference selection back
/// into the chat. Cross-check every turn against stored SQLite decisions.
extension RecoveryQuery {
    func inspectRepairs() throws {
        let raw = try String(contentsOfFile: "\(Self.path)/results.tsv.turns", encoding: .utf8)
        let recorded = raw.split(separator: "\n").filter { $0.hasPrefix("Recovery\trecover\t") }
        let chats = try Corpus.Recovery.read()
        let names = Lexicon(Corpus.Recovery.labels)
        guard recorded.count == 200 && chats.count == 50 else { throw LabError.invalid("Incomplete recovery study") }
        var report = ["chat\tturn\tclarifiedFirst\tusedPending\toutcome\tcorrectCandidate\tcorrectTopScore\toperation\titems\tdates"]
        for (d, chat) in chats.enumerated() {
            var memory = QuestionMemory()
            var previous: Frame?
            for (i, current) in chat.enumerated() {
                let space = RepairSpace(current.input, memory: memory, lexicon: names)
                let (actual, rank) = turn(current.input, memory: &memory, lexicon: names)
                let gold = current.answer
                let items = actual.primary.names == gold.primary.names && actual.other?.names == gold.other?.names
                let dates = actual.primary.dates == gold.primary.dates && actual.other?.dates == gold.other?.dates
                let row = ["Recovery", "recover", String(d), String(i), gold.op.rawValue, actual.op.rawValue,
                           actual == gold ? "1" : "0", items ? "1" : "0", dates ? "1" : "0"]
                guard recorded[d * 4 + i] == row.joined(separator: "\t") else {
                    throw LabError.invalid("Repair inspection diverged at \(current.group)")
                }
                defer { previous = actual }
                guard d < 38 && i > 0 && chat[i-1].answer == .clarify else { continue }
                let present = rank.frames.contains(gold)
                let outcome: String
                if actual == gold { outcome = "correct" }
                else if !present { outcome = "absent" }
                else if space.blocked { outcome = "unresolved" }
                else if space.unsafe { outcome = "guard" }
                else if actual == .clarify { outcome = "declined" }
                else { outcome = "wrong" }
                let flags = [present, rank.best == gold, actual.op == gold.op, items, dates]
                report.append(([current.group, String(i+1), previous == .clarify ? "1" : "0",
                                space.resumption == nil ? "0" : "1", outcome] + flags.map { $0 ? "1" : "0" })
                                .joined(separator: "\t"))
            }
        }
        guard report.count == 39 else { throw LabError.invalid("Incomplete repair pairs") }
        print(report.joined(separator: "\n"))
    }
}
