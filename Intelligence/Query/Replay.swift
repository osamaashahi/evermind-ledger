import Foundation
@testable import QueryLedger

/// An experimental entry point available only in this executable. A model
/// cannot see the reference answer or invoke an entry, edit or deletion.
private extension LedgerStore {
    func answerInLab(_ input: ChatInput, plan: Frame) throws -> LedgerSnapshot {
        try capture(input)
        return try database.transaction {
            try saveAnswer(to: input.id, query: plan.query)
            return try readSnapshot()
        }
    }
}

enum Replay {
    static func run(_ model: QueryModel, sets: [Corpus], destination: String,
                    verifier: Verifier? = nil, joint: JointQuery? = nil, recovery: RecoveryQuery? = nil,
                    correction: CorrectionQuery? = nil) async throws {
        let variants: [Variant]
        if correction != nil {
            guard recovery != nil, joint != nil else { throw LabError.invalid("Q5 requires Q3 and Q4 baselines") }
            variants = Variant.allCases
        } else if recovery != nil {
            variants = Variant.allCases.filter { $0 != .correct }
        } else {
            variants = Variant.original + (verifier == nil ? [] : [.verified]) + (joint == nil ? [] : [.joint])
        }
        var rows = ["corpus\tvariant\t" + Metrics.header]
        var diagnostics = ["corpus\tvariant\tdialogue\tposition\texpected\tpredicted\texact\titems\tdates"]
        if correction != nil { diagnostics[0] += "\tmissingItem\tmissingDate" }
        // Each corpus uses an independent directory, seed and dialogue
        // snapshots. Preserve input order in both published files.
        typealias Batch = (Int, [Variant: Metrics], [String])
        let batches = try await withThrowingTaskGroup(of: Batch.self) { group in
            var completed = [Batch]()
            for (index, set) in sets.enumerated() {
                group.addTask {
                    var detail = [String]()
                    let scores = try await measure(set, using: model, verifier: verifier, joint: joint,
                                                   recovery: recovery, correction: correction,
                                                   variants: variants, diagnostics: &detail)
                    return (index, scores, detail)
                }
                if recovery == nil || index >= 2 {
                    if let batch = try await group.next() { completed.append(batch) }
                }
            }
            for try await batch in group { completed.append(batch) }
            return completed.sorted { $0.0 < $1.0 }
        }
        for (index, results, detail) in batches {
            let set = sets[index]
            diagnostics.append(contentsOf: detail)
            for variant in variants {
                guard let score = results[variant] else { throw LabError.invalid("Missing variant") }
                let row = "\(set.rawValue)\t\(variant.rawValue)\t" + score.row
                print(row)
                rows.append(row)
            }
        }
        try (diagnostics.joined(separator: "\n") + "\n").write(toFile: destination + ".turns", atomically: true,
                                                            encoding: .utf8)
        try (rows.joined(separator: "\n") + "\n").write(toFile: destination, atomically: true, encoding: .utf8)
    }

    private static func measure(_ set: Corpus, using model: QueryModel, verifier: Verifier?,
                                joint: JointQuery?, recovery: RecoveryQuery?, correction: CorrectionQuery?,
                                variants: [Variant], diagnostics: inout [String]) async throws -> [Variant: Metrics] {
        let groups = try set.read()
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: folder) }
        let original = folder.appendingPathComponent("seed.sqlite")
        let purchases = try await Grounding.seed(set, at: original)
        let lexicon = Lexicon(purchases.map(\.item))
        var results = [Variant: Metrics]()
        for (index, turns) in groups.enumerated() {
            var baseline = [Frame?]()
            for variant in variants {
                let copy = folder.appendingPathComponent("\(index)-\(variant.rawValue).sqlite")
                try fm.copyItem(at: original, to: copy)
                let answers = try await predict(turns.map(\.input), at: copy, using: model,
                                                variant: variant, verifier: verifier, joint: joint, recovery: recovery,
                                                correction: correction, lexicon: lexicon, purchases: purchases)
                if variant == .current { baseline = answers }
                guard baseline.count == turns.count, answers.count == turns.count else {
                    throw LabError.invalid("Incomplete dialogue")
                }
                for i in turns.indices {
                    let expected = turns[i].answer
                    let actual = answers[i]
                    let items = actual?.primary.names == expected.primary.names && actual?.other?.names == expected.other?.names
                    let dates = actual?.primary.dates == expected.primary.dates && actual?.other?.dates == expected.other?.dates
                    var detail = [set.rawValue, variant.rawValue, String(index), String(i),
                                  expected.op.rawValue, actual?.op.rawValue ?? "none",
                                  actual == expected ? "1" : "0", items ? "1" : "0", dates ? "1" : "0"]
                    if correction != nil { detail += scopeLoss(expected, actual) }
                    diagnostics.append(detail.joined(separator: "\t"))
                    results[variant, default: Metrics()].record(expected: turns[i].answer, actual: answers[i],
                                                               baseline: baseline[i], first: i == 0)
                }
            }
        }
        return results
    }

    private static func predict(_ turns: [ChatInput], at file: URL, using model: QueryModel,
                                variant: Variant, verifier: Verifier?, joint: JointQuery?, recovery: RecoveryQuery?,
                                correction: CorrectionQuery?, lexicon: Lexicon, purchases: [Purchase]) async throws -> [Frame?] {
        let store = try LedgerStore(url: file)
        let chat = try await store.newChat().activeChatID
        var history = History(), memory = QuestionMemory()
        var answers = [Frame?]()
        var saved = [(UUID, SpendingReport?)]()
        for turn in turns {
            let input = ChatInput(text: turn.text, day: turn.day, format: turn.format,
                                  currency: turn.currency, chatID: chat)
            let state: LedgerSnapshot
            if variant == .current {
                state = try await store.send(input, suggest: true)
            } else {
                let frame: Frame?
                if let correction, variant == .correct {
                    frame = correction.turn(input, memory: &memory, lexicon: lexicon)
                } else if let recovery, let joint {
                    frame = recovery.predict(input, variant: variant, history: history, memory: &memory,
                                             lexicon: lexicon, q3: joint)
                } else {
                    frame = model.predict(input, history: history, lexicon: lexicon, variant: variant,
                                          verifier: verifier, joint: joint)
                }
                state = try await store.answerInLab(input, plan: frame ?? .clarify)
            }
            guard let message = state.currentChatMessages.last, message.id == input.id,
                  message.input == input, message.parts.isEmpty, message.proposal == nil,
                  message.suggestionAttempt == nil, message.prediction == nil, message.attempt == nil,
                  state.purchases == purchases, state.pending.isEmpty,
                  state.waitingForPrice.isEmpty, state.editHistory.isEmpty
            else { throw LabError.invalid("Non-read-only route in \(variant.rawValue)") }
            if let query = message.query {
                let report = try await store.answer(for: input.id)
                try Grounding.check(report, for: query, purchases: purchases, messages: state.messages)
                saved.append((input.id, report))
            }
            let actual = message.query.map(Frame.init)
            answers.append(actual)
            history.append(actual, mentions: variant.tracksOrder ? JointLanguage.mentions(input, history, lexicon) : [])
        }
        await store.close()
        let reopened = try LedgerStore(url: file)
        for (id, report) in saved {
            guard try await reopened.answer(for: id) == report else {
                throw LabError.invalid("Changed answer on restart")
            }
        }
        await reopened.close()
        return answers
    }
}
