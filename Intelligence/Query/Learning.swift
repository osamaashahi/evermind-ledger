import Foundation
@testable import QueryLedger

/// Score whole programs with a conditional log-linear model. A term can
/// support multiple programs through a shared operation or edit. Normalize
/// once over the legal programs, including clarification.
extension Program {
    var factors: [String] {
        let op = frame.op.rawValue
        var result = ["metric." + op]
        if frame.op == .clarify { return result }
        result.append("items." + itemRole)
        result.append("dates." + dateRole)
        if repeats { result.append("reuse.operation") }
        if relation != "-" { result.append("comparison." + relation) }
        if itemRole == "inherit" && dateRole == "inherit" { result.append("reuse.both") }
        if itemRole == "inherit" || dateRole == "inherit" { result.append("context." + op) }
        return result
    }
}

struct Ranking {
    let frames: [Frame]
    let scores: [Double]

    var bestIndex: Int {
        var i = 0
        for j in scores.indices where scores[j] > scores[i] { i = j }
        return i
    }

    var best: Frame { frames[bestIndex] }
    var margin: Double {
        let i = bestIndex
        return scores[i] - (scores.indices.filter { $0 != i }.map { scores[$0] }.max() ?? -.infinity)
    }
}

private struct Example {
    let x: [Int]
    let choices: [[Int]]
    let correct: Int
    let importance: Double
    /// Index of the clarification choice for the auxiliary verification loss.
    let refusal: Int?
}

/// Fixed PRNG and stable string ordering keep the offline fit reproducible.
private struct Shuffle {
    var state: UInt64 = 9301
    mutating func mix(_ order: inout [Int]) {
        for i in order.indices.reversed() where i > 0 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            order.swapAt(i, Int((state >> 16) % UInt64(i + 1)))
        }
    }
}

struct QueryModel: Codable {
    static let version = 1
    let format: Int
    let features: [String: Int]
    let factors: [String: Int]
    private let weights: [Double]
    private static let scale = 100_000.0

    static func load(_ path: String, expected: Int = version) throws -> Self {
        let m = try JSONDecoder().decode(Self.self, from: Data(contentsOf: URL(fileURLWithPath: path)))
        guard m.format == expected, !m.features.isEmpty, !m.factors.isEmpty,
              Set(m.features.values) == Set(0..<m.features.count),
              Set(m.factors.values) == Set(0..<m.factors.count),
              m.weights.count == m.features.count * m.factors.count, m.weights.allSatisfy(\.isFinite)
        else { throw LabError.invalid("Unsupported or corrupt query weights") }
        return m
    }

    func save(_ path: String) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(self).write(to: URL(fileURLWithPath: path), options: .atomic)
    }

    static func fit(_ dialogues: [[Turn]], lexicon: Lexicon, epochs: Int, joint: Bool = false,
                    repair: Bool = false, seed: UInt64 = 9301) -> Self {
        var featureMap = [String: Int](), roles = [String: Int]()
        var samples = [Example]()
        var missed = 0
        func index(_ key: String, in table: inout [String: Int]) -> Int {
            if let id = table[key] { return id }
            let id = table.count
            table[key] = id
            return id
        }

        for dialogue in dialogues {
            var history = History(), memory = QuestionMemory()
            for turn in dialogue {
                // Supervision includes the previous gold frame only in the
                // fit split. Replay always advances using the model's output.
                let recovery = repair ? RepairSpace(turn.input, memory: memory, lexicon: lexicon) : nil
                let space = recovery?.base ?? (joint ? JointSpace(turn.input, history: history, lexicon: lexicon) : nil)
                let e = space?.evidence ?? Evidence(input: turn.input, lexicon: lexicon, history: history, reference: nil)
                defer {
                    if let recovery { memory.record(turn.answer, from: recovery) }
                    else { history.append(turn.answer, mentions: space?.evidence.mentions ?? []) }
                }
                let options = recovery?.programs ?? space?.programs ?? e.programs()
                guard let gold = options.firstIndex(where: { $0.frame == turn.answer }) else {
                    if ProcessInfo.processInfo.environment["QUERY_DETAILS"] == "1" {
                        print("unreachable \(turn.input.text) [\(turn.answer)]")
                    }
                    missed += 1
                    continue
                }
                let x = (recovery?.attributes ?? space?.attributes ?? e.attributes()).map { index($0, in: &featureMap) }
                let choices = options.map { p in
                    (recovery?.factors(for: p) ?? space?.factors(for: p) ?? p.factors).map { index($0, in: &roles) }
                }
                // Reduce the relative influence of repeated synthetic stems.
                let generated = turn.group.hasPrefix("aug") || (repair && turn.group.hasPrefix("q4g")) ||
                    (joint && ["bx", "ref", "x3"].contains(where: turn.group.hasPrefix))
                let importance = generated ? 1.0 : 2.4
                samples.append(Example(x: x, choices: choices, correct: gold, importance: importance,
                                       refusal: joint ? options.firstIndex { $0.frame == .clarify } : nil))
            }
        }
        precondition(!samples.isEmpty)
        let width = roles.count
        var w = [Double](repeating: 0, count: featureMap.count * width)
        var accum = [Double](repeating: 0.5, count: w.count)
        var average = [Double](repeating: 0, count: w.count)
        var count = 0
        var shuffle = Shuffle(state: seed)
        var order = Array(samples.indices)
        for epoch in 0..<epochs {
            shuffle.mix(&order)
            var loss = 0.0
            for i in order {
                let sample = samples[i]
                let logits = factorLogits(sample.x, w, width)
                let s = sample.choices.map { roles in roles.reduce(0) { $0 + logits[$1] } }
                let peak = s.max()!
                let expScores = s.map { exp($0 - peak) }
                let total = expScores.reduce(0, +)
                loss += log(total) + peak - s[sample.correct]
                var gradient = [Double](repeating: 0, count: width)
                // Joint Q3 maximizes the likelihood of the complete program
                // and of the correct action (answer vs clarify). For supported
                // turns the latter marginalizes over all executable frames.
                let action = sample.refusal.map { k in
                    if k == sample.correct { return expScores[k] }
                    return s.indices.reduce(0.0) { $0 + ($1 == k ? 0 : expScores[$1]) }
                }
                for j in s.indices {
                    let p = expScores[j] / total
                    var residual = (j == sample.correct ? 1.0 : 0.0) - p
                    if let k = sample.refusal, let action, action > 0 {
                        let same = (j == k) == (sample.correct == k)
                        residual += 0.65 * ((same ? expScores[j] / action : 0) - p)
                    }
                    for r in sample.choices[j] { gradient[r] += residual }
                }
                // AdaGrad on the joint log likelihood with explicit L2 decay.
                for f in sample.x {
                    let row = f * width
                    for r in gradient.indices where abs(gradient[r]) > 1e-10 {
                        let k = row + r
                        let g = sample.importance * gradient[r] - 0.0003 * w[k]
                        accum[k] += g * g
                        w[k] += 0.085 * g / sqrt(accum[k])
                    }
                }
            }
            if epoch >= epochs / 2 {
                for k in w.indices { average[k] += w[k] }
                count += 1
            }
            if epoch == 0 || epoch == epochs - 1 {
                print("epoch=\(epoch + 1) nll=\(String(format: "%.5f", loss / Double(samples.count)))")
            }
        }
        let final = average.map { ($0 * Self.scale / Double(count)).rounded() / Self.scale }
        print("fit=\(samples.count) unreachable=\(missed) features=\(featureMap.count) factors=\(width)")
        return Self(format: repair ? 4 : (joint ? 3 : Self.version), features: featureMap, factors: roles, weights: final)
    }

    /// The training order affects near-ties. Align by the deterministic
    /// feature index and average the matrices so inference still scores once.
    static func average(_ models: [Self]) throws -> Self {
        guard let first = models.first, models.allSatisfy({
            $0.format == 4 && $0.features == first.features && $0.factors == first.factors
                && $0.weights.count == first.weights.count
        }) else { throw LabError.invalid("Incompatible Q4 fits") }
        let combined = first.weights.indices.map { i in
            let sum = models.reduce(0.0) { $0 + $1.weights[i] }
            return (Self.scale * sum / Double(models.count)).rounded() / Self.scale
        }
        return Self(format: 4, features: first.features, factors: first.factors, weights: combined)
    }

    private static func factorLogits(_ x: [Int], _ weights: [Double], _ width: Int) -> [Double] {
        var values = [Double](repeating: 0, count: width)
        for f in x {
            let offset = f * width
            for j in values.indices { values[j] += weights[offset + j] }
        }
        return values
    }

    func rank(_ e: Evidence) -> Ranking {
        precondition(format == Self.version)
        return rank(e.programs(), e.attributes(), factorsFor: { $0.factors })
    }

    func rank(_ space: RepairSpace) -> Ranking {
        precondition(format == 4)
        return rank(space.programs, space.attributes, factorsFor: space.factors)
    }

    func rank(_ space: JointSpace) -> Ranking {
        precondition(format == 3)
        return rank(space.programs, space.attributes, factorsFor: space.factors)
    }

    private func rank(_ options: [Program], _ attributes: [String],
                      factorsFor: (Program) -> [String]) -> Ranking {
        let x = attributes.compactMap { features[$0] }
        let logits = Self.factorLogits(x, weights, factors.count)
        let scores = options.map { choice in
            factorsFor(choice).reduce(0.0) { value, key in
                guard let i = factors[key] else { return value }
                return value + logits[i]
            }
        }
        return Ranking(frames: options.map(\.frame), scores: scores)
    }
}
