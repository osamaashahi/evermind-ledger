// swift-tools-version: 5.9
import PackageDescription

// Apple's SDK already exposes SQLite3. Linux needs a module map for the system headers.
let systemSQLite: Target.Dependency = .target(name: "SQLite3", condition: .when(platforms: [.linux]))

let package = Package(
    name: "EvermindLedger",
    platforms: [.macOS(.v14)],
    targets: [
        .systemLibrary(name: "SQLite3", path: "System/SQLite3", pkgConfig: "sqlite3"),
        .systemLibrary(name: "EvermindInflate", path: "System/EvermindInflate"),
        .target(
            name: "Evermind",
            dependencies: [systemSQLite, "EvermindInflate"],
            path: "Evermind",
            exclude: ["EvermindApp.swift", "Interface", "Assets.xcassets", "JournalFonts"],
            sources: ["Core", "Storage"],
            resources: [.copy("V13Assets")]
        ),
        .testTarget(
            name: "EvermindTests",
            dependencies: ["Evermind", systemSQLite],
            path: "EvermindTests",
            resources: [.process("IntentResearch/Assets")]
        )
    ],
    swiftLanguageVersions: [.v5]
)
