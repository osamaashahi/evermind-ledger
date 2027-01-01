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
        "pack": "pack", "packs": "pack"
    ]

    /// Only user-entered quantities may omit the unit. Keep stored labels
    /// and general language parsing strict so prices never become counts.
    static func entered(_ text: String, decimalSeparator: String) -> LedgerQuantity? {
        let value = text.trimmingCharacters(in: .whitespaces)
        if !value.isEmpty && value.allSatisfy(\.isNumber) {
            return parse(value + " pcs")
        }
        return parse(value, decimalSeparator: decimalSeparator)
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
        default: return ["pack"]
        }
    }

    var per: String {
        switch unit {
        case "L", "mL": return "L"
        case "kg", "g": return "kg"
        case "lb", "oz": return "lb"
        case "pcs", "dozen": return "pc"
        default: return "pack"
        }
    }

    fileprivate var normalized: Decimal {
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
        ItemName.spellings(id.name).contains { $0.contains(term) }
    }

    static func groups(in snapshot: LedgerSnapshot, matching search: String = "") -> [Self] {
        let term = ItemName.key(search)
        // An edit increments a revision. It does not turn an older purchase
        // into the latest one when several were made on the same day.
        let originals = snapshot.editHistory
        func order(_ purchase: Purchase) -> Int64 {
            originals[purchase.id]?.first?.revision ?? purchase.revision
        }
        let entries = snapshot.purchases.filter { $0.quantity != nil }.sorted { lhs, rhs in
            if lhs.paidDay != rhs.paidDay { return lhs.paidDay > rhs.paidDay }
            let left = snapshot.recordedMS[lhs.id] ?? .min
            let right = snapshot.recordedMS[rhs.id] ?? .min
            if left != right { return left > right }
            return order(lhs) > order(rhs)
        }
        var positions: [Key: Int] = [:]
        var groups: [Self] = []
        for purchase in entries {
            guard let price = purchase.unitPrice else { continue }
            let key = Key(name: ItemName.identity(purchase.item), currency: price.currency, per: price.per)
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
