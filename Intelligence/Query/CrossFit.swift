import Foundation
@testable import QueryLedger

enum CrossFit {
    static let path = "\(output)/q2"
    static let folds = 0..<5
    static let vocabulary = Lexicon(Corpus.train.labels)

    static func load(_ name: String) throws -> [[Turn]] {
        try Corpus.train.read(from: "\(path)/\(name).tsv")
    }

    /// Fit copies of Q1, preserving the original weights used for replay.
    static func refit() throws {
        var assigned = Set<String>()
        for i in folds {
            let train = try load("fit\(i)")
            let targets = try load("predict\(i)")
            let names = Set(targets.map { $0[0].group })
            guard names.isDisjoint(with: assigned),
                  names.isDisjoint(with: train.map({ $0[0].group })) else {
                throw LabError.invalid("Cross-fit conversation overlap")
            }
            assigned.formUnion(names)
            let model = QueryModel.fit(train, lexicon: vocabulary, epochs: 18)
            try model.save("\(path)/fold\(i).json")
        }
    }
}
