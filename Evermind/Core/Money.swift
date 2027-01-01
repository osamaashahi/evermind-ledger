import Foundation
import CoreFoundation

/// Persist both fields. A later change in the device region or currency
/// metadata must never change the meaning of an existing payment.
struct LedgerCurrency: Codable, Equatable, Hashable, Sendable {
    let code: String
    let scale: Int

    // The decimal metadata API can return a default for an unknown code.
    // Limit the picker to currencies the platform recognizes as money.
    private static let supported: [String: LedgerCurrency] = {
        var result: [String: LedgerCurrency] = [:]
        for code in Locale.commonISOCurrencyCodes {
            var digits: Int32 = 0
            var rounding: Double = 0
            guard let identifier = CFStringCreateWithCString(nil, code, CFStringBuiltInEncodings.UTF8.rawValue),
                  CFNumberFormatterGetDecimalInfoForCurrencyCode(identifier, &digits, &rounding),
                  (0...18).contains(digits) else { continue }
            result[code] = LedgerCurrency(code: code, scale: Int(digits))
        }
        return result
    }()

    static var availableCodes: [String] { supported.keys.sorted() }

    static func lookup(_ code: String) -> LedgerCurrency? {
        guard code.utf8.count == 3, code.utf8.allSatisfy({ $0 < 128 }) else { return nil }
        return supported[code.uppercased()]
    }

    static var suggested: LedgerCurrency? {
        Locale.autoupdatingCurrent.currency.flatMap { lookup($0.identifier) }
    }

    var name: String {
        Locale(identifier: "en").localizedString(forCurrencyCode: code) ?? code
    }

    /// Use an exact decimal mantissa, including for values larger than 2^53.
    func formatted(_ minorUnits: Int64, locale: Locale = .autoupdatingCurrent) -> String {
        Self.formatted(minorUnits, scale: scale, locale: locale)
    }

    /// Decimal pads cannot edit thousands separators reliably.
    func editable(_ minorUnits: Int64, locale: Locale = .autoupdatingCurrent) -> String {
        let rendered = formatted(minorUnits, locale: locale)
        guard let separator = locale.groupingSeparator, !separator.isEmpty else { return rendered }
        return rendered.replacingOccurrences(of: separator, with: "")
    }

    fileprivate static func formatted(_ minorUnits: Int64, scale: Int, locale: Locale) -> String {
        guard (0...18).contains(scale) else { return "—" }
        let amount = NSDecimalNumber(
            mantissa: minorUnits.magnitude,
            exponent: Int16(-scale),
            isNegative: minorUnits < 0
        ).decimalValue
        return amount.formatted(.number.locale(locale).precision(.fractionLength(scale)))
    }
}

/// Snapshot the format at input time. Parsing a stored entry never consults
/// the user's current device settings or derives a format from a currency.
struct AmountFormat: Codable, Equatable, Sendable {
    let decimalSeparator: String
    let groupingSeparator: String
    let groupingSize: Int
    let secondaryGroupingSize: Int

    init(locale: Locale = .autoupdatingCurrent) {
        // NumberFormatter can report a secondary size of zero even when
        // Decimal.FormatStyle emits differently sized groups. Use the same
        // renderer for editing and capture, with no country-specific rules.
        let delimiter = locale.groupingSeparator ?? ""
        decimalSeparator = locale.decimalSeparator ?? ""
        groupingSeparator = delimiter
        let sample = Decimal(123456789012345).formatted(.number.locale(locale))
        let groups = delimiter.isEmpty ? [sample] : sample.components(separatedBy: delimiter)
        let primary = groups.count > 1 ? groups[groups.count - 1].count : 0
        groupingSize = primary
        secondaryGroupingSize = groups.count > 2 ? groups[groups.count - 2].count : primary
    }

    private func normalizedGrouping(_ text: String) -> String {
        var whole = text
        // Accept the keyboard equivalent only when the captured locale groups
        // that way. Never reinterpret a decimal point or comma.
        if ["\u{00a0}", "\u{202f}"].contains(groupingSeparator) {
            for space in [" ", "\u{00a0}", "\u{202f}"] where space != groupingSeparator {
                whole = whole.replacingOccurrences(of: space, with: groupingSeparator)
            }
        } else if groupingSeparator == "’" {
            whole = whole.replacingOccurrences(of: "'", with: groupingSeparator)
        }
        return whole
    }

    // Catch the most dangerous ambiguity while the original text is still
    // editable, including amounts adjacent to an ISO code. No auto-conversion.
    func hasAmbiguousGrouping(in text: String) -> Bool {
        guard groupingSize > 0, let group = groupingSeparator.first, groupingSeparator.count == 1 else { return false }
        for numeric in normalizedGrouping(text).split(whereSeparator: { !$0.isNumber && $0 != group && String($0) != decimalSeparator }) {
            let token = numeric.drop(while: { $0 == group })
            guard token.first?.wholeNumberValue == 0,
                  let index = token.firstIndex(of: group),
                  token[..<index].allSatisfy(\.isNumber),
                  token[token.index(after: index)...].prefix(groupingSize).count == groupingSize,
                  token[token.index(after: index)...].prefix(groupingSize).allSatisfy(\.isNumber)
            else { continue }
            return true
        }
        return false
    }

    /// Before currency selection the syntax and positivity are known, but
    /// the allowed precision isn't. Keep the original text for confirmation.
    func validate(_ text: String) throws {
        let amount = try parse(text)
        // Even the least restrictive choice must fit in the ledger.
        _ = try Self.units(amount, scale: amount.fractionCount, currency: nil)
    }

    /// Only for reading immutable receipts or a draft awaiting correction.
    /// A future commit still has to pass the current rules.
    func storedUnits(_ text: String, currency: LedgerCurrency?) throws -> Int64 {
        let amount = try parse(text, historical: true)
        return try Self.units(amount, scale: currency?.scale ?? amount.fractionCount, currency: currency)
    }

    func minorUnits(_ text: String, currency: LedgerCurrency) throws -> Int64 {
        try Self.units(parse(text), scale: currency.scale, currency: currency)
    }

    /// Until the first currency is chosen, use the most precise entered price.
    /// Sum exactly even when the editor combines old and new number formats.
    static func total(_ prices: [(String, AmountFormat)], currency: LedgerCurrency?,
                      locale: Locale = .autoupdatingCurrent) throws -> String? {
        guard !prices.isEmpty else { return nil }
        let parsed = try prices.map { try $0.1.parse($0.0) }
        let scale = currency?.scale ?? parsed.map(\.fractionCount).max() ?? 0
        var sum: Int64 = 0
        for price in parsed {
            let amount = try units(price, scale: scale, currency: currency)
            let result = sum.addingReportingOverflow(amount)
            guard !result.overflow else { throw AmountError.overflow }
            sum = result.partialValue
        }
        let value = LedgerCurrency.formatted(sum, scale: scale, locale: locale)
        return currency.map { "\($0.code) \(value)" } ?? value
    }

    private static func units(_ amount: (digits: [Int64], fractionCount: Int),
                              scale: Int, currency: LedgerCurrency?) throws -> Int64 {
        guard (0...18).contains(scale) else { throw AmountError.unsupported }
        if amount.fractionCount > scale {
            guard let currency else { throw AmountError.unsupported }
            throw AmountError.precision(currency)
        }
        var result: Int64 = 0
        let padding = scale - amount.fractionCount
        for digit in amount.digits + Array(repeating: 0, count: padding) {
            guard result <= (Int64.max - digit) / 10 else { throw AmountError.overflow }
            result = result * 10 + digit
        }
        return result
    }

    private func parse(_ text: String, historical: Bool = false) throws -> (digits: [Int64], fractionCount: Int) {
        guard !decimalSeparator.isEmpty, decimalSeparator != groupingSeparator else {
            throw AmountError.unsupported
        }
        let token = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = token.components(separatedBy: decimalSeparator)
        guard (1...2).contains(parts.count), !parts.contains("") else { throw AmountError.invalid }

        let whole = normalizedGrouping(parts[0])
        let groups = groupingSeparator.isEmpty
            ? [whole] : whole.components(separatedBy: groupingSeparator)
        if groups.count > 1 {
            // Read groups from the right. Only the leading one can be short.
            guard historical || groups[0].first?.wholeNumberValue != 0,
                  groupingSize > 0, secondaryGroupingSize > 0,
                  groups.last?.count == groupingSize,
                  (1...secondaryGroupingSize).contains(groups[0].count),
                  groups.dropFirst().dropLast().allSatisfy({ $0.count == secondaryGroupingSize })
            else { throw AmountError.grouping }
        }

        let fraction = parts.count == 2 ? parts[1] : ""
        var digits: [Int64] = []
        for part in groups + [fraction] {
            for character in part {
                // wholeNumberValue alone also accepts superscripts and other
                // non-decimal numerals. Require one Unicode decimal digit.
                guard character.unicodeScalars.count == 1,
                      character.unicodeScalars.first?.properties.generalCategory == .decimalNumber,
                      let digit = character.wholeNumberValue, (0...9).contains(digit)
                else { throw AmountError.invalid }
                digits.append(Int64(digit))
            }
        }
        guard digits.contains(where: { $0 != 0 }) else { throw AmountError.nonpositive }
        return (digits, fraction.count)
    }
}

enum AmountError: LocalizedError {
    case invalid, nonpositive, grouping, overflow, unsupported
    case precision(LedgerCurrency)

    var errorDescription: String? {
        switch self {
        case .invalid:
            return "Enter a positive amount using digits and the displayed number format."
        case .nonpositive:
            return "Enter an amount greater than zero."
        case .grouping:
            return "Check the grouping separators or enter the amount without grouping."
        case .overflow:
            return "This amount is too large to save."
        case .unsupported:
            return "Choose a supported currency and number format."
        case .precision(let currency):
            if currency.scale == 0 { return "Enter a whole amount for \(currency.code)." }
            let unit = currency.scale == 1 ? "place" : "places"
            return "Use at most \(currency.scale) decimal \(unit) for \(currency.code)."
        }
    }
}
