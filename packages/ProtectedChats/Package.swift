// swift-tools-version:5.9

import PackageDescription

let package = Package(
    name: "ProtectedChats",
    platforms: [.macOS(.v10_13)],
    products: [
        .library(name: "ProtectedChats", targets: ["ProtectedChats"]),
    ],
    targets: [
        .target(name: "ProtectedChats", path: "Sources/ProtectedChats"),
        .testTarget(name: "ProtectedChatsTests", dependencies: ["ProtectedChats"], path: "Tests/ProtectedChatsTests"),
    ]
)
