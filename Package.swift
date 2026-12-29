// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Zapas",
    platforms: [.macOS(.v26)],
    dependencies: [
        // Finds, checks and installs new versions.
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.11.1"),
        // Codex packs its older logs with it, and macOS cannot unpack them.
        .package(url: "https://github.com/facebook/zstd", exact: "1.5.7"),
    ],
    targets: [
        // What the numbers mean: models, parsers, sources, schedule. No interface here.
        .target(name: "ZapasCore", dependencies: [.product(name: "libzstd", package: "zstd")], path: "Sources/ZapasCore"),
        .executableTarget(name: "Zapas", dependencies: ["ZapasCore", .product(name: "Sparkle", package: "Sparkle")], path: "Sources/Zapas"),
        .testTarget(name: "ZapasCoreTests", dependencies: ["ZapasCore", .product(name: "libzstd", package: "zstd")], path: "Tests/ZapasCoreTests"),
        .testTarget(name: "ZapasTests", dependencies: ["Zapas"], path: "Tests/ZapasTests"),
    ],
    swiftLanguageModes: [.v5]
)
