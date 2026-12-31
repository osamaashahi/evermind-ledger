import Foundation
@testable import QueryLedger

/// One local session per conversation. A pending selection is never a
/// completed query and cannot become the earlier side of a comparison.
struct QuestionMemory {
    private(set) var answered = History()
    private(set) var pending: Unresolved?

    mutating func recordCorrection(_ frame: Frame, from space: RepairSpace, unresolved: Unresolved?) {
        record(frame, from: space, remember: false)
        if frame == .clarify && !space.command { pending = unresolved }
    }
    private var chatID: UUID?

    func context(for input: ChatInput) -> (History, Unresolved?) {
        guard chatID == input.chatID, !input.text.hasPrefix("/") else { return (History(), nil) }
        return (answered, pending)
    }

    mutating func record(_ frame: Frame, from space: RepairSpace, remember: Bool = true) {
        let newTopic = chatID != space.input.chatID || space.fresh
        if newTopic { answered = History() }
        chatID = space.input.chatID
        let keep = remember && frame == .clarify && !space.command &&
            (pending == nil || newTopic) && !space.abandoned
        pending = keep ? Unresolved(space.signals) : nil
        let mentioned = space.signals.e.mentions
        let order = mentioned.isEmpty ? space.resumption?.names ?? [] : mentioned
        answered.append(frame, mentions: order)
    }
}

/// Only matched ledger identities, calendar bounds and semantic tags
/// survive one clarification. No question text or receipt amounts.
struct Unresolved {
    enum Need: String {
        case period, method, merchant, payer, time, limit, grouping, other, uncertain
    }
    let names: [String]
    let dates: [Window]
    let metric: Operation?
    let requirements: Set<Need>

    // Q5 can retain a blocked scope across at most two explicit edits.
    // Q4 always builds a new pending request from a single turn.
    let edits: Int
    init(names: [String], dates: [Window], metric: Operation?, needs: Set<Need>, edits: Int) {
        self.names = names
        self.dates = dates
        self.metric = metric
        requirements = needs
        self.edits = edits
    }

    init?(_ signal: QuerySignal) {
        edits = 0
        let e = signal.e
        guard e.mentions.count <= 12, e.dates.count <= 2,
              !e.mentions.isEmpty || !e.dates.isEmpty || signal.metric != nil else { return nil }
        names = e.mentions
        dates = e.dates
        metric = signal.metric
        var needed = Set<Need>()
        let tags = e.constraints
        if signal.vague { needed.insert(.period) }
        if signal.any("paid", "spent", "pays", "spends") && signal.otherPayer { needed.insert(.payer) }
        if tags.contains("paymentMethod") { needed.insert(.method) }
        if !tags.isDisjoint(with: ["location", "merchant"]) { needed.insert(.merchant) }
        if !tags.isDisjoint(with: ["attribution", "otherSubject"]) { needed.insert(.payer) }
        if tags.contains("timeFilter") { needed.insert(.time) }
        if tags.contains("grouping") { needed.insert(.grouping) }
        if tags.contains("unboundNumber") { needed.insert(.limit) }
        if !tags.isDisjoint(with: ["unit", "unknownMeasure", "otherAmount", "multipleResults", "hypothetical"]) {
            needed.insert(.other)
        }
        if needed.isEmpty { needed.insert(.uncertain) }
        requirements = needed
    }

    /// Evidence used only while generating candidates for an immediate
    /// correction. Never put a hypothetical prior in QuestionMemory.answered.
    var anchor: Frame? {
        let a = Selection(names, dates.first ?? .all)
        if metric == .compare || dates.count == 2 {
            if dates.count == 2 && dates[0] != dates[1] {
                return Frame(.compare, a, Selection(names, dates[1]))
            }
            if names.count == 2 && names[0] != names[1] {
                return Frame(.compare, Selection([names[0]], a.dates), Selection([names[1]], a.dates))
            }
            return nil
        }
        return Frame(metric ?? .total, a)
    }
}

struct QuerySignal {
    let e: Evidence
    let words: Set<String>
    let phrase: String

    init(_ e: Evidence) {
        self.e = e
        words = Set(e.tokens)
        phrase = " " + e.tokens.joined(separator: " ") + " "
    }

    func any(_ keys: String...) -> Bool { !words.isDisjoint(with: keys) }
    func contains(_ parts: String...) -> Bool { parts.contains { phrase.contains(" " + $0 + " ") } }

    var otherPayer: Bool {
        for (i, token) in e.tokens.enumerated() where i > 0 && ["paid", "spent", "pays", "spends"].contains(token) {
            let subject = e.tokens[i-1]
            if ["i", "i'm", "have", "had", "was", "been", "am", "has", "is", "amount", "you", "ever",
                "money", "what", "total", "how", "much", "that", "they", "we", "all", "actually", "also",
                "already", "recently", "last", "just", "usually", "payments", "charges", "@date", "@item"].contains(subject) { continue }
            if i > 1 && ["what", "much", "has", "that", "did"].contains(e.tokens[i-2]) { return true }
        }
        return false
    }

    var vague: Bool {
        any("lately", "recent", "recently", "sometime", "recentish") && !contains("most recent", "most recently")
            || contains("past few", "last few", "a while", "these days", "a bit ago", "other day")
    }

    /// A feature shared by short and full questions. The learned scorer
    /// still chooses among all legal operations and clarification.
    var metric: Operation? {
        if any("compare", "comparison", "compared", "versus", "vs", "difference", "against") ||
            contains("side by side", "stack up", "stacks up", "next to", "more on", "more than") { return .compare }
        if any("highest", "biggest", "largest", "priciest", "costliest", "maximum", "expensive") ||
            contains("the most i", "the most at once", "most money") { return .largest }
        if any("lowest", "smallest", "cheapest", "minimum", "least") { return .smallest }
        if any("earliest", "oldest", "initial", "first") { return .first }
        if any("latest", "newest", "last") || contains("most recent", "most recently", "when did") { return .latest }
        if any("average", "avg") || any("mean") && !contains("i mean", "by that i mean") { return .average }
        if contains("how many", "number of", "how often") || any("count") { return .count }
        if contains("what did i spend on", "what was spent on") && e.mentions.isEmpty && !any("everything") {
            return .list
        }
        if any("sum", "total", "combined", "altogether") || contains("how much", "add up", "add them up", "amount to") {
            return .total
        }
        if any("list", "show", "fetch", "find", "receipts", "view", "pull", "display", "individual", "each", "history", "breakdown", "itemize") || contains("walk me through", "one by one") {
            return .list
        }
        if reset && contains("did i", "was there", "were there") { return .exists }
        if ["any", "did", "were", "was", "have", "are", "is", "has"].contains(e.tokens.first ?? "") {
            return .exists
        }
        if any("spending", "spend", "spent", "cost", "amount", "paid", "pay") { return .total }
        return nil
    }

    var reset: Bool {
        contains("new question", "different question", "start over", "never mind", "forget that",
                 "forget it", "new topic", "something else", "ignore that question", "scratch that", "forget the question", "cancel that")
            || any("nevermind", "unrelated", "reset", "cancel")
    }

    var withdrawal: Bool {
        any("ignore", "drop", "disregard", "forget", "remove", "regardless", "anywhere", "everywhere",
            "anytime", "ditch", "skip", "scrap", "lose", "waive")
            || contains("no filter", "no limit", "no minimum", "doesn't matter", "does not matter", "without the",
                        "leave out", "don't filter", "not just", "no need", "whole day", "do not filter",
                        "any amount", "any size", "any price", "all amounts", "any method", "all methods",
                        "all payment", "any payment", "every payment", "how i paid", "every store", "all stores",
                        "any store", "any merchant", "all merchants", "every shop", "all shops", "any shop",
                        "any time", "all day", "never mind which", "no matter")
    }

    func resolves(_ need: Unresolved.Need) -> Bool {
        switch need {
        case .period: return !e.dates.isEmpty && !vague
        case .method: return withdrawal && any("card", "cards", "cash", "method", "methods", "payment", "payments",
                                              "tender", "online", "account", "accounts", "paid", "pay", "wallet", "credit", "debit")
        case .merchant: return withdrawal && any("store", "stores", "shop", "shops", "seller", "seller's", "merchant",
                                                "merchants", "vendor", "vendors", "place", "places", "where", "anywhere",
                                                "everywhere", "location", "locations", "outlet", "business")
        case .payer: return (any("mine", "myself", "own") || contains("i meant", "i mean", "i paid", "i spent", "just me", "only me"))
                && !any("we", "our", "their") && !otherPayer
        case .time: return withdrawal && any("day", "time", "hour", "hours", "morning", "evening", "afternoon", "anytime")
        case .limit: return withdrawal && any("limit", "amount", "minimum", "maximum", "cutoff", "threshold", "filter", "price", "size")
        case .grouping: return contains("one total", "together", "combined") || withdrawal && any("grouping", "breakdown")
        case .other: return withdrawal && any("weight", "quantity", "unit", "units", "measure", "volume", "average", "rate") && metric != nil
        case .uncertain: return !e.dates.isEmpty || !e.mentions.isEmpty || metric != nil
        }
    }
}
