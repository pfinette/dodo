// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Doit",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(
            name: "Doit",
            path: "Sources/Doit"
        ),
        .testTarget(name: "DoitTests", dependencies: ["Doit"], path: "Tests"),
    ]
)
