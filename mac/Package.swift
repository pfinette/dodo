// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "WOPR",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(
            name: "WOPR",
            path: "Sources/WOPR",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(name: "WOPRTests", dependencies: ["WOPR"], path: "Tests"),
    ]
)
