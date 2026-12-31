import Foundation
@testable import QueryLedger

/// Q5 binds the restrictions before comparing scores. The scorer never
/// gets to trade a dropped restriction for a more likely operation.
struct CorrectionScope {
    let space: RepairSpace
    var s: QuerySignal { space.signals }
    var e: Evidence { space.base.evidence }
    var open: Unresolved? { space.resumption }
    var prior: Frame? { open?.anchor ?? e.history.last }

    var reset: Bool {
        space.abandoned || s.contains("forget both questions", "cancel the search", "stop searching")
    }

    var vague: Bool {
        (s.vague || s.contains("other week", "a while back", "few weeks ago", "few days ago"))
            && !(open?.requirements.contains(.period) == true && !e.dates.isEmpty &&
                 (s.any("mean", "meant", "sometime", "specifically") || s.contains("let's say")))
    }

    var metric: Operation? {
        if s.contains("least expensive") { return .smallest }
        if s.contains("the most") && !s.any("recent", "recently", "frequent") { return .largest }
        if s.contains("which cost more", "which was more", "which was higher") { return .compare }
        if s.contains("what did i pay", "how much", "what did i spend", "how much went") &&
            !s.any("average", "largest", "smallest", "versus", "vs", "compare", "compared") &&
            !e.mentions.isEmpty { return .total }
        if s.contains("per payment", "per transaction") && !s.any("list", "each") { return .average }
        if s.contains("can i see", "show me") && !s.any("largest", "smallest", "last", "first", "total", "average") {
            return .list
        }
        if s.contains("average", "mean amount") { return .average }
        if s.contains("just one total", "one total", "combined total") { return .total }
        return s.metric
    }

    private var withdrawal: Bool {
        s.withdrawal || s.any("scratch", "lift", "discard") ||
            s.contains("don't limit", "do not limit", "no amount limit", "any form of payment", "don't group", "ungrouped")
    }

    func resolves(_ need: Unresolved.Need) -> Bool {
        switch need {
        case .period: return !e.dates.isEmpty && !vague
        case .method:
            return withdrawal && s.any("cash", "credit", "debit", "payment", "payments", "paid", "pay",
                                        "method", "methods", "card", "cards", "tender", "wallet", "online")
        case .merchant:
            return s.resolves(need) || (withdrawal && s.any("shop", "store", "merchant", "location", "group", "ungrouped"))
                || (metric == .list && s.contains("each payment instead", "all the transactions ungrouped"))
        case .payer:
            return s.resolves(need) && (s.any("mine", "my", "myself", "own", "me") ||
                                       s.contains("i spent", "i paid", "did i", "have i"))
        case .limit: return withdrawal && s.any("limit", "amount", "minimum", "maximum", "threshold", "cutoff", "price", "filter")
        case .grouping, .other:
            return s.resolves(need) || (metric != nil && (s.any("instead", "ungrouped", "actually", "single") ||
                s.contains("per payment", "per transaction", "transaction amount", "amount per", "don't group", "one total")))
        default: return s.resolves(need)
        }
    }

    var unresolved: Unresolved? {
        guard !reset, !space.command, e.mentions.count <= 12, e.dates.count <= 2,
              space.input.text.utf8.count <= 600, e.tokens.count <= 64 else { return nil }
        let initial = Unresolved(s)
        var requirements = initial?.requirements ?? []
        if vague { requirements.insert(.period) }
        if s.any("planned", "quoted", "predict", "forecast", "budget", "median", "rank", "frequent") {
            requirements.insert(.other)
        }
        if requirements.contains(.limit) && s.any("limit") && !s.any("budget", "split", "share") {
            requirements.remove(.other)
        }
        if requirements.count > 1 { requirements.remove(.uncertain) }
        if let open {
            guard open.edits < 2,
                  !e.mentions.isEmpty || !e.dates.isEmpty || !space.base.constraints.isEmpty else { return nil }
            let stillBlocked = open.requirements.filter { !resolves($0) }
            requirements.remove(.uncertain)
            requirements = requirements.filter { !resolves($0) }
            guard !stillBlocked.isEmpty || !requirements.isEmpty else { return nil }
            requirements.formUnion(stillBlocked)
            return Unresolved(names: e.mentions.isEmpty ? open.names : e.mentions,
                              dates: e.dates.isEmpty ? open.dates : e.dates,
                              metric: metric ?? open.metric, needs: requirements, edits: open.edits + 1)
        }
        guard let initial else { return nil }
        return Unresolved(names: explicitUnknown ?? initial.names, dates: initial.dates, metric: metric,
                          needs: requirements, edits: 0)
    }

    private var newRestriction: Bool {
        let tags = space.base.constraints
        if !tags.isDisjoint(with: ["otherSubject", "unboundNumber", "multipleResults", "location", "unit", "hypothetical"]) { return true }
        if tags.contains("otherAmount") && !(s.any("limit") && resolves(.limit)) { return true }
        if tags.contains("paymentMethod") {
            if open?.requirements.contains(.method) != true || !resolves(.method) { return true }
            // Switching one unsupported payment method to another never clears it.
            let methods = s.words.intersection(["card", "cash", "credit", "debit", "online", "wallet"])
            if methods.count > 1 || (!methods.isEmpty && s.any("instead", "only", "just", "except", "but")
                                    && !s.contains("not just")) { return true }
        }
        if tags.contains("merchant") && !(open?.requirements.contains(.merchant) == true && resolves(.merchant)) { return true }
        if tags.contains("timeFilter") && !resolves(.time) { return true }
        if tags.contains("attribution") && !(resolves(.merchant) && s.any("where")) { return true }
        return false
    }

    var forbidden: Bool {
        if reset || vague || e.tokens.isEmpty || e.mentions.count > 12 || e.dates.count > 2 ||
            space.input.text.utf8.count > 600 || Lexicon.tokens(space.input.text).count > 64 ||
            e.dates.contains(where: { ($0.start ?? "") > space.input.day }) { return true }
        if s.any("planned", "quoted", "forecast", "predict", "tomorrow", "budget", "median", "rank",
                 "frequent", "usually", "typical", "refund", "convert", "conversion", "converted") ||
            s.otherPayer || space.base.requestsConversion || s.contains("per day", "each day", "by day") &&
            !s.contains("not per day") { return true }
        guard let open else { return space.unsafe || newRestriction }
        if !open.requirements.allSatisfy(resolves) || newRestriction { return true }
        // Q4 guards apply even when Q5 can bind a formerly blocked edit.
        // Only the precise reasons for that block can be waived.
        return space.unsafeAfterCorrection
    }

    /// Detect an unrecognized object of a spending question. A missing
    /// item must never turn into an all-item answer. The ledger can
    /// represent an absent named selection without inventing a receipt.
    var explicitUnknown: [String]? {
        let tokens = e.tokens
        let generic: Set<String> = ["all", "any", "anything", "everything", "nothing", "both", "it", "that",
            "this", "those", "these", "them", "each", "either", "one", "two", "my", "the", "same",
            "items", "charges", "charge", "purchases", "purchase", "spending", "expenses", "payments",
            "transactions", "payment", "records", "receipts", "total", "amount", "bill", "day", "days",
            "week", "month", "year", "period", "time", "now", "then", "instead", "please", "combined",
            "together", "during", "over", "in", "from", "at", "to", "for", "on", "and", "or", "plus",
            "just", "only", "whole", "last", "previous", "most", "recent", "date", "dates", "range"]
        guard !space.base.global, !s.withdrawal,
              !s.any("replace", "swap", "switch", "change", "include", "exclude") else { return nil }
        var start: Int?
        if let i = tokens.firstIndex(where: { ["on", "for", "towards"].contains($0) }) {
            start = i + 1
        } else if tokens.starts(with: ["how", "much", "was"]) || tokens.starts(with: ["how", "much", "were"]) {
            start = 3
        }
        guard let start, start < tokens.count else { return nil }
        let tail = tokens[start...].prefix { $0 != "@date" && $0 != "@all" }
        let references = ["it", "them", "both", "that", "this", "there", "these", "those", "either", "each", "same",
                          "everything", "all", "anything", "me", "one", "two", "three", "average", "total", "date"]
        if !Set(tail).isDisjoint(with: references) { return nil }
        // Keep a modifier with its head, even if the head alone occurs
        // in the ledger. "X paper and Y" must never become X, paper, Y.
        let fillers = ["lately", "recently", "recent", "sometime", "ago", "other", "few", "past", "little", "while",
                       "back", "weeks", "altogether", "times", "transaction", "per", "record", "history"]
        let offset = tokens.prefix(start).filter { $0 == "@item" }.count
        var mentions = e.mentions.dropFirst(offset).makeIterator()
        var found = Array(e.mentions.prefix(offset))
        var hasUnknown = false
        for part in tail.split(whereSeparator: { ["and", "or", "plus"].contains($0) }) {
            var words = [String]()
            for token in part {
                if token == "@item" {
                    guard let label = mentions.next() else { return nil }
                    words.append(label)
                } else if !generic.contains(token) && !fillers.contains(token) {
                    guard token.allSatisfy(\.isLetter) else { return nil }
                    words.append(token)
                    hasUnknown = true
                }
            }
            guard words.count <= 4 else { return nil }
            if !words.isEmpty { found.append(words.joined(separator: " ")) }
        }
        found.append(contentsOf: mentions)
        return hasUnknown ? found : nil
    }
}
