import Foundation
import EvermindInflate
#if canImport(JavaScriptCore)
import JavaScriptCore
#endif

/// One lazily loaded context per app, serialized off the UI and database actors.
/// Only static bundle code is evaluated. Messages cross as string arguments.
actor V13Runtime: SuggestionModel {
    enum Failure: Error { case unavailable, invalidBundle, inference }

    #if canImport(JavaScriptCore)
    private var engine: Engine?
    #endif

    func predict(_ text: String) async throws -> V13Prediction {
        try Task.checkCancellation()
        guard !text.isEmpty, text.utf8.count <= VerifiedPurchase.maximumBytes else { throw Failure.inference }
        #if canImport(JavaScriptCore)
        if engine == nil { engine = try Engine() }
        try Task.checkCancellation()
        guard let engine else { throw Failure.unavailable }
        let result = try engine.predict(text)
        try Task.checkCancellation()
        return result
        #else
        throw Failure.unavailable
        #endif
    }

    func unload() {
        #if canImport(JavaScriptCore)
        engine = nil
        #endif
    }

    static func asset(_ ext: String) throws -> URL {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle.main
        #endif
        guard let url = bundle.url(forResource: "EvermindV13", withExtension: ext, subdirectory: "V13Assets")
            ?? bundle.url(forResource: "EvermindV13", withExtension: ext) else { throw Failure.invalidBundle }
        return url
    }

    /// The frozen payload is ASCII. Bound its allocation and avoid making a
    /// second 65 MB Swift String before JavaScriptCore parses the tables.
    static func withWeights<T>(_ data: Data, body: (UnsafePointer<CChar>) throws -> T) throws -> T {
        let count = 64_672_967
        guard !data.isEmpty, let size = UInt32(exactly: data.count) else { throw Failure.invalidBundle }
        let output = UnsafeMutablePointer<UInt8>.allocate(capacity: count + 1)
        defer { output.deallocate() }
        let valid = data.withUnsafeBytes { bytes in
            evermind_inflate(bytes.bindMemory(to: UInt8.self).baseAddress, size, output, UInt32(count), 0x097d2315)
        }
        guard valid != 0 else { throw Failure.invalidBundle }
        output[count] = 0
        return try output.withMemoryRebound(to: CChar.self, capacity: count + 1) { try body($0) }
    }

    #if canImport(JavaScriptCore)
    private final class Engine {
        private let context: JSGlobalContextRef

        init() throws {
            guard let context = JSGlobalContextCreate(nil) else { throw Failure.unavailable }
            self.context = context
            let code = try String(contentsOf: V13Runtime.asset("js"), encoding: .utf8)
            guard let script = JSStringCreateWithUTF8CString(code) else { throw Failure.invalidBundle }
            defer { JSStringRelease(script) }
            var error: JSValueRef?
            guard JSEvaluateScript(context, script, nil, nil, 1, &error) != nil, error == nil
            else { throw Failure.invalidBundle }
            let packed = try Data(contentsOf: V13Runtime.asset("weights"), options: .mappedIfSafe)
            guard let json = try V13Runtime.withWeights(packed, body: { JSStringCreateWithUTF8CString($0) })
            else { throw Failure.invalidBundle }
            defer { JSStringRelease(json) }
            let ready = try call("initializeV13", json)
            guard JSValueIsBoolean(context, ready), JSValueToBoolean(context, ready)
            else { throw Failure.invalidBundle }
        }

        deinit { JSGlobalContextRelease(context) }

        private func call(_ name: String, _ argument: JSStringRef) throws -> JSValueRef {
            guard let key = JSStringCreateWithUTF8CString(name) else { throw Failure.inference }
            defer { JSStringRelease(key) }
            var error: JSValueRef?
            let global = JSContextGetGlobalObject(context)
            guard let value = JSObjectGetProperty(context, global, key, &error), error == nil,
                  let function = JSValueToObject(context, value, &error), error == nil,
                  JSObjectIsFunction(context, function) else { throw Failure.inference }
            var input = JSValueMakeString(context, argument)
            guard let result = JSObjectCallAsFunction(context, function, nil, 1, &input, &error), error == nil
            else { throw Failure.inference }
            return result
        }

        func predict(_ text: String) throws -> V13Prediction {
            let utf16 = Array(text.utf16)
            guard let argument = utf16.withUnsafeBufferPointer({ JSStringCreateWithCharacters($0.baseAddress, $0.count) })
            else { throw Failure.inference }
            defer { JSStringRelease(argument) }
            let result = try call("predictV13", argument)
            guard JSValueIsString(context, result), let json = JSValueToStringCopy(context, result, nil)
            else { throw Failure.inference }
            defer { JSStringRelease(json) }
            let count = JSStringGetMaximumUTF8CStringSize(json)
            guard (2...4096).contains(count) else { throw Failure.inference }
            var bytes = [CChar](repeating: 0, count: count)
            let written = JSStringGetUTF8CString(json, &bytes, count)
            guard written > 1 else { throw Failure.inference }
            let data = bytes.withUnsafeBytes { Data($0.prefix(written - 1)) }
            return try JSONDecoder().decode(V13Prediction.self, from: data)
        }
    }
    #endif
}
