// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Dodo",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(
            name: "Dodo",
            path: "Sources/Dodo"
        ),
        .testTarget(name: "DodoTests", dependencies: ["Dodo"], path: "Tests"),
    ]
)
