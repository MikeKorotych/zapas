// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Zapas",
    platforms: [.macOS(.v26)],
    targets: [
        // What the numbers mean: models, parsers, sources, schedule. No interface here.
        .target(name: "ZapasCore", path: "Sources/ZapasCore"),
        .executableTarget(name: "Zapas", dependencies: ["ZapasCore"], path: "Sources/Zapas"),
        .testTarget(name: "ZapasCoreTests", dependencies: ["ZapasCore"], path: "Tests/ZapasCoreTests"),
    ],
    swiftLanguageModes: [.v5]
)
