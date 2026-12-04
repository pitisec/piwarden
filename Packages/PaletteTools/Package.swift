// swift-tools-version: 6.2
import PackageDescription

/// The command palette's tools (`clip` and the ones after it): the logic, without AppKit, tested with `swift test`.
let package = Package(
    name: "PaletteTools",
    defaultLocalization: "en",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "PaletteTools", targets: ["PaletteTools"]),
    ],
    targets: [
        .target(name: "PaletteTools", resources: [.process("Resources")]),
        .testTarget(name: "PaletteToolsTests", dependencies: ["PaletteTools"]),
    ]
)
