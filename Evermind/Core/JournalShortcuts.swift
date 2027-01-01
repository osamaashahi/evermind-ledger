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

    // Only replace the current name. Keep quantities, separators and every
    // earlier purchase byte-for-byte, including decimal commas.
    private func fragment(in text: String, format: AmountFormat) -> Substring {
        var tail = text[...]
        for index in text.indices.reversed() where text[index].isNewline || text[index] == "," {
            let after = text.index(after: index)
            if text[index] == ",", index > text.startIndex, after < text.endIndex,
               text[text.index(before: index)].isNumber, text[after].isNumber { continue }
            tail = text[after...]
            break
        }
        var words = tail.split(whereSeparator: \.isWhitespace)[...]
        if let first = words.first, first.first?.isNumber == true {
            if DaybookLanguage.takeQuantity(from: &words, format: format) == nil,
               first.allSatisfy(\.isNumber) {
                words.removeFirst()
            }
        }
        guard let first = words.first else { return text[text.endIndex...] }
        return text[first.startIndex...]
    }

    func composerMatches(_ text: String, format: AmountFormat) -> [String] {
        matches(String(fragment(in: text, format: format)))
    }

    func completing(_ text: String, with name: String, format: AmountFormat) -> String {
        let tail = fragment(in: text, format: format)
        guard matches(String(tail)).contains(name) else { return text }
        return String(text[..<tail.startIndex]) + name + " "
    }

    func matches(_ text: String) -> [String] {
        let prefix = ItemName.key(text)
        guard !prefix.isEmpty, prefix.last?.isLetter == true, text.last?.isWhitespace != true else { return [] }
        return choices.lazy.filter { $0.key.hasPrefix(prefix) && $0.key != prefix }.prefix(3).map(\.name)
    }
}
