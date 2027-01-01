import Foundation

/// Stable, language-independent identifiers. A suggestion is derived only
/// from the item label. It never changes the name or supplies payment data.
enum ExpenseCategory: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case groceries, household, car, utilities, dining, transport
    case health, shopping, entertainment, education, other

    var id: String { rawValue }
    var title: String { rawValue.capitalized }

    /// Prefer a specific phrase such as "water bill" over a single word
    /// like "water". Equally specific conflicting matches stay unclassified.
    static func suggested(for item: String) -> ExpenseCategory {
        let words = tokens(item)
        guard !words.isEmpty else { return .other }
        for length in stride(from: min(words.count, longestPhrase), through: 1, by: -1) {
            var match: ExpenseCategory?
            for start in 0...(words.count - length) {
                let key = length == 1 ? String(words[start]) : words[start..<(start + length)].joined(separator: " ")
                guard let category = vocabulary[key] else { continue }
                if let match, match != category { return .other }
                match = category
            }
            if let match { return match }
        }
        return .other
    }

    private static let locale = Locale(identifier: "en_US_POSIX")

    private static func tokens(_ text: String) -> [Substring] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: locale)
            .split { !$0.isLetter && !$0.isNumber }
    }

    private static let longestPhrase = vocabulary.keys.map { $0.split(separator: " ").count }.max() ?? 1

    // Match whole words and explicit plurals. Short ambiguous labels such
    // as "gas", "bill", "pass" or "ticket" need context.
    private static let vocabulary: [String: ExpenseCategory] = {
        let terms: [ExpenseCategory: [String]] = [
            .groceries: [
                "groceries", "grocery", "supermarket", "grocery store", "kiryana", "rashan", "ration",
                "milk", "milk powder", "dairy", "bread", "egg", "eggs", "yogurt", "yoghurt", "curd",
                "cheese", "butter", "ghee", "rice", "flour", "wheat", "oats", "cereal", "pasta",
                "oil", "cooking oil", "olive oil", "sugar", "salt", "spices", "honey", "jam",
                "dal", "daal", "lentils", "chickpeas", "beans", "meat", "chicken", "beef", "mutton", "fish",
                "fruit", "fruits", "vegetable", "vegetables", "veggies", "onion", "onions", "potato", "potatoes",
                "tomato", "tomatoes", "carrot", "carrots", "cucumber", "cucumbers", "garlic", "ginger", "spinach",
                "orange", "oranges", "banana", "bananas", "apple", "apples", "mango", "mangoes", "mangos",
                "lemon", "lemons", "lime", "limes", "pear", "pears", "avocado", "avocados", "grapes", "berries",
                "water", "juice", "snacks", "biscuits", "tea bag", "tea bags", "tea leaves", "coffee beans", "ground coffee",
                "doodh", "dudh", "dahi", "anda", "anday", "ande", "atta", "aata", "chawal", "cheeni",
                "sabzi", "sabziyan", "aloo", "pyaaz", "pyaz", "tamatar", "gosht", "roti", "naan",
                "دودھ", "دہی", "انڈے", "آٹا", "چاول", "سبزی", "گوشت"
            ],
            .household: [
                "household", "rent", "mortgage", "laundry", "dry cleaning", "cleaning", "cleaner", "detergent",
                "soap", "shampoo", "toothpaste", "tissues", "toilet paper", "dish soap", "mop", "broom",
                "furniture", "sofa", "mattress", "bedding", "coffee table", "coffee maker", "tea kettle",
                "plumber", "electrician", "plumbing", "home repair", "home insurance", "house help", "maid",
                "water tank", "water tanks",
                "water filter", "water filters", "water pump", "water heater", "water dispenser",
                "کرایہ", "کِرایہ", "صابن"
            ],
            .car: [
                "car", "cars", "fuel", "petrol", "gasoline", "diesel", "cng", "gas station", "gas for car",
                "car gas", "gas tank", "gas pump", "petrol pump", "pso", "parking", "toll", "tolls", "m tag", "mtag",
                "mechanic", "tyre", "tyres", "tire", "tires", "oil change", "engine oil", "motor oil",
                "car wash", "car service", "car repair", "car insurance", "car battery", "car rent", "car rental",
                "گاڑی", "پٹرول", "پیٹرول", "ڈیزل"
            ],
            .utilities: [
                "utilities", "utility bill", "utility bills", "electricity", "electric bill", "electric bills",
                "water tanker", "water tankers", "tanker water", "water supply tanker", "water supply tankers",
                "water truck", "water trucks", "water bowser", "water bowsers",
                "pani tanker", "paani tanker", "pani ka tanker", "paani ka tanker", "پانی کا ٹینکر", "پانی ٹینکر",
                "power bill", "power bills", "water bill", "water bills", "water supply", "gas bill", "gas bills",
                "natural gas", "gas cylinder", "sui gas", "heating bill", "sewer", "internet", "wifi", "wi fi",
                "broadband", "phone bill", "phone bills", "mobile bill", "mobile bills", "mobile data", "mobile load",
                "phone recharge", "mobile recharge", "cable bill", "landline", "bijli", "wapda", "k electric", "ke bill",
                "lesco", "iesco", "mepco", "fesco", "pesco", "sngpl", "ssgc", "ptcl", "nayatel", "stormfiber",
                "بجلی", "گیس بل", "گیس کا بل", "پانی کا بل", "انٹرنیٹ"
            ],
            .dining: [
                "dining", "restaurant", "restaurants", "cafe", "coffee", "chai", "tea", "milk tea", "latte",
                "cappuccino", "espresso", "breakfast", "brunch", "lunch", "dinner", "takeaway", "takeout",
                "take out", "food delivery", "pizza", "burger", "burgers", "chicken burger", "fried chicken",
                "biryani", "chicken biryani", "beef biryani", "karahi", "chicken karahi", "mutton karahi",
                "kebab", "kabab", "shawarma", "dhaba", "samosa",
                "foodpanda", "food panda", "uber eats", "doordash", "starbucks", "mcdonalds", "mcdonald s", "kfc",
                "چائے", "بریانی", "کھانا"
            ],
            .transport: [
                "transport", "transportation", "taxi", "taxis", "cab", "cabs", "bus", "buses", "train", "trains",
                "metro", "subway", "tram", "railway", "airfare", "flight", "flights", "bus pass", "train ticket",
                "bus fare", "school bus", "uber", "lyft", "careem", "bykea", "indrive", "in drive", "yango",
                "rickshaw", "rikshaw", "metrobus", "ٹیکسی", "رکشہ", "بس"
            ],
            .health: [
                "health", "doctor", "dentist", "dental", "hospital", "clinic", "pharmacy", "medicine", "medicines",
                "medication", "prescription", "medical", "health insurance", "lab test", "blood test", "therapy",
                "gym", "vitamin", "vitamins", "panadol", "paracetamol", "ibuprofen", "dawai", "دوائی", "ڈاکٹر"
            ],
            .shopping: [
                "shopping", "clothing", "clothes", "shirt", "shirts", "tshirt", "tshirts", "jeans", "trousers",
                "dress", "dresses", "shoes", "sneakers", "jacket", "kurta", "shalwar", "kameez", "bag", "bags",
                "watch", "apple watch", "apple store", "electronics", "laptop", "iphone", "headphones", "charger",
                "phone case", "daraz", "جوتے", "کپڑے"
            ],
            .entertainment: [
                "entertainment", "cinema", "movie", "movies", "theatre", "theater", "concert", "concerts",
                "game", "games", "gaming", "netflix", "spotify", "apple music", "prime video", "youtube premium",
                "disney plus", "playstation", "xbox", "فلم", "سینما"
            ],
            .education: [
                "education", "school", "university", "college", "tuition", "tutor", "school fees", "school uniform",
                "course", "courses", "textbook", "textbooks", "book", "books", "stationery", "notebook",
                "notebooks", "exam fee", "exam fees", "اسکول", "سکول", "کتاب", "کتابیں"
            ]
        ]
        var index: [String: ExpenseCategory] = [:]
        for (category, entries) in terms {
            for phrase in entries {
                let key = tokens(phrase).joined(separator: " ")
                if let existing = index[key], existing != category {
                    index[key] = .other
                } else {
                    index[key] = category
                }
            }
        }
        return index
    }()
}
