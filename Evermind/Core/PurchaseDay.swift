import Foundation

/// Persist a civil day, never a UTC midnight that moves when the device travels.
enum PurchaseDay {
    static func key(_ date: Date, zone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let values = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", values.year ?? 0, values.month ?? 0, values.day ?? 0)
    }

    /// Shift the captured local date as a calendar value. A day is not
    /// necessarily 24 hours, and the device may now be in another zone.
    static func offset(_ key: String, by days: Int) -> String? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        guard let start = date(key, zone: .gmt),
              let result = calendar.date(byAdding: .day, value: days, to: start),
              calendar.component(.era, from: result) == 1, calendar.component(.year, from: result) <= 9999 else { return nil }
        return Self.key(result, zone: .gmt)
    }

    /// Represent both ends at the same local hour as the stored civil date.
    /// Keep an original date visible after crossing the international date line.
    static func pickerLimit(original: String?, now: Date = .now, zone: TimeZone = .current) -> Date {
        let today = date(key(now, zone: zone), zone: zone) ?? now
        return max(today, original.flatMap { date($0, zone: zone) } ?? today)
    }

    static func date(_ key: String, zone: TimeZone = .current) -> Date? {
        let fields = key.split(separator: "-", omittingEmptySubsequences: false)
        guard fields.count == 3, let year = Int(fields[0]), (1...9999).contains(year),
              let month = Int(fields[1]), (1...12).contains(month),
              let day = Int(fields[2]), (1...31).contains(day) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let components = DateComponents(year: year, month: month, day: day, hour: 12)
        guard let value = calendar.date(from: components), self.key(value, zone: zone) == key
        else { return nil }
        return value
    }
}
