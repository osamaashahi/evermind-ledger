import Foundation

/// Stored quantities have a dot separator, a single space, and a known unit.
/// The user-facing parser may accept a different captured decimal separator.
struct LedgerQuantity: Equatable, Sendable {
    let count: String
    let unit: String
    private let value: Decimal

    var label: String { "\(count) \(unit)" }

    private static let units: [String: String] = [
        "l": "L", "liter": "L", "liters": "L", "litre": "L", "litres": "L",
        "ml": "mL", "milliliter": "mL", "milliliters": "mL", "millilitre": "mL", "millilitres": "mL",
        "kg": "kg", "kilogram": "kg", "kilograms": "kg",
        "lb": "lb", "lbs": "lb", "pound": "lb", "pounds": "lb",
        "oz": "oz", "ounce": "oz", "ounces": "oz",
        "g": "g", "gram": "g", "grams": "g",
        "pc": "pcs", "pcs": "pcs", "piece": "pcs", "pieces": "pcs", "unit": "pcs", "units": "pcs",
        "dozen": "dozen", "dozens": "dozen", "doz": "dozen",
        "kwh": "kWh", "kilowatt-hour": "kWh", "kilowatt-hours": "kWh",
        "pack": "pack", "packs": "pack"
    ]

    static func isElectricity(_ item: String) -> Bool {
        ["electricity", "electricity bill", "electric bill", "power bill"].contains(ItemName.key(item))
    }

    /// The name can follow the measurement ("433 units of electricity").
    /// Keep generic counts distinct from explicit pieces until we know it.
    /// Stored quantities always go through parse instead and never change.
    struct Input {
        private let quantity: LedgerQuantity
        private let generic: Bool

        init?(_ text: String, decimalSeparator: String, allowCount: Bool = false) {
            let raw = text.trimmingCharacters(in: .whitespaces)
            let bare = allowCount && !raw.isEmpty && raw.allSatisfy(\.isNumber)
            guard let parsed = LedgerQuantity.parse(bare ? raw + " pcs" : raw, decimalSeparator: decimalSeparator)
            else { return nil }
            let unit = raw.drop(while: { !$0.isLetter }).lowercased()
            self.quantity = parsed
            self.generic = bare || unit == "unit" || unit == "units"
        }

        func resolved(for item: String) -> LedgerQuantity {
            guard generic, LedgerQuantity.isElectricity(item) else { return quantity }
            return LedgerQuantity(count: quantity.count, unit: "kWh", value: quantity.value)
        }
    }

    static func entered(_ text: String, decimalSeparator: String, item: String = "") -> LedgerQuantity? {
        Input(text, decimalSeparator: decimalSeparator, allowCount: true)?.resolved(for: item)
    }

    static func parse(_ text: String) -> LedgerQuantity? {
        parse(text, decimalSeparator: ".")
    }

    static func parse(_ text: String, decimalSeparator: String) -> LedgerQuantity? {
        guard !decimalSeparator.isEmpty, text.utf8.count <= 100,
              !text.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
        else { return nil }
        let input = text.trimmingCharacters(in: .whitespaces)
        guard let split = input.firstIndex(where: \.isLetter),
              let unit = units[input[split...].lowercased()]
        else { return nil }
        let parts = input[..<split].trimmingCharacters(in: .whitespaces)
            .components(separatedBy: decimalSeparator)
        // Bound the mantissa so cross-products with any positive Int64 charge
        // remain exact, even when comparing grams with kilograms.
        guard parts.count <= 2, !parts.contains(""), parts[0].count <= 9,
              parts.count == 1 || parts[1].count <= 6 else { return nil }

        var digits: UInt64 = 0
        for part in parts {
            for scalar in part.unicodeScalars {
                guard scalar.properties.generalCategory == .decimalNumber,
                      let digit = Character(scalar).wholeNumberValue else { return nil }
                digits = digits * 10 + UInt64(digit)
            }
        }
        guard digits > 0 else { return nil }
        let scale = parts.count == 1 ? 0 : parts[1].count
        let number = NSDecimalNumber(mantissa: digits, exponent: -Int16(scale), isNegative: false)
        return LedgerQuantity(count: number.stringValue, unit: unit, value: number.decimalValue)
    }

    // Region chooses examples only. An entered unit is always authoritative.
    static func examples(locale: Locale = .autoupdatingCurrent) -> String {
        locale.measurementSystem == .metric ? "2 L or 500 g" : "2 lb or 8 oz"
    }

    var compatibleUnits: [String] {
        switch unit {
        case "L", "mL": return ["L", "mL"]
        case "kg", "g": return ["kg", "g"]
        case "lb", "oz": return ["lb", "oz"]
        case "pcs", "dozen": return ["pcs", "dozen"]
        default: return [unit]
        }
    }

    var per: String {
        switch unit {
        case "L", "mL": return "L"
        case "kg", "g": return "kg"
        case "lb", "oz": return "lb"
        case "pcs", "dozen": return "pc"
        default: return unit
        }
    }

    var normalized: Decimal {
        switch unit {
        case "mL", "g": return value / 1000
        case "oz": return value / 16
        case "dozen": return value * 12
        default: return value
        }
    }

    func unitPrice(amountMinor: Int64, currency: LedgerCurrency) -> LedgerUnitPrice? {
        guard amountMinor > 0, (0...18).contains(currency.scale) else { return nil }
        return LedgerUnitPrice(quantity: self, amountMinor: amountMinor, currency: currency)
    }
}

/// Retain the original operands. A price per unit is a ratio, never a
/// payment to be rounded and written back into the journal.
struct LedgerUnitPrice: Equatable, Sendable {
    let quantity: LedgerQuantity
    let amountMinor: Int64
    let currency: LedgerCurrency

    var per: String { quantity.per }
    var minorPerUnit: Decimal { Decimal(amountMinor) / quantity.normalized }
    var label: String { "\(currency.code) \(formatted(minorPerUnit)) / \(per)" }

    /// Signed difference in minor units. Cross-multiply before dividing so
    /// equality and direction are exact even for repeating decimal rates.
    func difference(from other: Self) -> Decimal? {
        guard currency == other.currency, per == other.per else { return nil }
        let a = quantity.normalized
        let b = other.quantity.normalized
        return (Decimal(amountMinor) * b - Decimal(other.amountMinor) * a) / (a * b)
    }

    /// Only the displayed magnitude is rounded (ties to even). Keep a small
    /// nonzero change visible instead of describing it as a zero cost.
    func formatted(_ minor: Decimal, locale: Locale = .current, compact: Bool = false) -> String {
        var value = minor.magnitude
        var rounded = Decimal()
        NSDecimalRound(&rounded, &value, 0, .bankers)
        let small = value > 0 && rounded == 0
        let displayed = Decimal(sign: .plus, exponent: -currency.scale, significand: small ? 1 : rounded)
        let minimum = compact ? 0 : currency.scale
        let text = displayed.formatted(.number.locale(locale).precision(.fractionLength(minimum...currency.scale)))
        return (minor < 0 ? "−" : "") + (small ? "<" : "") + text
    }
}

extension Purchase {
    var unitPrice: LedgerUnitPrice? {
        quantity.flatMap(LedgerQuantity.parse)?.unitPrice(amountMinor: amountMinor, currency: currency)
    }

    var unitPriceLabel: String? { unitPrice?.label }

    var priceSeriesKey: LedgerPriceSeries.Key? {
        guard let unitPrice else { return nil }
        return .init(name: item, currency: currency, per: unitPrice.per, variety: variety)
    }

    var itemWithVariety: String {
        variety.map { item + " · " + $0 } ?? item
    }
}

extension PurchaseDraft {
    func unitPrice(in currency: LedgerCurrency) -> LedgerUnitPrice? {
        guard let amount = try? minorUnits(in: currency) else { return nil }
        return quantity.flatMap(LedgerQuantity.parse)?.unitPrice(amountMinor: amount, currency: currency)
    }
}

struct LedgerPriceSeries: Identifiable, Sendable {
    struct Key: Hashable, Sendable {
        let name: String
        let currency: LedgerCurrency
        let per: String
        let variety: String?

        // A missing variety is a separate group. A shop, on the other hand,
        // is a place to compare prices for the same product.
        init(name: String, currency: LedgerCurrency, per: String, variety: String? = nil) {
            self.name = ItemName.identity(name)
            self.currency = currency
            self.per = per
            self.variety = variety.map(ItemName.key)
        }
    }

    struct Record: Identifiable, Sendable {
        let purchase: Purchase
        let price: LedgerUnitPrice
        var id: UUID { purchase.id }
    }

    let id: Key
    private(set) var records: [Record]
    var latest: Record { records[0] }

    private init(id: Key, first: Record) {
        self.id = id
        self.records = [first]
    }

    func matches(_ term: String) -> Bool {
        ItemName.spellings(id.name).contains { name in
            if let variety = id.variety { return (name + " " + variety).contains(term) }
            return name.contains(term)
        }
    }

    /// Pick the latest measured purchase at each named shop before sorting by
    /// price. A historical discount must never replace a more recent price.
    var latestByShop: [Record] {
        var seen = Set<String>()
        let latest = records.filter { record in
            guard let shop = record.purchase.shop else { return false }
            let key = ItemName.key(shop)
            return !key.isEmpty && seen.insert(key).inserted
        }
        return latest.sorted { ($0.price.difference(from: $1.price) ?? 0) < 0 }
    }

    /// Unknown quantities allow a receipt lookup, never a unit price ranking.
    static func latestUnmeasuredByShop(for purchase: Purchase, in snapshot: LedgerSnapshot?) -> [Purchase] {
        guard let snapshot, purchase.quantity == nil else { return [] }
        let name = ItemName.identity(purchase.item)
        let variety = purchase.variety.map(ItemName.key)
        let matches = newestFirst(in: snapshot) { row in
            row.quantity == nil && row.shop != nil && row.currency == purchase.currency &&
                ItemName.identity(row.item) == name && row.variety.map(ItemName.key) == variety
        }
        var seen = Set<String>()
        return matches.filter { row in
            guard let shop = row.shop else { return false }
            let key = ItemName.key(shop)
            return !key.isEmpty && seen.insert(key).inserted
        }
    }

    /// Anchor comparisons to the opened receipt, including when it is an
    /// older purchase. Without a measurement only compare receipt totals.
    static func purchases(for purchase: Purchase, in snapshot: LedgerSnapshot) -> [Purchase] {
        let name = ItemName.identity(purchase.item)
        let variety = purchase.variety.map(ItemName.key)
        let unit = purchase.unitPrice?.per
        return newestFirst(in: snapshot) { row in
            row.currency == purchase.currency && ItemName.identity(row.item) == name &&
                row.variety.map(ItemName.key) == variety && (unit == nil || row.unitPrice?.per == unit)
        }
    }

    static func previousPurchase(before purchase: Purchase, in rows: [Purchase]) -> Purchase? {
        guard let index = rows.firstIndex(where: { $0.id == purchase.id }) else { return nil }
        return rows.dropFirst(index + 1).first
    }

    private static func newestFirst(in snapshot: LedgerSnapshot, where included: (Purchase) -> Bool) -> [Purchase] {
        // An edit increments a revision. It does not turn an older purchase
        // into the latest one when several were made on the same day.
        let originals = snapshot.editHistory
        func order(_ purchase: Purchase) -> Int64 {
            originals[purchase.id]?.first?.revision ?? purchase.revision
        }
        return snapshot.purchases.filter(included).sorted { lhs, rhs in
            if lhs.paidDay != rhs.paidDay { return lhs.paidDay > rhs.paidDay }
            let left = snapshot.recordedMS[lhs.id] ?? .min
            let right = snapshot.recordedMS[rhs.id] ?? .min
            if left != right { return left > right }
            return order(lhs) > order(rhs)
        }
    }

    static func groups(in snapshot: LedgerSnapshot, matching search: String = "") -> [Self] {
        let term = ItemName.key(search)
        let entries = newestFirst(in: snapshot) { $0.quantity != nil }
        var positions: [Key: Int] = [:]
        var groups: [Self] = []
        for purchase in entries {
            guard let price = purchase.unitPrice else { continue }
            let key = Key(name: purchase.item, currency: price.currency, per: price.per, variety: purchase.variety)
            let record = Record(purchase: purchase, price: price)
            if let position = positions[key] {
                groups[position].records.append(record)
            } else {
                positions[key] = groups.count
                groups.append(Self(id: key, first: record))
            }
        }
        return term.isEmpty ? groups : groups.filter { $0.matches(term) }
    }
}
