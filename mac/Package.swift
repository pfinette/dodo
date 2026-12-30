// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Dodo",
    platforms: [.macOS(.v15)],
    dependencies: [.package(url: "https://github.com/pfinette/textkit", revision: "200d5dafad8b50a09871061a4092a19a279fd9bc")],
    targets: [
        .executableTarget(
            name: "Dodo",
            dependencies: [.product(name: "TextKit", package: "textkit")],
            path: "Sources/Dodo"
        ),
        .testTarget(name: "DodoTests", dependencies: ["Dodo"], path: "Tests"),
    ]
)
