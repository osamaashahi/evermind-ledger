import Foundation
@testable import QueryLedger

extension Replay {
    /// Compare each operand in place. Flag dropped restrictions separately
    /// from substituting a different named item or bounded date range.
    static func scopeLoss(_ expected: Frame, _ actual: Frame?) -> [String] {
        guard expected != .clarify, let actual, actual != .clarify else { return ["0", "0"] }
        let pairs: [(Selection?, Selection?)] = [(expected.primary, actual.primary),
                                                  (expected.other, actual.other)]
        var item = false, date = false
        for (reference, result) in pairs {
            guard let reference else { continue }
            if !reference.names.isEmpty && (result?.names.isEmpty ?? true) { item = true }
            if reference.dates != .all && (result?.dates ?? .all) == .all { date = true }
        }
        return [item ? "1" : "0", date ? "1" : "0"]
    }
}

extension CorrectionQuery {
    /// Run the same negative-control conversations for every route. Validate
    /// the matching replay independently in Q5/compare.py.
    func study(_ sets: [Corpus]) throws {
        let q3 = try JointQuery("\(root)/Q3/weights.json")
        let report = try base.humanDiagnostic(q3: q3, correction: self)
        try (report.joined(separator: "\n") + "\n").write(toFile: "\(output)/q5/human-results.tsv",
                                                          atomically: true, encoding: .utf8)
    }
}
