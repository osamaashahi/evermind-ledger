import Foundation
@testable import QueryLedger

extension JointSpace {
    /// Check unresolved words after the known ledger labels and dates have
    /// been removed. A currency conversion is outside the query algebra.
    private static let denominations: Set<String> = {
        let locale = Locale(identifier: "en")
        var names = Set<String>()
        for code in Locale.commonISOCurrencyCodes {
            if let name = locale.localizedString(forCurrencyCode: code)?.lowercased().split(separator: " ").last {
                names.insert(String(name))
                names.insert(name + "s")
            }
        }
        return names
    }()

    var unsupported: Bool {
        let e = evidence
        let words = Set(e.tokens)
        let phrase = " " + e.tokens.joined(separator: " ") + " "
        func contains(_ terms: [String]) -> Bool {
            terms.contains { phrase.contains(" " + $0 + " ") }
        }
        let hard = ["noAntecedent", "unboundNumber", "paymentMethod", "attribution", "otherSubject",
                    "invalidRemoval", "unit", "otherAmount", "multipleResults", "location"]
        guard constraints.isDisjoint(with: hard), !e.tokens.isEmpty,
              input.text.utf8.count <= 600, Lexicon.tokens(input.text).count <= 64,
              words.isDisjoint(with: ["lately", "usually", "excessive", "normally", "usual", "enough", "ago"]),
              !contains(["past few", "last few", "too much", "which month", "which week", "which year",
                         "a lot", "these days", "a while", "gone up", "gone down"]) else {
            return true
        }
        // Relative judgments need a specified benchmark. "Most recently"
        // can ask for the last receipt, whereas "recently" has no boundary.
        if words.contains("recently") && !contains(["most recently"]) { return true }
        if e.history.last == nil && e.mentions.count < 2 && e.dates.count < 2 &&
            !words.isDisjoint(with: ["more", "less", "higher", "lower", "increased", "decreased"]) {
            return true
        }
        if e.dates.contains(where: { ($0.start ?? "") > input.day }) { return true }
        return requestsConversion
    }

    var requestsConversion: Bool {
        let e = evidence
        if let i = e.tokens.lastIndex(of: "in"), i + 1 < e.tokens.count,
           !Self.denominations.isDisjoint(with: e.tokens.dropFirst(i + 1)) { return true }
        return false
    }

    var global: Bool {
        let phrase = " " + evidence.tokens.joined(separator: " ") + " "
        return evidence.tokens.contains("everything") || phrase.contains(" all items ") || phrase.contains(" all expenses ")
    }

    /// A frequency in a preamble can be incidental. Permit the proposal
    /// only when the entire selection is restated without qualifications.
    var hasStandaloneRequest: Bool {
        guard constraints == ["grouping"], !evidence.dates.isEmpty,
              let split = input.text.firstIndex(of: ".") else { return false }
        let text = String(input.text[input.text.index(after: split)...])
        let body = ChatInput(text: text, day: input.day, format: input.format, currency: input.currency)
        let request = Evidence(input: JointLanguage.normalized(body), lexicon: lexicon,
                               history: History(), reference: nil)
        guard let head = request.tokens.first else { return false }
        return ["what", "how", "which", "show", "list", "sum", "count"].contains(head)
            && request.constraints.isEmpty && request.mentions == evidence.mentions && request.dates == evidence.dates
    }

    func aligned(in ranking: Ranking) -> Frame? {
        let proposal = ranking.best
        let e = evidence
        let words = Set(e.tokens)
        // Keep distinct named operands apart in explicit comparisons.
        // A repeated name, or a date comparison, can have shared items.
        if proposal.op == .compare && e.mentions.count >= 2 && e.dates.count <= 1,
           Set(e.mentions).count == e.mentions.count, let other = proposal.other,
           !Set(proposal.primary.names).isDisjoint(with: other.names),
           !words.isDisjoint(with: ["compare", "versus", "vs", "against"]) {
            let partitions = ranking.frames.indices.filter { i in
                let f = ranking.frames[i]
                guard let b = f.other, f.primary.dates == b.dates else { return false }
                return Set(f.primary.names + b.names) == Set(e.mentions)
                    && !f.primary.names.isEmpty && !b.names.isEmpty && Set(f.primary.names).isDisjoint(with: b.names)
            }
            // "A and B versus C" has a stronger boundary than a list
            // separator. Determine the split from delexicalized tokens.
            let markers = e.tokens.indices.filter { ["vs", "versus", "against", "with"].contains(e.tokens[$0]) }
            if markers.count == 1, let boundary = markers.first {
                let n = e.tokens[..<boundary].filter { $0 == "@item" }.count
                let first = Set(e.mentions.prefix(n))
                let matches = partitions.filter { Set(ranking.frames[$0].primary.names) == first }
                if let i = matches.max(by: { ranking.scores[$0] < ranking.scores[$1] }) { return ranking.frames[i] }
            }
            if let i = partitions.max(by: { ranking.scores[$0] < ranking.scores[$1] }) {
                return ranking.frames[i]
            }
        }
        // A comparison edit can explicitly bind a new date to one known
        // side. Require a unique match before privileging the aligned frame.
        if let last = e.history.last, let other = last.other,
           let date = e.dates.first, e.dates.count == 1, !e.mentions.isEmpty,
           last.primary.names != other.names, proposal.op == .compare,
           !words.isDisjoint(with: ["change", "move", "switch", "shift", "replace"]) {
            let target = Selection(e.mentions, date)
            let aligned = ranking.frames.filter { f in
                f.op == .compare && ((f.primary == target && f.other == other && last.primary.names == target.names)
                    || (f.other == target && f.primary == last.primary && other.names == target.names))
            }
            if aligned.count == 1 { return aligned[0] }
        }
        // Narrowing a group must not silently select the complementary
        // subset. Operation, period and named subset still come from search.
        if !e.mentions.isEmpty && words.contains("only") && e.history.last != nil &&
            words.isDisjoint(with: ["exclude", "remove", "except", "drop", "minus", "without"]) {
            let named = Set(e.mentions)
            if let i = ranking.frames.indices.filter({
                Set(ranking.frames[$0].primary.names) == named && ranking.frames[$0].other == nil
            }).max(by: { ranking.scores[$0] < ranking.scores[$1] }),
               proposal.other == nil && proposal != .clarify {
                return ranking.frames[i]
            }
        }
        return nil
    }
}
