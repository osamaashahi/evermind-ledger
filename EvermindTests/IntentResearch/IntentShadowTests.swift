import Foundation
import XCTest
@testable import Evermind

/// Both assets live in the test bundle. No production target can import this code.
enum IntentAssets {
    static func data(_ name: String) throws -> Data {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle(for: IntentShadowTests.self)
        #endif
        let url = try XCTUnwrap(bundle.url(forResource: name, withExtension: "json"))
        return try Data(contentsOf: url)
    }

    static func load(_ name: String = "IntentModel") throws -> IntentClassifier {
        try IntentClassifier(data: data(name))
    }

    struct Fixture: Decodable {
        let id: String
        let expected: String
        let text: String
        let scores: [Double]
        let label: String
        let decision: String
    }

    static func fixtures(_ name: String = "IntentParity") throws -> [Fixture] {
        try JSONDecoder().decode([Fixture].self, from: data(name))
    }
}

final class IntentShadowTests: XCTestCase {
    func testPythonScoreParityAndShadowRouting() throws {
        let model = try IntentAssets.load()
        let fixtures = try IntentAssets.fixtures()
        let regression = fixtures.filter { $0.id.hasPrefix("R") }
        let challenge = fixtures.filter { !$0.id.hasPrefix("R") }
        XCTAssertEqual(challenge.count, 1020)
        XCTAssertEqual(regression.map(\.text), ExpenseExample.all.map(\.text))
        XCTAssertEqual(regression.map { $0.expected == "purchase" }, ExpenseExample.all.map { !$0.lines.isEmpty })
        XCTAssertEqual(Set(fixtures.map(\.id)).count, fixtures.count)

        checkParity(model, fixtures, name: "V1")

        // Compare routes on unfamiliar language. This measures the first parser
        // decision only. It cannot establish that a payment was actually made.
        let format = AmountFormat(locale: Locale(identifier: "en_US"))
        var positive = 0, falseReferrals = 0, interpret = 0, direct = 0, directRisks = 0
        for row in challenge {
            let predicted = model.classify(row.text)
            if predicted.decision == "purchase" {
                if row.expected == "purchase" { positive += 1 } else { falseReferrals += 1 }
            }
            let input = ChatInput(text: row.text, day: "2026-02-01", format: format,
                                  currency: LedgerCurrency(code: "USD", scale: 2))
            switch ConversationParser.parse(input) {
            case .entries:
                direct += 1
                if row.expected != "purchase" {
                    directRisks += 1
                    print("Intent direct entry needs investigation \(row.id)")
                }
            case .interpret: interpret += 1
            default: break
            }
        }
        print("Intent challenge captured=\(positive) falseReferrals=\(falseReferrals) direct=\(direct) directRisks=\(directRisks) interpret=\(interpret)")
    }

    func testSecondModelParity() throws {
        let model = try IntentAssets.load("IntentV2")
        let fixtures = try IntentAssets.fixtures("IntentV2Parity")
        XCTAssertEqual(Set(fixtures.map(\.id)).count, fixtures.count)
        let previous = try IntentAssets.fixtures()
        let common = fixtures.filter { !$0.id.hasPrefix("B") && !$0.id.hasPrefix("J") }
        XCTAssertEqual(common.map(\.text), previous.map(\.text))
        XCTAssertEqual(common.map(\.expected), previous.map(\.expected))
        XCTAssertEqual(fixtures.filter { $0.id.hasPrefix("B") }.count, 315)
        XCTAssertEqual(fixtures.filter { $0.id.hasPrefix("J") }.count, 85)
        checkParity(model, fixtures, name: "V2")
    }

    private func checkParity(_ model: IntentClassifier, _ fixtures: [IntentAssets.Fixture], name: String) {
        var maxError = 0.0
        var count = 0
        for row in fixtures {
            let result = model.classify(row.text)
            XCTAssertEqual(result.label, row.label, row.id)
            XCTAssertEqual(result.decision, row.decision, row.id)
            XCTAssertEqual(result.scores.count, row.scores.count, row.id)
            XCTAssertEqual(result.scores.reduce(0, +), 1.0, accuracy: 1e-10, row.id)
            for (actual, expected) in zip(result.scores, row.scores) {
                XCTAssertEqual(actual, expected, accuracy: 1e-9, row.id)
                maxError = max(maxError, abs(actual - expected))
                count += 1
            }
        }
        XCTAssertEqual(count, fixtures.count * 10)
        print("Intent parity messages=\(fixtures.count) scores=\(count) maxError=\(maxError) model=\(name)")
    }

    func testUnknownVersionAndInvalidShapesFailClosed() throws {
        let original = try IntentAssets.data("IntentModel")
        var data = try XCTUnwrap(JSONSerialization.jsonObject(with: original) as? [String: Any])
        data["weights"] = ["w:a": [0.1]]
        XCTAssertThrowsError(try IntentClassifier(data: JSONSerialization.data(withJSONObject: data)))
        data["weights"] = [String: [Double]]()
        data["version"] = 999
        XCTAssertThrowsError(try IntentClassifier(data: JSONSerialization.data(withJSONObject: data)))
    }
}
