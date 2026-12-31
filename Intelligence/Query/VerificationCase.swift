import Foundation
@testable import QueryLedger

/// Inference input to both verifier heads. Deliberately contains no gold
/// frame, corpus identifier, source amount or expected result.
struct VerificationCase {
    let evidence: Evidence
    let rank: Ranking
    let hybrid: Frame
    let isCommand: Bool
    let coordinatedItems: Bool
    let hints: [String]
    let candidates: [Frame]
    let roles: [Frame: Program]

    init(_ input: ChatInput, history: History, lexicon: Lexicon, model: QueryModel) {
        let native = parse(input, history: history, known: lexicon.known)
        let e = Evidence(input: input, lexicon: lexicon, history: history, reference: native)
        let ranking = model.rank(e)
        roles = Dictionary(uniqueKeysWithValues: e.programs().map { ($0.frame, $0) })
        isCommand = input.text.hasPrefix("/")
        // Missing terms must be retained inside a user-stated enumeration.
        // A trailing courtesy is not an item, nor is a comparison connective.
        let courtesy = ["thanks", "thank", "please"]
        let comma = input.text.split(separator: ",").dropFirst().contains { part in
            Lexicon.tokens(String(part)).first.map { !courtesy.contains($0) } ?? false
        }
        coordinatedItems = comma || !Set(e.tokens).isDisjoint(with: ["and", "or", "plus"])
        let fallback = isCommand ? (native ?? .clarify) : model.combine(ranking, evidence: e)
        evidence = e
        rank = ranking
        hybrid = fallback
        var signals = Self.supportFeatures(e, ranking: ranking)
        // Tokenization strips possessives. Keep the ownership signal when
        // attached to an unrecognized word, excluding contractions and dates.
        let rawWords = input.text.lowercased().replacingOccurrences(of: "’", with: "'")
            .split { !$0.isLetter && $0 != "'" }
        if rawWords.contains(where: { token in
            guard token.hasSuffix("'s") else { return false }
            let stem = String(token.dropLast(2))
            return !["it", "what", "when", "who", "that", "how", "here", "there", "let", "where",
                     "which", "why"].contains(stem) && !QuestionDates.canStart(stem)
                && !lexicon.known.contains(stem) && e.tokens.contains(stem)
        }) { signals.append("ownership") }
        hints = signals
        var frames = [Frame]()
        for f in [fallback, native ?? .clarify, ranking.best] where f != .clarify && !frames.contains(f) {
            frames.append(f)
        }
        // Challenge the first choice with runners-up. The verifier can
        // salvage an alternative operation or a different interpretation of
        // a follow-up while staying inside the same bounded search space.
        let ordered = ranking.frames.indices.sorted { ranking.scores[$0] > ranking.scores[$1] }
        for i in ordered.filter({ ranking.frames[$0] != .clarify }).prefix(5) {
            let option = ranking.frames[i]
            if !frames.contains(option) { frames.append(option) }
        }
        candidates = frames
    }

    private static func supportFeatures(_ e: Evidence, ranking: Ranking) -> [String] {
        var x = Set(e.attributes())
        let constraints = e.constraints
        if !constraints.isEmpty { x.insert("constraint") }
        for flag in constraints { x.insert("issue." + flag) }
        if e.history.last != nil && constraints.isEmpty { x.insert("supportedContinuation") }
        let words = Set(e.tokens)
        let phrase = " " + e.tokens.joined(separator: " ") + " "
        if e.reference == .clarify { x.insert("parser.abstained") }
        if e.reference == nil { x.insert("parser.unrecognized") }
        if let native = e.reference, native != .clarify {
            x.insert(e.unseenReference ? "parser.unmatched" : "parser.grounded")
        }
        if ranking.best.op == .clarify { x.insert("model.abstained") }
        else if ranking.best == e.reference { x.insert("models.agree") }
        if ranking.margin < 1 { x.insert("model.uncertain") }
        if e.history.last == nil && !words.isDisjoint(with: ["it", "those", "them", "same", "both", "that", "again"]) {
            x.insert("context.absent")
        }
        if e.tokens.contains(where: { $0.contains(where: \.isNumber) }) { x.insert("unbound.number") }
        if !words.isDisjoint(with: ["daily", "weekly", "monthly", "yearly", "every", "recurring"]) {
            x.insert("frequency")
        }
        if [" by ", " group ", " per ", " each ", " across "].contains(where: phrase.contains) {
            x.insert("distribution")
        }
        if !words.isDisjoint(with: ["what", "when", "how", "did", "have", "has", "do", "does"]),
           !words.isDisjoint(with: ["i", "my", "me", "mine"]) { x.insert("self") }
        for (a, b) in zip(e.tokens, e.tokens.dropFirst()) {
            if ["at", "from", "near", "in", "by", "over", "during"].contains(a),
               !["@item", "@date", "@all", "the", "those", "that", "my", "all", "each", "total",
                 "a", "an", "both", "one", "once", "first", "last"].contains(b) {
                x.insert("unbound.preposition")
            }
            if ["per", "each"].contains(a), ["transaction", "payment", "purchase", "entry", "expense", "time"].contains(b) {
                x.insert("paymentBasis")
            }
            if ["in", "for", "during", "over"].contains(a), ["this", "that", "those", "same"].contains(b) {
                x.insert("timeReference")
            }
        }
        return x.sorted()
    }

    /// Verify one concrete proposal. Use agreement and compatibility with
    /// stated/previous selections rather than a probability of the label alone.
    func features(for frame: Frame) -> [String] {
        let e = evidence, old = e.history.last
        let model = rank.best
        let words = Set(e.tokens)
        var result: Set<String> = ["bias", "op." + frame.op.rawValue]
        let sources: [(String, Frame?)] = [("model", model), ("parser", e.reference), ("hybrid", hybrid)]
        for (name, other) in sources {
            guard let other, other != .clarify else { result.insert(name + ".none"); continue }
            if other == frame { result.insert(name + ".same") }
            if other.op == frame.op { result.insert(name + ".op") }
            if other.primary.names == frame.primary.names && other.other?.names == frame.other?.names {
                result.insert(name + ".items")
            }
            if other.primary.dates == frame.primary.dates && other.other?.dates == frame.other?.dates {
                result.insert(name + ".period")
            }
        }
        let names = Set(frame.primary.names + (frame.other?.names ?? []))
        let explicit = Set(e.mentions)
        let previous = Set((old?.primary.names ?? []) + (old?.other?.names ?? []))
        let windows = [frame.primary.dates, frame.other?.dates].compactMap { $0 }
        if !names.isSubset(of: previous.union(explicit)) { result.insert("unmatchedName") }
        if !explicit.isSubset(of: names) { result.insert("droppedItem") }
        if !explicit.isEmpty && explicit == names { result.insert("explicitItems") }
        if !e.dates.isEmpty {
            result.insert(Set(e.dates).isSubset(of: windows) ? "explicitPeriod" : "droppedPeriod")
        }
        if let prior = old {
            result.insert("continuation")
            if frame.op == prior.op { result.insert("keptOperation") }
            if e.dates.isEmpty && prior.primary.dates != .all {
                result.insert(windows.contains(prior.primary.dates) ? "keptDate" : "resetDate")
            }
            if explicit.isEmpty && !previous.isEmpty {
                result.insert(previous == names ? "keptItems" : "resetItems")
            }
            if prior.other != nil { result.insert("afterComparison") }
        }
        if e.unseenReference { result.insert("parserUnknown") }
        if e.unsafe { result.insert("unsupported") }
        if rank.margin < 1 { result.insert("lowMargin") }
        if rank.margin >= 4 { result.insert("highMargin") }
        if rank.margin >= 8 { result.insert("veryHighMargin") }
        if let i = rank.frames.firstIndex(of: frame) {
            let gap = rank.scores[rank.bestIndex] - rank.scores[i]
            if gap > 4 { result.insert("modelDisagrees") }
        } else { result.insert("outsideSearch") }
        if !words.isDisjoint(with: ["both", "same", "those", "these", "that", "them", "it"]) {
            result.insert("link")
        }
        if !words.isDisjoint(with: ["also", "include", "add", "without", "drop", "instead", "only", "except"]) {
            result.insert("edit")
        }
        if words.contains("all") || words.contains("everything") { result.insert("widen") }
        if !words.isDisjoint(with: ["full", "entire", "whole"]) && !words.isDisjoint(with: ["ledger", "history"]) {
            result.insert(frame.primary.dates == .all ? "fullPeriod" : "retainedPeriod")
        }
        if let last = old, !last.primary.names.isEmpty, frame.primary.names == last.primary.names,
           !words.isDisjoint(with: ["both", "same", "those", "two", "three", "four", "five"]) {
            result.insert("groupKept")
        }
        if let role = roles[frame] {
            result.insert("itemRole." + role.itemRole)
            result.insert("timeRole." + role.dateRole)
            result.insert("relation." + role.relation)
        }
        // Pair structural evidence with proposal origin. Never use ledger
        // label spellings, absolute dates, or conversation IDs as input.
        let signals = result.sorted()
        for (name, proposed) in sources where proposed == frame {
            for s in signals { result.insert(name + ":" + s) }
        }
        // Condition lexical evidence on the proposed operation or edit.
        // The verifier learns which alternate scopes repair Q1 errors.
        let operation = frame.op.rawValue
        if let index = rank.frames.firstIndex(of: frame) {
            let ahead = rank.scores.filter { $0 > rank.scores[index] }.count
            result.insert("position.\(min(5, ahead))")
        }
        for cue in hints where cue.hasPrefix("w=") || cue.hasPrefix("family=") || cue == "polar" {
            result.insert(operation + "." + cue)
            if let role = roles[frame] {
                if role.itemRole != "stated" { result.insert("items." + role.itemRole + cue) }
                if role.dateRole != "stated" { result.insert("time." + role.dateRole + cue) }
                if role.repeats { result.insert("repeat." + cue) }
            }
        }
        return result.sorted()
    }
}
