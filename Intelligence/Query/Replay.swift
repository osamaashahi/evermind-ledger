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
                    verifier: Verifier? = nil, joint: JointQuery? = nil) async throws {
        let variants = Variant.original + (verifier == nil ? [] : [.verified]) + (joint == nil ? [] : [.joint])
        var rows = ["corpus\tvariant\t" + Metrics.header]
        var diagnostics = ["corpus\tvariant\tdialogue\tposition\texpected\tpredicted\texact\titems\tdates"]
        for set in sets {
            let results = try await measure(set, using: model, verifier: verifier, joint: joint,
                                            variants: variants, diagnostics: &diagnostics)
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
                                joint: JointQuery?, variants: [Variant], diagnostics: inout [String]) async throws -> [Variant: Metrics] {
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
                                                variant: variant, verifier: verifier, joint: joint,
                                                lexicon: lexicon, purchases: purchases)
                if variant == .current { baseline = answers }
                guard baseline.count == turns.count, answers.count == turns.count else {
                    throw LabError.invalid("Incomplete dialogue")
                }
                for i in turns.indices {
                    let expected = turns[i].answer
                    let actual = answers[i]
                    let items = actual?.primary.names == expected.primary.names && actual?.other?.names == expected.other?.names
                    let dates = actual?.primary.dates == expected.primary.dates && actual?.other?.dates == expected.other?.dates
                    diagnostics.append([set.rawValue, variant.rawValue, String(index), String(i),
                                        expected.op.rawValue, actual?.op.rawValue ?? "none",
                                        actual == expected ? "1" : "0", items ? "1" : "0", dates ? "1" : "0"]
                        .joined(separator: "\t"))
                    results[variant, default: Metrics()].record(expected: turns[i].answer, actual: answers[i],
                                                               baseline: baseline[i], first: i == 0)
                }
            }
        }
        return results
    }

    private static func predict(_ turns: [ChatInput], at file: URL, using model: QueryModel,
                                variant: Variant, verifier: Verifier?, joint: JointQuery?, lexicon: Lexicon,
                                purchases: [Purchase]) async throws -> [Frame?] {
        let store = try LedgerStore(url: file)
        let chat = try await store.newChat().activeChatID
        var history = History()
        var answers = [Frame?]()
        var saved = [(UUID, SpendingReport?)]()
        for turn in turns {
            let input = ChatInput(text: turn.text, day: turn.day, format: turn.format,
                                  currency: turn.currency, chatID: chat)
            let state: LedgerSnapshot
            if variant == .current {
                state = try await store.send(input, suggest: true)
            } else {
                let frame = model.predict(input, history: history, lexicon: lexicon, variant: variant,
                                          verifier: verifier, joint: joint)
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
            history.append(actual, mentions: variant == .joint ? JointLanguage.mentions(input, history, lexicon) : [])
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
