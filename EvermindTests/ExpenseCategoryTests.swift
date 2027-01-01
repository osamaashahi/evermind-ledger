import Foundation
import XCTest
@testable import Evermind

final class ExpenseCategoryTests: XCTestCase {
    private func check(_ category: ExpenseCategory, _ labels: [String],
                       file: StaticString = #filePath, line: UInt = #line) {
        for label in labels {
            XCTAssertEqual(ExpenseCategory.suggested(for: label), category, label, file: file, line: line)
        }
    }

    func testEverydaySpending() {
        check(.groceries, ["Milk", "groceries", "Whole milk 2L", "bread", "6 oranges", "eggs", "bottled water"])
        check(.household, ["house rent", "Floor mop", "Laundry", "dish soap", "plumber"])
        check(.car, ["Car", "car fuel", "petrol", "Diesel", "Gasoline", "Engine oil", "tires", "tyres", "parking"])
        check(.utilities, ["Electricity", "electric bill", "power bill", "broadband", "phone bill", "mobile data"])
        check(.dining, ["Coffee", "Lunch", "takeaway", "Restaurant", "pizza", "chicken burger"])
        check(.transport, ["Bus", "Train tickets", "Taxi", "Uber", "Lyft", "flights"])
        check(.health, ["Vitamin B12", "pharmacy", "doctor", "Panadol", "Dental checkup", "health insurance"])
        check(.shopping, ["Shoes", "T-shirts", "winter jacket", "headphones"])
        check(.entertainment, ["movie tickets", "cinema", "Netflix", "Concerts"])
        check(.education, ["Tuition", "School fees", "books", "exam fee", "notebooks"])
    }

    func testLocalLabelsAndProviders() {
        check(.groceries, ["Doodh", "aata", "chawal", "daal", "sabzi", "aloo", "dahi", "انڈے", "دودھ", "آٹا"])
        check(.car, ["PSO", "CNG", "M-Tag", "پیٹرول"])
        check(.utilities, ["Bijli ka bill", "WAPDA", "K-Electric", "K Electric", "IESCO", "LESCO", "Sui Gas", "PTCL", "بجلی"])
        check(.household, ["کرایہ", "صابن"])
        check(.dining, ["Chai", "Chicken biryani", "Foodpanda", "چائے"])
        check(.transport, ["Careem", "Bykea", "rickshaw", "inDrive", "رکشہ"])
        check(.shopping, ["Daraz", "جوتے"])
        check(.education, ["کتابیں"])
    }

    func testSpecificPhrasesWinOverIndividualWords() {
        check(.groceries, ["tea bag", "tea bags", "coffee beans", "cooking oil", "apple juice"])
        check(.household, ["coffee table", "coffee maker", "tea kettle"])
        check(.utilities, ["gas bill", "water bill", "water bills", "phone bills", "GAS CYLINDER", "گیس کا بل"])
        check(.car, ["gas station", "Oil change", "car rent"])
        check(.transport, ["school bus"])
        check(.dining, ["milk tea", "Uber Eats"])
        check(.shopping, ["Apple Watch"])
        check(.entertainment, ["Apple Music"])
    }

    func testWaterPurchasesDependOnWhatWasBought() {
        check(.utilities, ["water tanker", "Water tankers", "WATER-TANKER delivery", "home water tanker",
                           "tanker water", "water bowser", "water truck", "water supply tanker",
                           "pani ka tanker", "paani tanker", "پانی کا ٹینکر", "water tanker bill"])
        check(.household, ["water tank", "water filter", "water pump", "water heater", "water dispenser"])
        check(.groceries, ["water", "bottled water", "mineral water", "drinking water", "water bottles"])
        check(.utilities, ["water bill", "water supply", "water supply bill"])
        check(.other, ["tanker", "waterproof tanker", "water tanker + tea bags"])
    }

    func testCaseSpacingAccentsAndPunctuation() {
        check(.groceries, ["  MILK\tpowder   ", "ＭＩＬＫ", "Eggs (12)", "Salt & pepper"])
        check(.dining, ["CAFÉ", "McDonald’s", "MCDONALD'S"])
        check(.utilities, ["wi‑fi", "WI  FI", "home Wi-Fi package", "  water\nbill"])
    }

    func testWholeWordsOnlyAndConflictsRemainUnclassified() {
        check(.other, ["", "   ", "...", "123", "bill", "ticket", "gas", "Other", "miscellaneous",
                       "bushel", "scar", "carpet", "cart", "team", "tear", "waterproof", "basketball",
                       "NetflixPlus", "milkman", "hotel", "Tea and petrol", "milk + taxi", "Taxi + MILK"])
    }

    func testStableIdentifiersAndDisplayNames() throws {
        XCTAssertEqual(Set(ExpenseCategory.allCases.map(\.id)).count, ExpenseCategory.allCases.count)
        for item in ExpenseCategory.allCases {
            XCTAssertEqual(item.id, item.rawValue)
            XCTAssertEqual(item.title, item.rawValue.capitalized)
            let encoded = try JSONEncoder().encode(item)
            XCTAssertEqual(try JSONDecoder().decode(ExpenseCategory.self, from: encoded), item)
        }
    }
}
