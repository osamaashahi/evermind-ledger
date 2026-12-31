import Foundation
@testable import QueryLedger

enum LabError: Error {
    case invalid(String)
}

let root = "Intelligence/Query"
let output = ".build/query"

struct Turn {
    let group: String
    let input: ChatInput
    let answer: Frame
}

enum Corpus: String {
    case train, validation, Development, Holdout, Fresh, Unfamiliar, Locked, Blind, Legacy, Independent, Novel, Public, Recovery, Human, Challenge

    static let benchmarks: [Corpus] = [.Development, .Holdout, .Fresh, .Unfamiliar, .Legacy, .Locked, .Blind]
    static let currency = LedgerCurrency(code: "USD", scale: 2)
    static let format = AmountFormat(locale: Locale(identifier: "en_US"))
    var day: String { self == .Legacy ? "2026-02-01" : "2026-06-18" }

    var labels: [String] {
        switch self {
        case .Legacy: return ["coffee", "tea", "eggs", "milk"]
        case .Challenge:
            return ["soap", "pet treats", "oat milk", "milk", "rent", "bike hire", "noodles", "book",
                    "charger", "train pass", "mangoes", "fuel", "lunch", "parking", "taxi"]
        case .Recovery:
            return ["postage", "shampoo", "batteries", "train fare", "cab", "supper", "laundry",
                    "rice", "apples", "lemonade", "phone credit", "pet food", "bread", "socks", "sandwich"]
        case .Novel:
            return ["dog treats", "petrol", "groceries", "electric bill", "matches", "socks", "pizza", "gym pass",
                    "cleaning", "bus ticket", "ferry", "camera", "eye drops", "flowers", "tea bags"]
        case .Public:
            return ["lunches", "movies", "shoes", "rent", "groceries", "eating out", "car repairs", "gas",
                    "car insurance", "grocery shopping", "dining out", "lunch", "utilities", "gear", "furniture",
                    "petrol", "food", "going out to eat", "clothes", "bills", "coffee", "tires", "booze", "fast food", "beer"]
        case .Independent:
            return ["taxi fare", "dog food", "bread rolls", "heating", "phone credit", "car wash", "magazines",
                    "shampoo", "pasta", "laundry service", "dessert", "train pass", "takeout", "smoothie", "tuition"]
        case .Blind:
            return ["espresso", "sandwich", "vegetables", "noodles", "cat food", "school supplies",
                    "mobile data", "haircut", "gas", "electricity", "mortgage", "bike", "rideshare", "medicine", "juice"]
        case .Unfamiliar, .Locked:
            return ["chai", "train ticket", "groceries", "internet", "gym", "petrol", "books", "taxi", "cinema",
                    "phone bill", "pharmacy", "rice", "water", "takeaway", "laundry"]
        default:
            return ["coffee", "tea", "milk", "bread", "yogurt", "bus", "train", "fuel", "lunch",
                    "dinner", "rent", "eggs", "milk powder", "apples", "parking"]
        }
    }

    var path: String {
        switch self {
        case .train, .validation: return "\(output)/\(rawValue).tsv"
        case .Recovery: return "\(root)/Q4/Recovery.tsv"
        case .Challenge: return "\(root)/Q5/Challenge.tsv"
        case .Human: return "\(output)/q4/human.tsv"
        case .Public, .Novel: return "\(root)/Q3/\(rawValue).tsv"
        case .Independent: return "\(root)/Q2/Independent.tsv"
        case .Legacy, .Blind: return "\(root)/\(rawValue).tsv"
        default: return "EvermindTests/IntentResearch/Assets/Retrieval\(rawValue).tsv"
        }
    }

    // Explicit fixture dates are independent of the model's calendar parser.
    private func scope(_ items: String, _ period: String) throws -> Selection {
        let bounds: Window
        switch period {
        case "*": bounds = .all
        case "today": bounds = .init(start: day, end: self == .Legacy ? "2026-02-02" : "2026-06-19")
        case "yesterday": bounds = .init(start: "2026-06-17", end: day)
        case "thisWeek": bounds = .init(start: "2026-06-15", end: "2026-06-19")
        case "lastWeek": bounds = .init(start: "2026-06-08", end: "2026-06-15")
        case "thisMonth": bounds = .init(start: "2026-06-01", end: "2026-06-19")
        case "lastMonth": bounds = .init(start: "2026-05-01", end: "2026-06-01")
        case "thisYear": bounds = .init(start: "2026-01-01", end: "2026-06-19")
        case "last7": bounds = .init(start: "2026-06-12", end: "2026-06-19")
        case "lastFriday" where self == .Legacy: bounds = .init(start: "2026-01-30", end: "2026-01-31")
        default:
            let components = period.components(separatedBy: "..")
            guard self == .Public, components.count == 2, components[0] < components[1],
                  components.allSatisfy({ PurchaseDay.date($0, zone: .gmt) != nil }) else {
                throw LabError.invalid("Unknown fixture period \(period)")
            }
            bounds = .init(start: components[0], end: components[1])
        }
        let names = items == "*" ? [] : items.components(separatedBy: ",")
        let missing = self == .Challenge ? ["shampoo", "stamps", "dessert"] : []
        guard self == .Legacy || names.allSatisfy((labels + missing).contains) else {
            throw LabError.invalid("Invalid \(rawValue) items")
        }
        return Selection(names, bounds)
    }

    func read(from file: String? = nil) throws -> [[Turn]] {
        var result = [[Turn]]()
        var seen = Set<String>()
        let data = try String(contentsOfFile: file ?? path, encoding: .utf8)
        for (index, line) in data.split(whereSeparator: \.isNewline).enumerated() {
            let fields = line.components(separatedBy: "\t")
            let invalid = LabError.invalid("\(rawValue) row \(index + 1)")
            guard fields.count == 7, !fields[0].isEmpty, !fields[1].isEmpty,
                  let op = Operation(rawValue: fields[2]) else { throw invalid }
            let target: Frame
            if op == .clarify {
                guard fields.dropFirst(3).allSatisfy({ $0 == "-" }) else { throw invalid }
                target = .clarify
            } else {
                let main = try scope(fields[3], fields[4])
                guard op == .compare || (fields[5] == "-" && fields[6] == "-") else { throw invalid }
                let other = op == .compare ? try scope(fields[5], fields[6]) : nil
                guard main != other else { throw invalid }
                target = Frame(op, main, other)
            }
            if result.last?.last?.group != fields[0] {
                guard seen.insert(fields[0]).inserted else { throw invalid }
                result.append([])
            }
            let input = ChatInput(text: fields[1], day: day, format: Self.format, currency: Self.currency)
            result[result.count - 1].append(Turn(group: fields[0], input: input, answer: target))
        }
        guard !result.isEmpty else { throw LabError.invalid("Empty dataset \(rawValue)") }
        return result
    }
}
