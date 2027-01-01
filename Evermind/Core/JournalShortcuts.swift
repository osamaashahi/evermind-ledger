import Foundation

/// Only navigation is accepted from outside the app. No prefilled amounts,
/// user text, file names or actions can be supplied by the caller.
enum JournalShortcut: String, CaseIterable {
    case new, today, ask

    init?(url: URL) {
        guard let intent = Self.allCases.first(where: {
            url.absoluteString == "sumrise://" + $0.rawValue
        }) else { return nil }
        self = intent
    }
}

/// Derived from current purchases only. No second history or stored predictions.
struct JournalSuggestions {
    private struct Candidate {
        let key: String
        let name: String
        let day: String
        var frequency: Int
    }

    private let choices: [Candidate]
    let labels: Set<String>

    init(_ snapshot: LedgerSnapshot) {
        var groups: [String: Candidate] = [:]
        var names = snapshot.knownNames
        for item in snapshot.purchases {
            let key = ItemName.key(item.item)
            names.insert(key)
            let id = ItemName.identity(key)
            let count = (groups[id]?.frequency ?? 0) + 1
            if let current = groups[id], current.day >= item.paidDay {
                groups[id]?.frequency = count
            } else {
                groups[id] = Candidate(key: key, name: item.item, day: item.paidDay, frequency: count)
            }
        }
        labels = names
        choices = groups.values.sorted {
            if $0.frequency != $1.frequency { return $0.frequency > $1.frequency }
            if $0.day != $1.day { return $0.day > $1.day }
            return $0.key < $1.key
        }
    }

    func matches(_ text: String) -> [String] {
        let prefix = ItemName.key(text)
        guard !prefix.isEmpty, prefix.last?.isLetter == true, text.last?.isWhitespace != true else { return [] }
        return choices.lazy.filter { $0.key.hasPrefix(prefix) && $0.key != prefix }.prefix(3).map(\.name)
    }
}
