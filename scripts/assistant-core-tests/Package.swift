// swift-tools-version:5.9

import PackageDescription

let core = "../../submodules/telegram-ios/submodules/"

let package = Package(
    name: "AssistantCoreTests",
    platforms: [.macOS(.v12)],
    dependencies: [
        .package(path: "../../packages/AssistantKit"),
        .package(path: "../../packages/ProtectedChats"),
        .package(path: "../../packages/HiddenSpace"),
        .package(path: "../../packages/FoundationUtils"),
        .package(path: core + "TelegramCore"),
        .package(path: core + "Postbox"),
        .package(path: core + "SSignalKit"),
        .package(path: core + "MtProtoKit"),
        .package(path: core + "TelegramApi"),
        .package(path: core + "EncryptionProvider"),
    ],
    targets: [
        .target(
            name: "HiddenChats",
            dependencies: ["TelegramCore", "Postbox", .product(name: "SwiftSignalKit", package: "SSignalKit"), "FoundationUtils", "ProtectedChats"],
            path: "HiddenChats"),
        .target(
            name: "HiddenSpaceUI",
            dependencies: ["HiddenChats", "HiddenSpace"],
            path: "HiddenSpaceUI"),
        .target(
            name: "LocalAgent",
            dependencies: ["HiddenChats", "Postbox", "TelegramCore"],
            path: "LocalAgent"),
        .testTarget(
            name: "AssistantCoreTests",
            dependencies: ["LocalAgent", "AssistantKit", "ProtectedChats", "HiddenChats", "HiddenSpaceUI", "HiddenSpace", "TelegramCore", "Postbox", .product(name: "SwiftSignalKit", package: "SSignalKit"), "MtProtoKit", "TelegramApi", "EncryptionProvider"],
            path: "Tests",
            swiftSettings: [.define("TELEGRAM_NEWS_FEED_API"), .define("TELEGRAM_BOT_PROFILE_WIDGET_API")]
        ),
    ]
)
