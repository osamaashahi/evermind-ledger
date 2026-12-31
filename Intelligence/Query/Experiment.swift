import Foundation
@testable import QueryLedger

@main
enum Experiment {
    static func main() async {
        do { try await run() }
        catch {
            FileHandle.standardError.write(Data("Query experiment failed: \(error)\n".utf8))
            exit(1)
        }
    }

    private static func run() async throws {
        let args = Array(CommandLine.arguments.dropFirst())
        let weights = args.count > 1 ? args[1] : "\(root)/weights.json"
        switch args.first {
        case "q2-fit", "q2-validate":
            let model = try QueryModel.load("\(root)/weights.json")
            let destination = args.count > 1 ? args[1] : "\(CrossFit.path)/weights.json"
            if args.first == "q2-fit" { try Verifier.fit(model).save(destination) }
            try Verifier.load(destination).validate(model)
            try Verifier.load(destination).check(model)
        case "q2-audit":
            let path = args.count > 1 ? args[1] : "\(root)/Q2/weights.json"
            try Verifier.load(path).audit(QueryModel.load("\(root)/weights.json"))
        case "q2-compare":
            let path = args.count > 1 ? args[1] : "\(root)/Q2/weights.json"
            try await Replay.run(QueryModel.load("\(root)/weights.json"),
                                 sets: Corpus.benchmarks + [.Independent],
                                 destination: "\(CrossFit.path)/results.tsv", verifier: Verifier.load(path))
        case "q2-folds":
            try CrossFit.refit()
        case "fit":
            let training = try Corpus.train.read()
            let model = QueryModel.fit(training, lexicon: Lexicon(Corpus.train.labels), epochs: 18)
            try model.save(weights)
            try validate(QueryModel.load(weights))
        case "validate":
            try validate(QueryModel.load(weights))
        case "smoke", "compare":
            let smoke = args.first == "smoke"
            let name = smoke ? "smoke" : "results"
            try await Replay.run(QueryModel.load(weights), sets: smoke ? [.validation] : Corpus.benchmarks,
                                 destination: "\(output)/\(name).tsv")
        default: throw LabError.invalid("Unknown query experiment command")
        }
    }

    static func validate(_ model: QueryModel) throws {
        let corpus = Corpus.validation
        let development = try corpus.read()
        let lexicon = Lexicon(corpus.labels)
        for variant in Variant.original {
            var n = 0, exact = 0, wrong = 0, missed = 0
            for group in development {
                var history = History()
                for turn in group {
                    let answer = model.predict(turn.input, history: history, lexicon: lexicon, variant: variant)
                    history.append(answer)
                    n += 1
                    if answer == turn.answer { exact += 1; continue }
                    if answer == .clarify || answer == nil { missed += 1 } else { wrong += 1 }
                    if ProcessInfo.processInfo.environment["QUERY_DETAILS"] == "1" {
                        print("\(variant) \(turn.input.text) expected=\(turn.answer.description) got=\(answer?.description ?? "nil")")
                    }
                }
            }
            print("validation \(variant) exact=\(exact)/\(n) wrong=\(wrong) missed=\(missed)")
        }
    }
}

extension Frame: CustomStringConvertible {
    var description: String {
        func label(_ operand: Selection) -> String {
            let items = operand.names.isEmpty ? "*" : operand.names.joined(separator: ",")
            return items + "@" + (operand.dates.start ?? "*")
        }
        return op.rawValue + "/" + label(primary) + (other.map { " vs " + label($0) } ?? "")
    }
}
