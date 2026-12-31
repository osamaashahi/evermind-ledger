import Foundation
@testable import QueryLedger

typealias Operation = SpendingQuery.Metric

/// Absolute civil day bounds. The empty pair is the all-dates selection.
struct Window: Hashable {
    let start: String?
    let end: String?
    static let all = Window(start: nil, end: nil)

    init(start: String?, end: String?) {
        self.start = start
        self.end = end
    }

    init(_ range: QuestionDates.Range) {
        self.init(start: range.from, end: range.until)
    }
}

struct Selection: Hashable {
    /// Empty means all items. An unresolved selection must become a
    /// clarification before constructing a Selection.
    let names: [String]
    let dates: Window

    init(_ names: [String], _ dates: Window) {
        self.names = Array(Set(names.map(ItemName.identity))).sorted()
        self.dates = dates
    }

    init(_ scope: SpendingQuery.Scope) {
        self.init(scope.query.namedItems ?? [], Window(start: scope.from, end: scope.until))
    }

    var scope: SpendingQuery.Scope {
        .init(items: names.isEmpty ? .all : .named(names), from: dates.start, until: dates.end)
    }
}

struct Frame: Hashable {
    let op: Operation
    let primary: Selection
    let other: Selection?

    static let clarify = Frame(.clarify, Selection([], .all))

    init(_ op: Operation, _ primary: Selection, _ other: Selection? = nil) {
        precondition((op == .compare) == (other != nil))
        self.op = op
        self.primary = primary
        self.other = other
    }

    init(_ query: SpendingQuery) {
        self.init(query.metric, Selection(query.scope), query.against.map(Selection.init))
    }

    var query: SpendingQuery {
        if op == .clarify { return .clarification }
        let s = primary.scope
        return SpendingQuery(items: s.items, from: s.from, until: s.until, metric: op, against: other?.scope)
    }
}

/// History belongs to one replay of one chat. Do not carry money, expected
/// answers or arbitrary message text into subsequent model calls.
struct History {
    private(set) var last: Frame?
    private(set) var earlier: Frame?

    // For Q3, remember the order of selected ledger identities separately
    // from Selection, whose sorted representation is deliberately set-like.
    private(set) var order = [String]()

    mutating func append(_ frame: Frame?, mentions: [String] = []) {
        let selected = frame?.primary.names ?? []
        var seen = Set<String>()
        let announced = mentions.filter { selected.contains($0) && seen.insert($0).inserted }
        if announced.count == selected.count { order = announced }
        else if Set(order) != Set(selected) { order = [] }
        earlier = last
        last = frame?.op == .clarify ? nil : frame
        if last == nil { earlier = nil }
    }
}

/// The only item vocabulary at inference comes from the ledger. Multiword
/// labels win over matching prefixes. The scorer never sees raw item names.
struct Lexicon {
    let known: Set<String>
    private var names = [String: String]()
    private var maxLength = 0
    var identities: Set<String> { Set(names.values) }

    init(_ labels: [String]) {
        known = Set(labels.map(ItemName.key))
        for label in labels {
            for key in ItemName.spellings(label) {
                let words = Self.tokens(key)
                if words.isEmpty { continue }
                names[words.joined(separator: " ")] = ItemName.identity(label)
                maxLength = max(maxLength, words.count)
            }
        }
    }

    static func tokens(_ text: String) -> [String] {
        let cleaned = text.precomposedStringWithCompatibilityMapping.lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "all-time", with: "all time")
            .replacingOccurrences(of: "'ve", with: " have")
            .replacingOccurrences(of: "'s", with: "")
        return cleaned.split { !$0.isLetter && !$0.isNumber && $0 != "-" && $0 != "'" }.map(String.init)
    }

    func longest(in words: [String], at i: Int) -> (String, Int)? {
        for n in stride(from: min(words.count - i, maxLength), through: 1, by: -1) {
            if let name = names[words[i..<(i + n)].joined(separator: " ")] { return (name, n) }
        }
        return nil
    }
}

struct Evidence {
    let history: History
    let tokens: [String]
    let mentions: [String]
    let dates: [Window]
    let reference: Frame?
    let unseenReference: Bool
    let unsafe: Bool

    init(input: ChatInput, lexicon: Lexicon, history: History, reference: Frame?) {
        self.history = history
        self.reference = reference
        let previous = history.last?.primary.names ?? []
        let previousOther = history.last?.other?.names ?? []
        let vocabulary = lexicon.identities.union(previous).union(previousOther)
        let requested = (reference?.primary.names ?? []) + (reference?.other?.names ?? [])
        unseenReference = !Set(requested).isSubset(of: vocabulary)
        var words = Lexicon.tokens(input.text)
        // In a comparison edit the connective separates two dates. It
        // cannot be consumed as part of a single continuous date range.
        if history.last?.other != nil, words.contains("change") || words.contains("replace") {
            words = words.map { $0 == "to" ? "with" : $0 }
        }
        var abstract = [String](), items = [String](), windows = [Window]()
        var i = 0
        while i < min(64, words.count) {
            if let (name, n) = lexicon.longest(in: words, at: i) {
                items.append(name)
                abstract.append("@item")
                i += n
            } else if let (period, n) = Self.temporal(words, at: i, day: input.day) {
                windows.append(period)
                abstract.append(period == .all ? "@all" : "@date")
                i += n
            } else {
                abstract.append(words[i])
                i += 1
            }
        }
        // "Those N days" can only refer back to a range of that length.
        if let previous = history.last?.primary.dates, let a = previous.start, let b = previous.end,
           let j = abstract.firstIndex(of: "those"), j + 2 < abstract.count,
           let count = Int(abstract[j + 1]), (1...366).contains(count),
           abstract[j + 2] == "days", PurchaseDay.offset(a, by: count) == b {
            abstract.replaceSubrange((j + 1)...(j + 2), with: ["period"])
        }
        if abstract.contains("@date") && words.contains("overall") && !words.contains("ever") {
            // "Overall" can emphasize the total within an explicit period.
            abstract.removeAll { $0 == "@all" }
            windows.removeAll { $0 == .all }
        }
        tokens = abstract
        mentions = items
        dates = windows
        // Do not reinterpret unsupported numeric constraints or quantifiers
        // as date-free spending. The ledger contains no payer or merchant.
        let unsupported: Set<String> = [
            "why", "where", "who", "whose", "we", "he", "she", "his", "her", "their", "our",
            "budget", "budgeted", "afford", "payer", "cash", "card", "debit", "credit", "account",
            "merchant", "shop", "store", "category", "categories", "brand", "split", "share", "owe",
            "refund", "refunded", "income", "reimbursed", "tax", "salary", "tomorrow", "someone", "somebody", "percent", "percentage",
            "morning", "afternoon", "night", "evening", "pm", "payday", "kilos", "liters",
            "litres", "weight", "quantity", "kilograms", "gallons", "cheaper", "median", "hour", "hours",
            "never", "not", "unit", "units", "fees", "annually", "weekly", "monthly", "daily", "season", "seasons"
        ]
        let hasUnresolved = abstract.contains { $0.contains(where: \.isNumber) || unsupported.contains($0) }
        let needsHistory = !Set(abstract).isDisjoint(with: ["those", "that", "same", "it", "them", "these", "instead"])
        let phrase = " " + abstract.joined(separator: " ") + " "
        let unitPrice = phrase.contains(" per @item ") && !phrase.contains(" per @item payment ")
            && !phrase.contains(" per @item transaction ") && !phrase.contains(" per @item purchase ")
        let namedPayer = abstract.indices.contains { j in
            j + 2 < abstract.count && ["did", "has", "does"].contains(abstract[j])
                && !["i", "you"].contains(abstract[j+1])
                && ["pay", "buy", "get", "spend", "paid", "purchase", "bought"].contains(abstract[j+2])
        }
        unsafe = hasUnresolved || namedPayer || unitPrice || (phrase.contains(" next ") && !phrase.contains(" next to ")) || (needsHistory && history.last == nil) || words.count > 64
            || words.isEmpty || input.text.utf8.count > 600
    }

    private static func temporal(_ words: [String], at index: Int, day: String) -> (Window, Int)? {
        let word = words[index]
        if word == "ever" || word == "overall" { return (.all, 1) }
        if word == "all" && index + 1 < words.count && ["time", "dates"].contains(words[index + 1]) {
            return (.all, 2)
        }
        guard QuestionDates.canStart(word) else { return nil }
        let tail = words[index...].prefix(12)
        for count in (1...tail.count).reversed() {
            let text = tail.prefix(count).joined(separator: " ")
            if let range = QuestionDates.parse(text, day: day) { return (Window(range), count) }
        }
        return nil
    }
}
