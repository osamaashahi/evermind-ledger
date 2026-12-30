import Foundation

/// Test-only inference for the sparse classifiers exported by Intelligence/model.py.
struct IntentClassifier {
    struct Prediction {
        let scores: [Double]
        let label: String
        let decision: String
    }

    private struct Model: Decodable {
        let version: Int
        let labels: [String]
        let design: String
        let features: String
        let bias: [Double]
        let weights: [String: [Double]]
        let cutoff: Double
    }

    private enum ModelError: Error {
        case invalidMetadata, invalidCoefficients
    }

    private let model: Model
    private let tokenizer: NSRegularExpression
    var labels: [String] { model.labels }
    var cutoff: Double { model.cutoff }

    init(data: Data) throws {
        let model = try JSONDecoder().decode(Model.self, from: data)
        let labels = ["purchase", "question", "correction", "quote", "plan",
                      "other_payer", "refund", "denial", "clarify", "other"]
        let modes = ["bayes": "words", "linear": "words", "subword": "mixed"]
        guard model.version == 1, model.labels == labels, modes[model.design] == model.features,
              (0...1).contains(model.cutoff) else { throw ModelError.invalidMetadata }

        func valid(_ row: [Double]) -> Bool {
            row.count == labels.count && row.allSatisfy(\.isFinite)
        }
        guard valid(model.bias), model.weights.values.allSatisfy(valid) else {
            throw ModelError.invalidCoefficients
        }
        self.model = model
        // Python's [^\W\d_] includes letters and nondecimal numbers. Capture only decimal spans.
        tokenizer = try NSRegularExpression(
            pattern: #"[\p{L}\p{Nl}\p{No}]+(?:'[\p{L}\p{Nl}\p{No}]+)*|(\p{Nd}+(?:[.,]\p{Nd}+)*)|\?"#
        )
    }

    func classify(_ text: String) -> Prediction {
        var logits = model.bias
        // UTF-8 byte order matches Python's scalar ordering for deterministic sums.
        let ordered = features(text).sorted { $0.key.utf8.lexicographicallyPrecedes($1.key.utf8) }
        for (key, value) in ordered {
            guard let row = model.weights[key] else { continue }
            for k in logits.indices { logits[k] += value * row[k] }
        }
        let largest = logits.max()!
        let terms = logits.map { exp($0 - largest) }
        let total = terms.reduce(0, +)
        let scores = terms.map { $0 / total }

        var winner = 0
        for k in scores.indices where scores[k] > scores[winner] { winner = k }
        let threshold = winner == 0 ? cutoff : 0.5
        let label = labels[winner]
        return Prediction(scores: scores, label: label,
                          decision: scores[winner] >= threshold ? label : "abstain")
    }

    private func tokens(_ text: String) -> [String] {
        let normalized = text.precomposedStringWithCanonicalMapping.lowercased()
            .replacingOccurrences(of: "’", with: "'")
        let source = normalized as NSString
        let range = NSRange(location: 0, length: source.length)
        return tokenizer.matches(in: normalized, range: range).map { match in
            match.range(at: 1).location == NSNotFound ? source.substring(with: match.range) : "#"
        }
    }

    private func features(_ text: String) -> [String: Double] {
        let words = tokens(text)
        let sequence = ["^"] + words + ["$"]
        var values: [String: Double] = [:]
        for word in words { values["w:" + word] = 1 }
        for (a, b) in zip(sequence, sequence.dropFirst()) { values["b:\(a) \(b)"] = 1 }
        guard model.features == "mixed" else { return values }

        for distance in 2...3 {
            for (a, b) in zip(sequence, sequence.dropFirst(distance)) {
                values["s\(distance):\(a) \(b)"] = 0.5
            }
        }
        for word in words {
            let padded = "^\(word)$".unicodeScalars
            for (start, end) in zip(padded.indices, padded.indices.dropFirst(2)) {
                values["c:" + String(padded[start...end])] = 0.35
            }
        }
        values["length:\(min(words.count, 6))"] = 0.5
        values["numbers:\(min(words.filter { $0 == "#" }.count, 3))"] = 0.5
        return values
    }
}
