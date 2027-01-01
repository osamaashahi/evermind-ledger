import Foundation

/// Extra spellings for *live spending questions* only. Storage keys, manual
/// filters, past answers and price comparisons keep their exact semantics.
/// Full labels are intentional: "egg rolls", "Easter eggs" and "eggplant"
/// aren't substitutes for eggs. Never expand a question by substring.
enum GroceryRecall {
    private static let variants: [String: Set<String>] = {
        let qualifiers: [String: [String]] = [
            "egg": ["desi", "deshi", "farm", "farmed", "farm fresh", "farm-fresh",
                    "organic", "free range", "free-range", "cage free", "cage-free",
                    "white", "brown", "regular", "large", "small", "medium", "fresh",
                    "local", "country", "chicken", "hen", "pasture raised", "pasture-raised"],
            "milk": ["fresh", "whole", "full cream", "full-cream", "organic", "raw",
                     "pasteurized", "pasteurised", "skim", "skimmed", "low fat", "low-fat",
                     "cow", "buffalo", "goat", "lactose-free", "lactose free"],
            "bread": ["brown", "white", "whole wheat", "whole-wheat", "wholemeal", "multigrain", "sourdough"],
            "rice": ["basmati", "brown", "white", "jasmine", "sella", "long grain", "short grain"]
        ]
        return qualifiers.reduce(into: [:]) { result, pair in
            let names = ItemName.spellings(pair.key)
            result[pair.key] = Set(names + pair.value.flatMap { prefix in
                names.map { prefix + " " + $0 }
            })
        }
    }()

    static func contains(_ label: String, for name: String) -> Bool {
        variants[ItemName.identity(name)]?.contains(ItemName.key(label)) == true
    }

    static func selection(for name: String, known: Set<String>) -> SpendingQuery.Selection? {
        guard let allowed = variants[ItemName.identity(name)] else {
            // “Desi egg” and “desi eggs” may be the same explicit product.
            // Do not broaden this to other eggs or change durable identities.
            let key = ItemName.key(name)
            guard let space = key.lastIndex(of: " ") else { return nil }
            let noun = String(key[key.index(after: space)...])
            guard contains(key, for: noun) else { return nil }
            let prefix = String(key[...space])
            let alternatives = ItemName.spellings(noun).map { prefix + $0 }.filter(known.contains)
            guard alternatives.count == 1, alternatives[0] != key else { return nil }
            return .named(alternatives)
        }
        let plain = Set(ItemName.spellings(name))
        let matches = known.intersection(allowed)
        let qualified = matches.subtracting(plain)
        guard !qualified.isEmpty else { return nil }
        let labels = (matches.isDisjoint(with: plain) ? [] : [name]) + qualified.sorted()
        return .variants(of: name, labels: labels)
    }
}
