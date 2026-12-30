// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Dodo",
    platforms: [.macOS(.v15)],
    dependencies: [.package(url: "https://github.com/pfinette/textkit", revision: "f95a804f5579ebb82042d86abdf20fe0506b484a")],
    targets: [
        .executableTarget(
            name: "Dodo",
            dependencies: [.product(name: "TextKit", package: "textkit")],
            path: "Sources/Dodo"
        ),
        .testTarget(name: "DodoTests", dependencies: ["Dodo"], path: "Tests"),
    ]
)
