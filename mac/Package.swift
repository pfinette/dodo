// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "AL1",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(
            name: "AL1",
            path: "Sources/AL1",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(name: "AL1Tests", dependencies: ["AL1"], path: "Tests"),
    ]
)
