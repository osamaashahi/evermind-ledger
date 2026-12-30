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
        ["onion", "onions"], ["carrot", "carrots"], ["egg", "eggs"]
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
    }

    let items: Selection
    let from: String?
    let until: String?

    /// Civil dates, inclusive lower bound and exclusive upper bound.
    init(items: Selection, from: String? = nil, until: String? = nil) {
        self.items = items
        self.from = from
        self.until = until
    }

    func validated() throws -> SpendingQuery {
        for day in [from, until].compactMap({ $0 }) {
            guard PurchaseDay.date(day, zone: .gmt) != nil else { throw SpendingError.invalidRange }
        }
        if let from, let until, from >= until { throw SpendingError.invalidRange }
        switch items {
        case .all:
            return self
        case .named(let names):
            let labels = names.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            guard !labels.isEmpty, labels.allSatisfy({
                !$0.isEmpty && !$0.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
            }) else { throw SpendingError.emptySelection }
            return SpendingQuery(items: .named(ItemName.unique(labels)), from: from, until: until)
        }
    }

    var namedItems: [String]? {
        if case .named(let labels) = items { return labels }
        return nil
    }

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

    /// Chat questions supply all dates or a fixed half-open interval. Never
    /// turn an incomplete interval or an empty named selection into "all".
    init?(question: SpendingQuery) {
        guard let scope = try? question.validated() else { return nil }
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

    var labels: [String] {
        if case .named(let names) = selection { return names }
        return []
    }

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
