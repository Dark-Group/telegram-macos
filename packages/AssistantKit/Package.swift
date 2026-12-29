// swift-tools-version:5.9

import PackageDescription

let package = Package(
    name: "AssistantKit",
    platforms: [.macOS(.v10_13)],
    products: [
        .library(name: "AssistantKit", type: .dynamic, targets: ["AssistantKit"]),
    ],
    dependencies: [
        .package(path: "../../submodules/telegram-ios/submodules/sqlcipher"),
    ],
    targets: [
        .target(name: "ArchiveDatabase", dependencies: [.product(name: "sqlcipher", package: "sqlcipher")], path: "Sources/ArchiveDatabase", cSettings: [.define("SQLITE_HAS_CODEC", to: "1"), .define("SQLITE_CORE", to: "1")]),
        .target(name: "AssistantKit", dependencies: ["ArchiveDatabase"], path: "Sources/AssistantKit"),
        .testTarget(name: "AssistantKitTests", dependencies: ["AssistantKit", "ArchiveDatabase"], path: "Tests/AssistantKitTests"),
    ]
)
