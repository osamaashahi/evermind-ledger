import Foundation
import XCTest
#if canImport(FoundationModels)
import FoundationModels
#endif

enum ModelTrial {
    static func requireLiveModel() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["EVERMIND_RUN_EVALUATION"] == "1",
                          "Opt in to the longer experiment. See Docs/InterpretationProbe.md.")
        #if canImport(FoundationModels) && (os(iOS) || os(macOS)) && !targetEnvironment(simulator)
        guard #available(iOS 26, macOS 26, *), case .available = SystemLanguageModel.default.availability
        else { throw XCTSkip("Apple's on-device model is unavailable.") }
        #else
        throw XCTSkip("Use a supported physical Mac or iPhone with Apple Intelligence enabled.")
        #endif
    }

    /// Only synthetic inputs and structured results belong in the exported report.
    static func report(_ name: String, _ lines: [String]) {
        let body = lines.joined(separator: "\n")
        #if os(iOS)
        XCTContext.runActivity(named: name) { activity in
            let attachment = XCTAttachment(string: body)
            attachment.name = name
            attachment.lifetime = .keepAlways
            activity.add(attachment)
        }
        #else
        let section = "BEGIN EVERMIND \(name)\n\(body)\nEND EVERMIND \(name)"
        // XCTest and swift test can interleave diagnostics with long stdout
        // writes. The runner pre-creates one file and runs trials sequentially.
        guard let path = ProcessInfo.processInfo.environment["EVERMIND_EVALUATION_REPORT"] else {
            print(section)
            return
        }
        do {
            let file = try FileHandle(forWritingTo: URL(fileURLWithPath: path))
            defer { try? file.close() }
            try file.seekToEnd()
            try file.write(contentsOf: Data((section + "\n").utf8))
        } catch {
            XCTFail("Could not export \(name) results: \(error)")
        }
        #endif
    }
}
