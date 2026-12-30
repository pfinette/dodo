// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Dodo",
    platforms: [.macOS(.v15)],
    dependencies: [.package(url: "https://github.com/pfinette/textkit", exact: "2026.12.30")],
    targets: [
        .executableTarget(
            name: "Dodo",
            dependencies: [.product(name: "TextKit", package: "textkit")],
            path: "Sources/Dodo"
        ),
        .testTarget(name: "DodoTests", dependencies: ["Dodo"], path: "Tests"),
    ]
)
