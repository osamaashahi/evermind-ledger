import Foundation
@testable import QueryLedger

extension RepairSpace {
    /// Check the new utterance too. Withdrawing the old condition does
    /// not grant permission to ignore a different one in the same turn.
    var unsafe: Bool { prohibited(correction: false) }
    var unsafeAfterCorrection: Bool { prohibited(correction: true) }

    private func prohibited(correction: Bool) -> Bool {
        let e = base.evidence
        let s = signals
        guard !abandoned, correction || (!blocked && !s.vague), !s.e.tokens.isEmpty, input.text.utf8.count <= 600,
              Lexicon.tokens(input.text).count <= 64, e.mentions.count <= 12, e.dates.count <= 2,
              !e.dates.contains(where: { ($0.start ?? "") > input.day }) else { return true }
        if s.any("balance", "balances", "transfer", "transfers", "deposit", "withdraw", "dispute",
                 "disputed", "fraud", "fraudulent", "unauthorized", "overdraft", "stolen", "statement",
                 "refund", "refunded", "reversal", "wire", "chargeback", "pin", "routing",
                 "login", "interest", "declined", "decline", "suspicious", "duplicate") { return true }
        if s.contains("which day", "what day", "which date") &&
            s.any("total", "most", "least", "average", "sum") { return true }
        if s.any("lowest", "smallest", "cheapest") && s.any("highest", "largest", "biggest") { return true }
        if s.any("tomorrow", "forecast", "predict", "midnight", "tonight", "tonite") ||
            s.contains("next week", "next year", "next month", "time of day", "just now") { return true }
        if s.otherPayer || unknownOwner || base.requestsConversion || s.any("convert", "converted", "conversion") {
            return true
        }
        if let i = e.tokens.lastIndex(of: "in"),
           let code = e.tokens.dropFirst(i + 1).first?.uppercased(),
           input.text.split(whereSeparator: { !$0.isLetter }).contains(Substring(code)),
           Locale.commonISOCurrencyCodes.contains(code) { return true }
        if correction { return false }
        if resumption == nil {
            if base.unsupported { return true }
            if e.history.last == nil && e.mentions.isEmpty && s.any("it", "them", "those", "these", "both") &&
                !s.contains("is it", "was it") { return true }
            if e.history.last == nil && s.metric == nil && e.mentions.isEmpty && !e.dates.isEmpty { return true }
            return false
        }
        let cleared = resumption?.requirements ?? []
        let checks: [(String, Unresolved.Need)] = [
            ("paymentMethod", .method), ("merchant", .merchant), ("location", .merchant),
            ("otherSubject", .payer), ("attribution", .payer), ("unboundNumber", .limit),
            ("timeFilter", .time), ("grouping", .grouping), ("unit", .other)
        ]
        for (condition, requirement) in checks where base.constraints.contains(condition) {
            if !cleared.contains(requirement) || !s.resolves(requirement) { return true }
        }
        if !base.constraints.isDisjoint(with: ["otherAmount", "invalidRemoval", "multipleResults"]) { return true }
        if cleared.contains(.method) && s.any("only", "just", "instead") &&
            s.any("cash", "debit", "credit", "online", "card") && !s.contains("not just") { return true }
        if cleared.contains(.limit) && s.any("above", "below", "under", "over") && base.constraints.contains("unboundNumber") {
            return true
        }
        return false
    }

    private var unknownOwner: Bool {
        let words = input.text.lowercased().replacingOccurrences(of: "’", with: "'")
            .split { !$0.isLetter && $0 != "'" }
        for word in words where word.hasSuffix("'s") {
            let stem = String(word.dropLast(2))
            if ["it", "what", "when", "who", "that", "how", "here", "there", "let", "where", "why",
                "which", "month", "week", "year", "day"].contains(stem) || QuestionDates.canStart(stem) { continue }
            if signals.words.contains(stem) && !base.lexicon.known.contains(stem) { return true }
        }
        return false
    }

    /// Apply only unambiguous binding constraints. Every returned option
    /// must be present in the search; the model breaks ties within it.
    func preferred(_ ranking: Ranking) -> Frame? {
        let e = base.evidence
        let s = signals
        let winner = ranking.best
        if winner.op == .compare && e.dates.count == 2 && e.dates.first != e.dates.last,
           !s.any("swap", "reverse", "switch", "instead", "replace", "move", "change"),
           let other = winner.other, winner.primary.names == other.names {
            let ordered = Frame(.compare, Selection(winner.primary.names, e.dates[0]),
                                Selection(winner.primary.names, e.dates[1]))
            if ranking.frames.contains(ordered) { return ordered }
        }
        if base.constraints.isEmpty && winner.op == .compare,
           let aligned = base.aligned(in: ranking) { return aligned }
        // Prefer a fully specified request over a low-margin refusal.
        // Retain the distinction between a constrained question and an
        // ordinary request for records on a known item or prior selection.
        guard winner == .clarify, ranking.margin <= 1.5, resumption == nil,
              base.constraints.isEmpty, let op = s.metric, op != .compare,
              !e.unseenReference || !s.e.mentions.isEmpty,
              !s.any("more", "less", "much", "where", "per", "how") || op == .count,
              op != .average, op != .total || s.any("total", "sum") || s.contains("add them up", "add up"),
              !e.mentions.isEmpty || e.history.last != nil else { return nil }
        let names = e.mentions.isEmpty ? e.history.last?.primary.names ?? [] : e.mentions
        let period = e.dates.first ?? e.history.last?.primary.dates ?? .all
        let explicit = Frame(op, Selection(names, period))
        if ranking.frames.contains(explicit) { return explicit }
        return nil
    }
}
