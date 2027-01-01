import Foundation

/// Both the dial and the ridge sample the same local civil day at noon.
struct LunarPhase: Equatable, Sendable {
    let fraction: Double
    let lunation: Double
    let yearDay: Int
    let yearLength: Int

    var waxing: Bool { lunation < 0.5 }
    var percent: Int { Int((fraction * 100).rounded()) }
    var solarTurn: Double { Double(yearDay - 1) / Double(yearLength) }

    var name: String {
        let quarter = lunation * 4
        let closest = quarter.rounded()
        if abs(quarter - closest) < 0.084 {
            return ["New moon", "First quarter", "Full moon", "Last quarter", "New moon"][Int(closest)]
        }
        return ["Waxing crescent", "Waxing gibbous", "Waning gibbous", "Waning crescent"][Int(quarter)]
    }

    init(day: String, zone: TimeZone = .current) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        // Retain the civil date if the local zone skipped it (e.g. Samoa in 2011).
        let date: Date
        if let local = PurchaseDay.date(day, zone: zone) {
            date = local
        } else {
            calendar.timeZone = .gmt
            date = PurchaseDay.date(day, zone: .gmt) ?? Date(timeIntervalSince1970: 0)
        }
        yearDay = calendar.ordinality(of: .day, in: .year, for: date) ?? 1
        yearLength = calendar.range(of: .day, in: .year, for: date)?.count ?? 365

        // Truncated geocentric lunar and solar series, Meeus, Astronomical
        // Algorithms, chapters 25 and 47. Time is in Julian centuries from
        // noon UTC on 2000-01-01, with a modern TT correction of about 69s.
        let t = ((date.timeIntervalSince1970 - 946_728_000) / 86_400 + 0.0008) / 36_525
        let d = 297.85019 + 445_267.11140 * t  // Mean elongation
        let s = 357.52911 + 35_999.05029 * t   // Solar anomaly
        let m = 134.96340 + 477_198.86751 * t  // Lunar anomaly
        let f = 93.27210 + 483_202.01752 * t   // Argument of latitude
        func sine(_ degrees: Double) -> Double { sin(degrees * .pi / 180) }

        var elongation = d + 6.2888 * sine(m) + 1.2740 * sine(2*d - m)
        elongation += 0.6583 * sine(2*d) + 0.2136 * sine(2*m)
        elongation -= 2.0997 * sine(s) + 0.0200 * sine(2*s) + 0.1143 * sine(2*f)
        elongation += 0.0588 * sine(2*d - 2*m) + 0.0571 * sine(2*d - s - m)
        elongation += 0.0533 * sine(2*d + m) + 0.0458 * sine(2*d - s)
        elongation -= 0.0409 * sine(s - m) + 0.0347 * sine(d) + 0.0304 * sine(s + m)
        elongation += 0.0153 * sine(2*d - 2*f) - 0.0125 * sine(m + 2*f)
        elongation += 0.0110 * sine(m - 2*f) + 0.0107 * sine(4*d - m)
        let turns = elongation / 360
        lunation = turns - floor(turns)

        let latitude = 5.1281 * sine(f) + 0.2806 * sine(m + f)
            + 0.2777 * sine(m - f) + 0.1732 * sine(2*d - f)
        let c = cos(elongation * .pi / 180) * cos(latitude * .pi / 180)
        let ratio = 0.00257 // Mean Earth–Moon distance in astronomical units.
        let cosine = (ratio - c) / sqrt(1 + ratio * ratio - 2 * ratio * c)
        fraction = min(1, max(0, (1 + cosine) / 2))
    }
}
