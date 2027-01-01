import Foundation

enum ItemName {
    /// Keep the v1 storage key stable. Equivalences are a read-time choice
    /// so no spelling or original text is lost when a purchase is edited.
    static func key(_ label: String) -> String {
        label.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            .folding(options: .caseInsensitive, locale: nil).precomposedStringWithCanonicalMapping
    }

    // Only explicitly verified English pairs are interchangeable. In
    // particular, stripping "s" indiscriminately would damage names like gas.
    private static let pairs = [
        ["onion", "onions"], ["carrot", "carrots"], ["egg", "eggs"],
        ["orange", "oranges"], ["banana", "bananas"], ["apple", "apples"],
        ["lemon", "lemons"], ["lime", "limes"], ["tomato", "tomatoes"],
        ["potato", "potatoes"], ["pear", "pears"], ["mango", "mangoes"],
        ["cucumber", "cucumbers"], ["avocado", "avocados"]
    ]

    static func spellings(_ label: String) -> [String] {
        let normalized = key(label)
        return pairs.first { $0.contains(normalized) } ?? [normalized]
    }

    static func identity(_ label: String) -> String {
        spellings(label)[0]
    }

    static func unique(_ labels: [String]) -> [String] {
        var seen: Set<String> = []
        return labels.filter { seen.insert(identity($0)).inserted }
    }
}

enum SpendingError: LocalizedError, Equatable {
    case emptySelection, invalidRange, overflow, unknownCheckpoint, unavailableSource

    var errorDescription: String? {
        switch self {
        case .emptySelection: return "Choose at least one item or select All items."
        case .invalidRange: return "Choose a valid date range."
        case .overflow: return "The total is too large. Try fewer items or a shorter date range."
        case .unknownCheckpoint: return "This point in history doesn’t belong to this ledger."
        case .unavailableSource: return "This source could not be verified. Refresh the results and try again."
        }
    }
}

struct SpendingQuery: Codable, Equatable, Sendable {
    enum Selection: Codable, Equatable, Sendable {
        case all
        case named([String])
        case category(ExpenseCategory)
        // The labels are alternatives for one broad spending question.
        // A date range can have complete coverage with just one of them.
        case variants(of: String, labels: [String])

        var labels: [String]? {
            switch self {
            case .named(let labels), .variants(_, let labels): return labels
            case .all, .category: return nil
            }
        }

        var category: ExpenseCategory? {
            if case .category(let value) = self { return value }
            return nil
        }
    }

    enum Metric: String, Codable, Sendable {
        case total, count, latest, first, largest, smallest, list, average, exists, compare, clarify, unitPrice
    }

    struct Scope: Equatable, Codable, Sendable {
        let items: Selection
        let from: String?
        let until: String?

        var query: SpendingQuery { SpendingQuery(items: items, from: from, until: until) }
    }

    let items: Selection
    let from: String?
    let until: String?
    // Before conversational retrieval, a saved scope always meant a total.
    private let operation: Metric?
    let against: Scope?
    var metric: Metric { operation ?? .total }
    var scope: Scope { Scope(items: items, from: from, until: until) }

    /// Civil dates, inclusive lower bound and exclusive upper bound.
    init(items: Selection, from: String? = nil, until: String? = nil,
         metric: Metric = .total, against: Scope? = nil) {
        self.items = items
        self.from = from
        self.until = until
        self.operation = metric == .total ? nil : metric
        self.against = against
    }

    // A clarification is a read-only chat turn with no executable scope.
    static let clarification = SpendingQuery(items: .named([]), metric: .clarify)

    func validated() throws -> SpendingQuery {
        guard metric != .clarify, (metric == .compare) == (against != nil) else { throw SpendingError.emptySelection }
        if metric == .unitPrice && namedItems?.count != 1 { throw SpendingError.emptySelection }
        let other = try against?.query.validated().scope
        for day in [from, until].compactMap({ $0 }) {
            guard PurchaseDay.date(day, zone: .gmt) != nil else { throw SpendingError.invalidRange }
        }
        if let from, let until, from >= until { throw SpendingError.invalidRange }
        let selection: Selection
        switch items {
        case .all:
            selection = .all
        case .category:
            selection = items
        case .variants(let name, let labels):
            guard metric != .unitPrice, !labels.isEmpty,
                  labels.allSatisfy({ GroceryRecall.contains($0, for: name) })
            else { throw SpendingError.emptySelection }
            selection = .variants(of: name, labels: ItemName.unique(labels))
        case .named(let names):
            let labels = names.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            guard !labels.isEmpty, labels.allSatisfy({
                !$0.isEmpty && !$0.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
            }) else { throw SpendingError.emptySelection }
            selection = .named(ItemName.unique(labels))
        }
        return SpendingQuery(items: selection, from: from, until: until, metric: metric, against: other)
    }

    var namedItems: [String]? { items.labels }

    func includes(day: String) -> Bool {
        if let from, day < from { return false }
        if let until, day >= until { return false }
        return true
    }
}

struct SpendingCheckpoint: Codable, Equatable, Sendable {
    let storeToken: String
    let revision: Int64
    let operationID: UUID?
}

struct SpendingReport: Equatable, Sendable {
    let query: SpendingQuery
    let checkpoint: SpendingCheckpoint
    let purchases: [Purchase]
    let totals: [LedgerCurrency: Int64]
    let pending: [PurchaseDraft]
    let missing: [String]
    let unfinishedCount: Int
    let isHistorical: Bool

    var priceCards: [String] = []
    // Live presentation only. Historical answers keep the original labels
    // used to identify and erase references to pending items.
    var priceCardDetails: [Int: String] = [:]
    indirect enum Reference: Equatable, Sendable { case report(SpendingReport) }
    var reference: Reference?
    var comparison: SpendingReport? {
        guard case .report(let other) = reference else { return nil }
        return other
    }

    var isComplete: Bool { priceCards.isEmpty && pending.isEmpty && missing.isEmpty && unfinishedCount == 0 }
}

struct PurchaseSource: Identifiable, Equatable, Sendable {
    let purchase: Purchase
    let draft: PurchaseDraft
    let priorDraft: PurchaseDraft?
    let receivedMS: Int64
    let timeZone: String
    var originalText: String? = nil
    var replyText: String? = nil
    var id: Int64 { purchase.revision }
}

extension Sequence where Element == Purchase {
    /// Sum exactly the revisions being shown. Never drop a row or expose
    /// an incomplete dictionary when just one currency overflows.
    func subtotals() throws -> [LedgerCurrency: Int64] {
        var result: [LedgerCurrency: Int64] = [:]
        for entry in self {
            let sum = result[entry.currency, default: 0].addingReportingOverflow(entry.amountMinor)
            guard !sum.overflow else { throw SpendingError.overflow }
            result[entry.currency] = sum.partialValue
        }
        return result
    }
}

/// An editable filter keeps named selections distinct from an explicit reset
/// to "All items", even while the last selected label is being replaced.
struct SpendingFilter: Equatable {
    enum Period: Hashable { case all, day, range }
    var period: Period = .all
    var selection: SpendingQuery.Selection = .all
    var day: String
    var first: String
    var last: String

    init(today: String = PurchaseDay.key(Date())) {
        day = today
        first = today
        last = today
    }

    /// "Today" stays a live shortcut. Earlier journal days use a fixed
    /// one-day range so opening an old total never labels it as today's.
    init(journalDay selected: String, today: String) {
        self.init(today: today)
        first = selected
        last = selected
        period = selected == today ? .day : .range
    }

    /// Chat questions supply all dates or a fixed half-open interval. Never
    /// turn an incomplete interval or an empty named selection into "all".
    init?(question: SpendingQuery) {
        guard let scope = try? question.validated().scope.query else { return nil }
        self.init()
        selection = scope.items
        if scope.from == nil && scope.until == nil { return }
        guard let start = scope.from, let until = scope.until,
              let end = PurchaseDay.offset(until, by: -1) else { return nil }
        period = .range
        first = start
        last = end
        guard (try? query()) == scope else { return nil }
    }

    var labels: [String] { selection.labels ?? [] }

    func contains(_ label: String) -> Bool {
        labels.contains { ItemName.identity($0) == ItemName.identity(label) }
    }

    mutating func toggle(_ label: String) {
        if contains(label) {
            selection = .named(labels.filter { ItemName.identity($0) != ItemName.identity(label) })
        } else {
            selection = .named(labels + [label])
        }
    }

    /// The date picker includes both endpoints. Add one calendar day to the
    /// upper bound in a stable zone, independent of daylight saving or travel.
    func query() throws -> SpendingQuery {
        if period == .all { return try SpendingQuery(items: selection).validated() }
        let start = period == .day ? day : first
        let end = period == .day ? day : last
        guard let until = PurchaseDay.offset(end, by: 1) else { throw SpendingError.invalidRange }
        return try SpendingQuery(items: selection, from: start, until: until).validated()
    }
}
