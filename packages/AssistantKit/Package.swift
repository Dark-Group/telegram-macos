// swift-tools-version:5.9

import PackageDescription

let package = Package(
    name: "AssistantKit",
    platforms: [.macOS(.v10_13)],
    products: [
        .library(name: "AssistantKit", targets: ["AssistantKit"]),
    ],
    targets: [
        .target(name: "AssistantKit", path: "Sources/AssistantKit"),
        .testTarget(name: "AssistantKitTests", dependencies: ["AssistantKit"], path: "Tests/AssistantKitTests"),
    ]
)
