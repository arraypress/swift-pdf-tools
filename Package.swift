// swift-tools-version: 6.0
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "PDFTools",
    platforms: [
        .macOS(.v14), .iOS(.v17), .tvOS(.v17),
    ],
    products: [
        .library(name: "PDFTools", targets: ["PDFTools"]),
        // Apart from the tools, for what only reads: nothing of WebKit comes along.
        .library(name: "PDFText", targets: ["PDFText"]),
    ],
    targets: [
        .target(name: "PDFText"),
        .target(name: "PDFTools", dependencies: ["PDFText"]),
        // Pages written by hand for the tests, which both of them need.
        .target(name: "TestPages", path: "Tests/TestPages"),
        .testTarget(name: "PDFTextTests", dependencies: ["PDFText", "TestPages"]),
        .testTarget(name: "PDFToolsTests", dependencies: ["PDFTools", "TestPages"]),
    ]
)

// Swift 7's import rule, today: a file must import every module whose members
// it uses, rather than leaning on another file's imports.
for target in package.targets where target.type != .system && target.type != .binary && target.type != .plugin {
    target.swiftSettings = (target.swiftSettings ?? []) + [.enableUpcomingFeature("MemberImportVisibility")]
}
