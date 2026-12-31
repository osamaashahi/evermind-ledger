import Foundation

/// Sparse L2-regularized logistic regression. A deterministic full-batch
/// optimizer keeps rare, high-cost negatives independent of sample order.
struct BinaryVerifier: Codable {
    struct Sample {
        let features: [String]
        let positive: Bool
        let weight: Double
    }

    let weights: [String: Double]

    func logit(_ features: [String]) -> Double {
        features.reduce(0) { $0 + (weights[$1] ?? 0) }
    }

    static func fit(_ data: [Sample], penalty: Double) throws -> Self {
        let positives = data.filter(\.positive).count
        guard positives > 0, positives < data.count else { throw LabError.invalid("Verifier needs both labels") }
        let keys = Set(data.flatMap(\.features)).sorted()
        let index = Dictionary(uniqueKeysWithValues: keys.enumerated().map { ($0.element, $0.offset) })
        let x = data.map { $0.features.map { index[$0]! } }
        let negatives = data.count - positives
        print("positive=\(positives) negative=\(negatives) features=\(keys.count)")
        var w = Array(repeating: 0.0, count: keys.count)
        var velocity = w
        var variance = w

        // Adam on the weighted, regularized negative log likelihood.
        for step in 1...240 {
            var derivative = w.map { $0 * penalty }
            for i in x.indices {
                var score = 0.0
                for j in x[i] { score += w[j] }
                let p = 1.0 / (1.0 + exp(-score))
                let g = data[i].weight * (p - (data[i].positive ? 1.0 : 0.0))
                for j in x[i] { derivative[j] += g }
            }
            let rate = 0.09 * sqrt(1 - pow(0.999, Double(step))) / (1 - pow(0.9, Double(step)))
            for j in w.indices {
                velocity[j] = 0.9 * velocity[j] + 0.1 * derivative[j]
                variance[j] = 0.999 * variance[j] + 0.001 * derivative[j] * derivative[j]
                w[j] -= rate * velocity[j] / (sqrt(variance[j]) + 1e-8)
            }
        }
        let rounded = w.map { ($0 * 100_000).rounded() / 100_000 }
        return Self(weights: Dictionary(uniqueKeysWithValues: zip(keys, rounded)))
    }
}
