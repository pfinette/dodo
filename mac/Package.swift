// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "DoApp",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(
            name: "DoApp",
            path: "Sources/DoApp"
        ),
        .testTarget(name: "DoAppTests", dependencies: ["DoApp"], path: "Tests"),
    ]
)
